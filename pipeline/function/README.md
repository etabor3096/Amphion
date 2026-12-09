# pipeline/function/: the upload-triggered function (P4-01)

The Cloud Run function that starts when an audio file lands in Cloud Storage (DD-05). In P4-01 it only checks the upload and
deletes it; the analysis comes in P4-02 and the Ready state in P4-03. The app never calls it (ARCHITECTURE.md A2).

## What it does for each object

Trigger: the Cloud Storage event `google.cloud.storage.object.v1.finalized` on the Firebase bucket. Code: `main.py`
(entry point `on_upload`), `handler.py` (the logic), `audio_check.py` (type and length), `adapters.py` (Firestore and Cloud
Storage).

| Upload | What happens | Song record | The audio |
| --- | --- | --- | --- |
| Not under `uploads/` (for example artwork) | Ignored | untouched | kept |
| `uploads/{uid}/{songId}`, record exists under that `uid`, status `processing`, valid MP3, M4A or WAV up to 4:05 (245.2 s) and 150 MB | Accepted. P4-02 plugs in the analysis here (`analyze` hook) | stays `processing` (Ready is set only after every chunk is written, A5) | deleted |
| Same, but wrong type, empty, too large or too long | Rejected | set to `failed` | deleted |
| Same, but an unexpected error while checking | Failed | set to `failed` | deleted |
| No record under that `uid` (for example someone uploads to their own path with another user's song id) | Discarded | nothing is touched, nobody else's record is ever read or changed | deleted |
| Record exists but is `ready` or `failed` (a stray second upload) | Discarded | status kept | deleted |
| Path is not exactly `uploads/{uid}/{songId}` | Discarded | untouched | deleted |
| Object already gone (the event was delivered twice) | Nothing to do | untouched | n/a |

- **Deletion** is in a `finally` block in `handler.py`, so it runs on every path (RC-03, A3). It deletes the triggering
  generation of the object only, so a newer upload of the same song (a Retry) is not removed before its own event is handled.
  If the delete itself fails, the error is raised so the run shows as failed in the logs.
- **Identity (RC-01, A6):** the `uid` comes from the object path, which Storage rules tie to the signed-in uploader. The function
  looks for the record only under that `uid`, and sets only `status`. The type is read from the file's bytes and the length is
  measured from the file, never taken from the upload's content type or the record (RC-07).
- **Credentials (A7):** none. The function uses its own service account through Application Default Credentials.
- **Logs (A3):** song ids, kinds, durations and errors only. No audio data.

## Tests

From `pipeline/` with the pipeline virtualenv: `python -m pytest` includes `function/tests/` (45 tests, in-memory fakes, no
Google libraries needed). `ffmpeg`, if installed, adds a check against real MP3 and M4A encoder output.

Emulator tests (`emulator_tests/`) run the whole function, through `main.on_upload` with a real CloudEvent, against the Firestore
and Cloud Storage emulators, for each path above:

```bash
pip install -r requirements-test.txt            # in a Python 3.10 environment
PYTHON=$(which python) ./run_emulator_tests.sh   # needs Node 22 and Java 21+, like firebase/README.md
```

Two limits of the emulators: they cannot deliver the Eventarc event (the test calls the function directly), and the Storage
emulator ignores `generation` on a delete. The generation behavior is therefore checked by the request the adapter sends
(`emulator_tests/test_storage_requests.py`) and by the real-project test below.

## Deploying (Elijah runs it)

`deploy.sh` runs `gcloud functions deploy` for project `amphion-e368e`, region `us-central1`. An agent never runs it:
cloud resources, IAM and billing are Elijah's (CLAUDE.md). It reads no key file.

**Setup only Elijah can do** (never done by an agent; check each in the console before the first run):

1. A service account for the function (for example `amphion-processor`), with these roles on the project: Cloud Datastore User
   (`roles/datastore.user`, to read and update song records), Storage Object User on the Firebase bucket
   (`roles/storage.objectUser`, to read and delete uploads) and Eventarc Event Receiver (`roles/eventarc.eventReceiver`).
2. The Cloud Storage service agent needs Pub/Sub Publisher (`roles/pubsub.publisher`), which Eventarc requires for a Storage trigger.
3. The APIs `cloudfunctions`, `run`, `cloudbuild`, `eventarc` and `artifactregistry` enabled.
4. The account that runs `deploy.sh` can deploy functions and act as that service account.

Then: `BUCKET=<bucket from the Firebase console> SERVICE_ACCOUNT=<email> ./deploy.sh`.

**The one test on the real project** (the Issue's last verification step, only after a deploy):

1. Create a song record in the app, or by hand in the console, as status `processing`, and upload a short WAV to
   `uploads/{uid}/{songId}`. The log shows "passed checks" and the object disappears from Storage; the record stays `processing`.
2. Repeat with a text file renamed to `.wav`: the record becomes `failed` and the object disappears.

## Not yet (later Issues)

- The analysis (P4-02), writing results and setting Ready (P4-03), the Failed state for a timeout and Retry (P4-04) and the push
  notification (P4-05). Until P4-02 lands, a deployed function leaves every accepted song at `processing`.
- A Retry while a job is running is handled by the generation rule above; the run's own timeout is P4-04.
- A bucket lifecycle rule that deletes anything left under `uploads/` after a day would back up the `finally` block if a run is
  killed. That is a Storage setting, so it is Elijah's call; it is not added here.
