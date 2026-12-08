# Stored format

What Firestore and Cloud Storage hold, and who may write it. `firestore.rules` and `storage.rules` enforce the "app"
column; the processing service uses the Admin SDK and is not bound by them. Tab chunks are settled by P4-03 (#65), which
adds them here. Changing this format later needs Elijah's approval (ARCHITECTURE.md rule A8).

## `users/{uid}`

| Field | Type | Written by |
| --- | --- | --- |
| `displayName` | string, up to 100 characters | app |
| `settings` | map | app |

## `users/{uid}/folders/{folderId}`

| Field | Type | Written by |
| --- | --- | --- |
| `name` | string, 1 to 60 characters | app |
| `createdAt` | timestamp | app |

## `users/{uid}/songs/{songId}`

| Field | Type | Written by |
| --- | --- | --- |
| `title` | string, 1 to 200 characters | app |
| `artist` | string up to 200 characters, or null | app |
| `folderId` | string or null (one folder per song) | app |
| `duration` | seconds, above 0 and at most 245.2 | app, once, at creation |
| `audioSha256` | 64 lowercase hex characters | app, once, at creation |
| `createdAt` | server timestamp | app, once, at creation |
| `status` | `processing`, `ready` or `failed` | app: `processing` at creation and on Retry. Service: the rest |
| `artworkUpdatedAt` | timestamp or null: set when the song has its own picture | app |
| `flaggedCount` | notes and chords still marked unsure | service, then app as the user confirms them |
| `schemaVersion`, `key`, `bpm`, `tuningOffsetCents`, `beatsPerBar` | as in `pipeline/rc20.schema.json` | service |

## `users/{uid}/songs/{songId}/tabs/{instrument}_{chunk}`

Written by the service. The app may read and delete a chunk and change only its `notes` and `chords`.

## Cloud Storage

| Path | Holds | App may |
| --- | --- | --- |
| `uploads/{uid}/{songId}` | The song's audio while it is processed; MP3, M4A or WAV up to 150 MB | write, delete |
| `artwork/{uid}/{songId}` | The song's picture; JPEG, PNG or HEIC up to 1 MB | read, write, delete |
