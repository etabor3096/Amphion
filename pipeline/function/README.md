# pipeline/function/: the upload-triggered function (P4-01) and the watchdog (P4-04)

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

## The watchdog (P4-04)

A run killed at its timeout never reaches the `finally` block, and a phone that never finished its upload never starts a run.
Either way the song would stay Processing. `stuck_songs.py` (entry point `on_watchdog` in `main.py`, called every 10 minutes
by Cloud Scheduler) finds every song still `processing` whose record has not changed for 30 minutes (`STUCK_AFTER`, longer
than the 540 s run timeout plus a slow upload). It sets the song `failed` and deletes any upload left under
`uploads/{uid}/{songId}` (RC-03). The app then shows Failed with Retry.

- "Not changed" is the record's own update time, kept by Firestore. The app's Retry (Failed back to Processing) updates it, so
  a retried song gets the full 30 minutes again. No field is added to the record (A8).
- The update is a transaction that checks the record is still `processing` and unchanged since the watchdog read it, so a song
  retried meanwhile is never failed.
- The query covers all users' `songs` by `status`, which needs the collection-group index in `firebase/firestore.indexes.json`
  on the real project. The emulator needs none.
- The status stays exactly `failed`: the app shows "Couldn't process this song" for every cause (the demo's wording). Storing
  a reason would need a new field (A8).

## Tests

From `pipeline/` with the pipeline virtualenv: `python -m pytest` includes `function/tests/` (52 tests, in-memory fakes, no
Google libraries needed). `ffmpeg`, if installed, adds a check against real MP3 and M4A encoder output.

Emulator tests (`emulator_tests/`) run the whole function, through `main.on_upload` with a real CloudEvent, against the Firestore
and Cloud Storage emulators, for each path above, plus a forced exception in the job and the watchdog (the emulator cannot
backdate a record, so those tests run the sweep as if 31 minutes had passed):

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

**The watchdog** (`deploy_watchdog.sh`), after the function above. Once, before the first run: enable the Cloud Scheduler API,
create a service account for the scheduler (for example `amphion-scheduler`), and deploy the index with
`npx firebase deploy --only firestore:indexes --project amphion-e368e` from `firebase/`. Then:
`BUCKET=<bucket> SERVICE_ACCOUNT=<function account> SCHEDULER_ACCOUNT=<scheduler account> ./deploy_watchdog.sh`. It deploys
`amphion-watchdog` without public access, lets only the scheduler account invoke it, and creates the 10-minute schedule.

**The one test on the real project** (the Issue's last verification step, only after a deploy):

1. Create a song record in the app, or by hand in the console, as status `processing`, and upload a short WAV to
   `uploads/{uid}/{songId}`. The log shows "passed checks" and the object disappears from Storage; the record stays `processing`.
2. Repeat with a text file renamed to `.wav`: the record becomes `failed` and the object disappears.

## Not yet (later Issues)

- The analysis (P4-02), writing results and setting Ready (P4-03) and the push notification (P4-05). Until P4-02 lands, a
  deployed function leaves every accepted song at `processing`, and the watchdog then marks it `failed` after 30 minutes.
- A Retry while a job is running is handled by the generation rule above.
- A bucket lifecycle rule that deletes anything left under `uploads/` after a day would back up the `finally` block if a run is
  killed. That is a Storage setting, so it is Elijah's call; it is not added here.
