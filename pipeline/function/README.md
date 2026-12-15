# pipeline/function/: the upload-triggered function (P4-01) and the watchdog (P4-04)

The Cloud Run function that starts when an audio file lands in Cloud Storage (DD-05). It checks the upload (P4-01), runs the
P1 analysis pipeline on it (P4-02, `analysis.py`), stores the result and sets the song Ready (P4-03, `results.py`), and deletes
the upload. The app
never calls it (ARCHITECTURE.md A2). It runs as a container (`../Dockerfile`) on Cloud Run, because the analysis stack cannot
be built by a plain function source deploy (decided 2026-12-09, #64).

## What it does for each object

Trigger: the Cloud Storage event `google.cloud.storage.object.v1.finalized` on the Firebase bucket. Code: `main.py`
(entry point `on_upload`), `handler.py` (the logic), `audio_check.py` (type and length), `adapters.py` (Firestore and Cloud
Storage), `analysis.py` (the pipeline step).

| Upload | What happens | Song record | The audio |
| --- | --- | --- | --- |
| Not under `uploads/` (for example artwork) | Ignored | untouched | kept |
| `uploads/{uid}/{songId}`, record exists under that `uid`, status `processing`, valid MP3, M4A or WAV up to 4:05 (245.2 s) and 150 MB | Accepted, analyzed and stored (below) | `ready`, set only after every chunk is written (A5); `failed` if the analysis or the write fails | deleted |
| Same, but wrong type, empty, too large or too long | Rejected | set to `failed` | deleted |
| Same, but an unexpected error while checking or analyzing | Failed | set to `failed` | deleted |
| No record under that `uid` (for example someone uploads to their own path with another user's song id) | Discarded | nothing is touched, nobody else's record is ever read or changed | deleted |
| Record exists but is `ready` or `failed` (a stray second upload) | Discarded | status kept | deleted |
| Path is not exactly `uploads/{uid}/{songId}` | Discarded | untouched | deleted |
| Object already gone (the event was delivered twice) | Nothing to do | untouched | n/a |
| Same event again while a run for it is still going (the object is still there) | Analyzed again, but stores nothing if the song is no longer `processing` by then; if both runs saw `processing`, the second keeps the first one's chunks | untouched by the second run | deleted |

- **Deletion** is in a `finally` block in `handler.py`, so it runs on every path (RC-03, A3). It deletes the triggering
  generation of the object only, so a newer upload of the same song (a Retry) is not removed before its own event is handled.
  If the delete itself fails, the error is raised so the run shows as failed in the logs.
- **Identity (RC-01, A6):** the `uid` comes from the object path, which Storage rules tie to the signed-in uploader. The function
  looks for the record only under that `uid`, and sets only `status`. The type is read from the file's bytes and the length is
  measured from the file, never taken from the upload's content type or the record (RC-07).
- **Credentials (A7):** none. The function uses its own service account through Application Default Credentials.
- **Logs (A3):** song ids, kinds, durations and errors only. No audio data.

## The analysis (P4-02)

`analysis.py` runs `amphion_pipeline.run.analyze`, the same code as the command line (`python -m amphion_pipeline`), on the
checked local copy. The copy is renamed with its real type (read from its bytes) so the decoder picks the right reader.

- **Same result as the command line.** `emulator_tests/test_analysis_matches_cli.py` runs benchmark songs through
  `main.on_upload` against the emulators and compares the document with the command line's, field for field.
- **Not found and Unknown (RC-11).** A part with no notes is `null` ("No bass part found"), never an empty tab. Key, tempo and
  tuning offset are `null` when they cannot be determined.
- **Nothing but the result leaves the job (RC-03).** The separated guitar and bass parts are written only in the job's own
  temporary folder, next to the downloaded copy, and that folder is deleted when the job ends, on every path. The other
  separated parts stay in memory. Any pipeline error marks the song Failed, with no result (RC-09).
- **Storing it (P4-03, `results.py`).** The document is split into chunks of 16 bars per part (`firebase/SCHEMA.md`). Every
  chunk is written in one batch, which Firestore applies all together or not at all, and any chunk left from an earlier
  result is removed in the same batch. Then a transaction sets the record to `ready` with the key, tempo, tuning, `flaggedCount`
  (notes and chords below the thresholds in `../confidence.json`, P6-01),
  `chunkCount` and `parts`, only if it is still `processing`. A song deleted (or failed by the watchdog) during the job gets
  its new chunks removed again. A run that finds the song no longer `processing` before writing stores nothing. If another run of
  the same upload (a duplicate event) set it Ready between this run's check and its transaction, the chunks are kept: they
  have the same ids and come from the same audio, and removing them would leave a Ready song with no tab. A write error raises, so the song ends Failed. The log line says only the song id and the
  counts.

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

From `pipeline/` with the pipeline virtualenv: `python -m pytest` includes `function/tests/` (69 tests, in-memory fakes, no
Google libraries needed). `ffmpeg`, if installed, adds a check against real MP3 and M4A encoder output.

Emulator tests (`emulator_tests/`) run the whole function, through `main.on_upload` with a real CloudEvent, against the Firestore
and Cloud Storage emulators, for each path above, plus a forced exception in the job and the watchdog (the emulator cannot
backdate a record, so those tests run the sweep as if 31 minutes had passed). `test_audit_batch.py` (P8-03) runs a batch of 5
songs (two Ready, a forced failure, a rejected file and a timeout) and checks that nothing is left under `uploads/`. CI does not
run these yet (#188):

```bash
pip install -r requirements-test.txt            # in a Python 3.10 environment
PYTHON=$(which python) ./run_emulator_tests.sh   # needs Node 22 and Java 21+, like firebase/README.md
```

The analysis test (`test_analysis_matches_cli.py`) is skipped unless `AMPHION_BENCHMARK_AUDIO` points at the private benchmark
audio (OD-04), and it needs the full stack (`../requirements.txt`) in the same environment. It takes a few minutes per song.

Two limits of the emulators: they cannot deliver the Eventarc event (the test calls the function directly), and the Storage
emulator ignores `generation` on a delete. The generation behavior is therefore checked by the request the adapter sends
(`emulator_tests/test_storage_requests.py`) and by the real-project test below.

## Deploying (Elijah runs it)

`deploy.sh` runs `gcloud run deploy --source ..` for project `amphion-e368e`, region `us-central1`: Cloud Build builds
`../Dockerfile` (the pinned analysis stack, installed the same way as the Python CI job, and the Demucs model), and the image
runs as the Cloud Run service `amphion-process-upload` with 16 GiB of memory, 8 vCPUs, one song at a time and a 540 s timeout (sizing and measured times:
`docs/decisions/RC-08-cloud-processing-time.md`).
The first run also creates the Eventarc trigger `amphion-upload-finalized` for the bucket. Every run then sets that trigger's
Pub/Sub subscription to a 600 s acknowledgement deadline: Eventarc's default is 10 s, so a song that takes longer was handed
to the service again and again while it ran (five runs of one song on the first real upload). No local Docker is needed. An agent
never runs it: cloud resources, IAM and billing are Elijah's (CLAUDE.md). It reads no key file. (On 2026-12-10 Elijah had the
agent run the first setup and deploy for him, with his own gcloud login.)

The image was first built on Cloud Build on 2026-12-10 (there is no Docker on the development Mac). If a build fails, the
build log names the step. If the earlier P4-01 function `amphion-process-upload` was ever deployed with
`gcloud functions deploy`, delete it first (`gcloud functions delete amphion-process-upload --gen2 --region us-central1`), since
the Cloud Run service takes the same name.

**Setup only Elijah can do** (never done by an agent; check each in the console before the first run):

1. A service account for the function (for example `amphion-processor`), with these roles on the project: Cloud Datastore User
   (`roles/datastore.user`, to read and update song records), Storage Object User on the Firebase bucket
   (`roles/storage.objectUser`, to read and delete uploads) and Eventarc Event Receiver (`roles/eventarc.eventReceiver`).
   `deploy.sh` also gives it Cloud Run Invoker on the service, because Eventarc calls the service as that account.
2. The Cloud Storage service agent needs Pub/Sub Publisher (`roles/pubsub.publisher`), which Eventarc requires for a Storage trigger.
3. The APIs `cloudfunctions`, `run`, `cloudbuild`, `eventarc` and `artifactregistry` enabled.
4. The account that runs `deploy.sh` can deploy to Cloud Run, create Eventarc triggers, update Pub/Sub subscriptions and act
   as that service account.

Then: `BUCKET=<bucket from the Firebase console> SERVICE_ACCOUNT=<email> ./deploy.sh`.

**The watchdog** (`deploy_watchdog.sh`), after the function above. Once, before the first run: enable the Cloud Scheduler API,
create a service account for the scheduler (for example `amphion-scheduler`), and deploy the index with
`npx firebase deploy --only firestore:indexes --project amphion-e368e` from `firebase/`. Then:
`BUCKET=<bucket> SERVICE_ACCOUNT=<function account> SCHEDULER_ACCOUNT=<scheduler account> ./deploy_watchdog.sh`. It deploys
`amphion-watchdog` without public access, lets only the scheduler account invoke it, and creates the 10-minute schedule.

**The one test on the real project** (the Issue's last verification step, only after a deploy):

1. Create a song record in the app, or by hand in the console, as status `processing`, and upload a short WAV to
   `uploads/{uid}/{songId}`. The log shows "passed checks", then "ready" with the chunk count; the object disappears from
   Storage, the record becomes `ready` and its `tabs` collection holds the chunks. A short WAV of silence gives no notes, so
   `parts` is empty; a real song recording shows both parts.
2. Repeat with a text file renamed to `.wav`: the record becomes `failed` and the object disappears.

## Not yet (later Issues)

- The push notification (P4-05).
- A Retry while a job is running is handled by the generation rule above.
- A bucket lifecycle rule that deletes anything left under `uploads/` after a day would back up the `finally` block if a run is
  killed. That is a Storage setting, so it is Elijah's call; it is not added here.
