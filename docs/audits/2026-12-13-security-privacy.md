# Security and privacy audit before MVP (P8-03, #93)

Date: 2026-12-13. Code audited: `dev` at `ed92ee2`, plus the tests added in this audit's PR. Live project: `amphion-e368e`
(`us-central1`), read-only checks only. Nothing in the live project was changed.

## Result

| RC | What it asks | Result |
| --- | --- | --- |
| RC-02 | A user reaches only their own data | **Pass** |
| RC-03 | Uploaded audio is deleted when the job finishes or fails | **Pass**, with one follow-up: the bucket keeps deleted objects 7 days (#186) |
| RC-05 | Records only after Record, stops on Stop or 4:05, says why it needs the microphone | **Pass** |
| RC-06 | No secrets in the app or in git | **Pass** under the OD-03 default (Firebase client config ships in the app, as ARCHITECTURE.md A7 allows); hardening in #187 |
| RC-17 | Camera asked for only on Take Photo, with a plain reason; no full photo library access | **Pass** |

Acceptance criteria of #93:

- [x] A written checklist with each RC marked pass and how it was checked: this file.
- [x] Storage `uploads/` is empty after a test batch of 5 songs including a forced failure: `test_audit_batch.py` against the
  emulators (check 2.2), and the live bucket's `uploads/` prefix held 0 objects after a real end-to-end run (check 2.4).

Test counts from this audit:

| Suite | Command | Result |
| --- | --- | --- |
| Firestore and Storage rules | `npm run test:emulators` in `firebase/` | 24 passed before this audit; **29 passed** after adding 5 cross-user tests |
| Upload function against the emulators | `run_emulator_tests.sh` in `pipeline/function/` | **22 passed**, 2 skipped (they need the private benchmark audio, OD-04); 1 new test |
| Pipeline and function unit tests | `python -m pytest` in `pipeline/` | **173 passed** (69 of them are the function's in-memory tests) |
| iPhone app build | `xcodebuild -scheme Amphion -destination 'generic/platform=iOS Simulator' build` | **Build succeeded**; the bundle was scanned in check 3.3 |

The emulators ran on other ports (Firestore 8180, Storage 9299) because another session's emulators held the default ports.
Only the port numbers differed from `firebase/firebase.json`.

## 1. RC-02: per-user isolation

### 1.1 Re-run the rules tests

- Ran: `npm ci`, then `firebase emulators:exec --only firestore,storage --project demo-amphion "npm test"` in `firebase/`.
- Result: 24 of 24 passed on `dev` as it was.
- **Pass.**

### 1.2 Add the missing cross-user cases

The existing tests had a second user and a signed-out visitor read, update and delete the owner's existing data. They did not
cover creating new things under the owner's path, Retry on the owner's song, cross-user queries, or listing Storage folders.
Added to `firebase/test/rules.test.js` (describe block "another user cannot create, list or query across users (P8-03)"):

| New test | Checks | Result |
| --- | --- | --- |
| A second user cannot create anything new under the owner's path | Create the profile, a song and a folder on an empty database; then a new tab chunk and a second folder | Denied |
| A second user cannot retry the owner's Failed song | Failed to Processing by someone else | Denied |
| Nobody can query songs or tabs across users | Collection-group queries on `songs` (also filtered by status, as the watchdog does), `tabs` and `folders`, and listing `users`, as a second user, as the owner and signed out | Denied for all three |
| A second user cannot upload new files under the owner's folders | New objects at `uploads/alice/s2` and `artwork/alice/s2` | Denied |
| Only the owner lists her own artwork; nobody lists uploads | Listing `uploads`, `uploads/alice`, `artwork`, `artwork/alice` as a second user and signed out; reading another user's file details | Denied. The owner may list `artwork/alice` (her own artwork; `read` includes list) but not `uploads/` |

- Result: 29 of 29 passed. The rules needed no change.
- **Pass.**

### 1.3 The live rules are the tested rules

- Ran: read the current Firestore and Storage releases with the Firebase Rules API (GET only) and compared their source with
  `firebase/firestore.rules` and `firebase/storage.rules` on `dev`.
- Result: both are identical (released 2026-12-11).
- **Pass.**

### 1.4 The function checks ownership itself (A6)

- Checked: `handler.py` reads the record only under the `uid` in the upload path and discards an upload with no record there.
  `test_upload_for_another_users_song_is_rejected_deleted_and_the_record_untouched` (emulators) covers someone uploading to
  their own path with another user's song id: the other user's record is untouched and the audio is deleted.
- Checked: neither Cloud Run service allows public calls. `amphion-process-upload` has no `allUsers` or
  `allAuthenticatedUsers` invoker; `amphion-watchdog` is invokable by a service account only.
- **Pass.**

## 2. RC-03: no audio left in the cloud

### 2.1 The code paths

- `handler.handle_upload` deletes the upload in a `finally` block that wraps every path after the `uploads/` prefix check:
  accepted, rejected, unexpected error, no record, wrong status and bad path. Analysis runs inside the same `try`.
- The local copy and the separated parts live in a `tempfile.TemporaryDirectory`, removed when the block ends.
- A run killed at its 540 s timeout never reaches `finally`. The watchdog (`stuck_songs.sweep`, every 10 minutes through Cloud
  Scheduler) fails any song still Processing 30 minutes after its last change and deletes its upload.
- **Pass.**

### 2.2 A batch of 5 songs, including a forced failure (acceptance criterion)

- Added `pipeline/function/emulator_tests/test_audit_batch.py`. One user submits 5 songs through `main.on_upload` with a real
  CloudEvent against the Firestore and Storage emulators:

  | Song | Ends | How |
  | --- | --- | --- |
  | ok-1, ok-2 | Ready | The analysis returns the app's sample song; chunks are written, then Ready |
  | forced | Failed | The analysis raises an exception |
  | rejected | Failed | A text file uploaded as a WAV |
  | timeout | Failed | The run never happens (killed at its timeout); the watchdog sweep runs as if 31 minutes had passed |

- It checks that before the sweep only the timed-out song's upload is left, and after the sweep the user's `uploads/` prefix
  is empty and each song has the status above.
- Result: passed.
- **Pass.**

### 2.3 The other emulator tests

- Ran: all of `pipeline/function/emulator_tests` (the same command as `run_emulator_tests.sh`, on the other ports).
- Result: 22 passed, 2 skipped. They include success, over-length, wrong type, another user's song id, a Ready song, a repeated
  event, a forced exception and the watchdog paths, each asserting the object is gone.
- **Pass.** These tests are not run in CI yet; filed as #188.

### 2.4 The live bucket

- Ran (read-only): counted objects under `gs://amphion-e368e.firebasestorage.app/uploads/`, without printing user ids.
- Result: at first 1 object, which the Cloud Run log showed was an end-to-end test song in the middle of processing. A few
  minutes later, after that run finished: **0 objects** under `uploads/`, and 0 under `artwork/`.
- **Pass.**

### 2.5 Follow-up: soft delete keeps deleted audio for 7 days

- Ran (read-only): `gcloud storage buckets describe` and `gcloud storage ls --soft-deleted` on the bucket.
- Result: the bucket has Google Cloud's default soft delete policy (7 days). 21 deleted objects under `uploads/` were still
  recoverable by project admins. Users cannot reach them, but they are cloud copies of audio after the job ended. There is also no
  lifecycle rule on `uploads/` as a backup to the function.
- Turning soft delete off is a cloud setting, so it is Elijah's: filed as **#186** (`human-task`).

## 3. RC-06: secrets

### 3.1 Git history

gitleaks is not installed on this Mac, so the history was searched with `git log --all -p -G<pattern>` (extended regular
expressions) over every commit on every ref (1,073 commits, 657 paths).

| Pattern | Commits with a match |
| --- | --- |
| Google API key (`AIza` + 35 characters) | 0 |
| Private key block (`BEGIN ... PRIVATE KEY`), `"private_key"`, `"type": "service_account"` | 0 |
| Google OAuth client id or reversed client id with a real number, `GOCSPX-` client secret, `client_secret` | 0 |
| GitHub tokens (`ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_`, `github_pat_`) | 0 |
| AWS (`AKIA`), Slack (`xox?-`), OpenAI and Anthropic (`sk-`, `sk-ant-`), FCM server key, certificates | 0 |
| `password = "..."` | 60 commits, all in iOS test files (fixed emulator test passwords such as `guitar123`, never a real account) |

- Files ever added under sensitive names (`GoogleService-Info.plist`, `*.local.xcconfig`, `.env*`, `*.p8`, `*.p12`, `*.pem`,
  `*.key`, `serviceAccount*`, `credentials*`): none.
- `git check-ignore` confirms `.gitignore` covers `ios/GoogleService-Info.plist`, `ios/Amphion/GoogleService-Info.plist` and
  `ios/Config/GoogleSignIn.local.xcconfig`; neither file is tracked.
- No GitHub workflow uses `secrets.` or `pull_request_target`.
- **Pass.**

### 3.2 Cloud credentials

- Ran (read-only): `gcloud iam service-accounts keys list --managed-by=user` for each of the project's 5 service accounts.
- Result: 0 user-managed keys. The function and the watchdog use their service accounts through Application Default
  Credentials, never a key file (A7).
- **Pass.**

### 3.3 The app bundle

- Built the app from this branch (`xcodebuild ... -derivedDataPath /tmp/dd93 build`, no signing) and searched every file in
  `Amphion.app` for the patterns in 3.1. Result: no matches. Without a local `GoogleService-Info.plist` the bundle holds no
  Firebase config at all.
- Also searched the latest local Debug build that Elijah's checkout produced (it includes his local `GoogleService-Info.plist`):
  - The Google API key appears only in `GoogleService-Info.plist`, as expected. The file holds the standard client keys
    (API key, app id, client id, reversed client id, sender id, project id, bucket, bundle id). No secret, private key or
    service account.
  - `client_secret` and `service_account` appear only as text inside the gRPC and AppAuth libraries (parameter names), not
    as values.
- Shipping the Firebase client config in the app is the OD-03 default (ARCHITECTURE.md A7): public config, protected by the
  security rules. Read literally, RC-06 says no API keys in the app, so OD-03 and the RC-06 wording are Elijah's to settle.
- The iOS API key is limited to 27 Firebase and Google APIs, but its iOS app restriction lists no bundle id. Restricting it to
  `com.etabor3096.amphion` is cheap hardening, and a cloud change: filed as **#187** (`human-task`).
- **Pass** under the OD-03 default.

## 4. RC-05 and RC-17: microphone and camera

| Check | Where | Result |
| --- | --- | --- |
| Microphone prompt says why | `NSMicrophoneUsageDescription`, in the project build settings and in the built `Info.plist`: "Amphion uses the microphone only while you tap Record, to turn the song you record into a tab." | Pass |
| Microphone asked for only on the user's tap | `RecordingModel.allowMicrophone()` calls `AVAudioApplication.requestRecordPermission` only after the user taps Allow Microphone on the explainer | Pass |
| Recording stops at 4:05 | `SystemAudioRecorder` starts with `record(forDuration: limit)`, limit 245 s (`AudioImport.limit`) | Pass |
| No background listening | The built `Info.plist` has no `UIBackgroundModes` | Pass |
| Camera prompt says why | `NSCameraUsageDescription`: "Amphion uses the camera only when you choose Take Photo, to make a picture for your song." | Pass |
| Camera asked for only on Take Photo | `ChangePhotoButton.takePhoto()` calls `CameraAccess.request()` (`AVCaptureDevice.requestAccess`) | Pass |
| No full photo library access | Artwork uses `PhotosPicker`; there is no `NSPhotoLibraryUsageDescription` | Pass |

Both strings are plain, short and in Amphion's voice (POLICY.md, User-facing language).

## Follow-up Issues

| Issue | What | Who |
| --- | --- | --- |
| #186 | Turn off Storage soft delete so deleted audio is not kept 7 days (and optionally a 1-day lifecycle rule on `uploads/`) | Elijah (cloud setting) |
| #187 | Restrict the iOS API key to the app's bundle id; settle OD-03 and the RC-06 wording | Elijah (cloud setting, decision) |
| #188 | Run the upload function's emulator tests in CI | Agent |

## Not checked

- The emulators cannot deliver the Eventarc event; the tests call the function directly (as the existing tests do).
- The iPhone app's unit and UI tests were not re-run here: this audit changes no app code. The bundle scan used a build.
- No penetration test of the live project with a second real account; cross-user access was checked with the emulators and by
  confirming the live rules match the tested ones.
