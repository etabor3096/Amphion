# Stored format

What Firestore and Cloud Storage hold, and who may write it. `firestore.rules` and `storage.rules` enforce the "app"
column; the processing service uses the Admin SDK and is not bound by them. The tab format is RC-20 schema version 1
(`pipeline/rc20.schema.json`), stored in chunks as below (P4-03, #65). Changing this format needs a schema version bump and
Elijah's approval (ARCHITECTURE.md rule A8). The service writes it in `pipeline/function/results.py`; the app reads it with
`ios/Models/TabChunk.swift`.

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
| `flaggedCount` | integer: notes and chords still marked unsure, that is below their threshold in `pipeline/confidence.json` (P6-01) and not edited | service, with Ready; then app as the user confirms them |
| `schemaVersion`, `key`, `bpm`, `tuningOffsetCents`, `beatsPerBar` | as in `pipeline/rc20.schema.json`; null is Unknown (RC-11) | service, with Ready |
| `chunkCount` | integer: how many chunks each stored part has | service, with Ready |
| `parts` | list of `guitar` and `bass`: the note parts that were found. A part left out is "not found" (US-08) | service, with Ready |

The service sets `status` to `ready` in the same update as the fields marked "with Ready", and only after every chunk is
written (A5). The app shows a tab only when `status` is `ready` and all `chunkCount` chunks of `chords` and of each part in
`parts` are there; otherwise it shows nothing rather than part of a tab (RC-09).

## `users/{uid}/songs/{songId}/tabs/{part}_{index}`

Written by the service. The app may read and delete a chunk and change only its `notes` and `chords`.

The song is cut into bar ranges: chunk `index` starts on downbeat number `index × 16` (16 bars per chunk), or at
`index × 30` seconds when the song has no bars. Chunk 0 starts at 0 s and the last one ends at the song's analyzed
length. Every part has the same ranges. Each note, chord, beat and downbeat is in the chunk where it starts.

| Field | Type | In |
| --- | --- | --- |
| `schemaVersion` | 1 | every chunk |
| `part` | `guitar`, `bass` or `chords` (the same as the id's first word) | every chunk |
| `index` | integer from 0 | every chunk |
| `startTime`, `endTime` | seconds of song time (RC-18) | every chunk |
| `firstBar` | the bar the chunk starts on, from 0, or null when the song has no bars | every chunk |
| `notes` | list of RC-20 notes, unchanged | `guitar_*`, `bass_*` |
| `chords` | list of RC-20 chord segments, unchanged | `chords_*` |
| `beats`, `downbeats` | lists of seconds | `chords_*` |

Size: no chunk may be over 500 KB (the service fails the song rather than write one). On the benchmark's 3-minute
songs the largest chunk is about 25 KB, and a made-up 4:05 song at 200 bpm with 4 guitar notes on every beat stays under
250 KB.

## Cloud Storage

| Path | Holds | App may |
| --- | --- | --- |
| `uploads/{uid}/{songId}` | The song's audio while it is processed; MP3, M4A or WAV up to 150 MB | write, delete |
| `artwork/{uid}/{songId}` | The song's picture; JPEG, PNG or HEIC up to 1 MB | read, write, delete |
