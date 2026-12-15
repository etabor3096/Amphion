# ios/

The native iPhone app: Swift, SwiftUI and AVFoundation, iOS 17 or later (SDD 5.1, DD-04, RC-14).

Belongs here: the Xcode project and everything it builds. Planned layout (ARCHITECTURE.md, Repository layout):
`App/`, `Features/` (one folder per screen), `Services/`, `Models/`, `DesignSystem/`.

Does not belong here: the React click-through demo (`../demo/`), the processing code (`../pipeline/`), or secrets.
`GoogleService-Info.plist` stays out of git (RC-06, OD-03).

## Build, test and run

From `ios/`. Tested with Xcode 27.2; the project format needs Xcode 16 or later.

```sh
xcodebuild -scheme Amphion -destination 'platform=iOS Simulator,name=iPhone 17' build test
```

Use the name of an iPhone simulator you have installed. To run the app, open `Amphion.xcodeproj` in Xcode and press Run.

That command runs the unit tests (`AmphionTests`) and the UI tests (`AmphionUITests`, which drive the running app).
One UI test saves each tab in light and dark. It is skipped unless you give it an existing folder:

```sh
TEST_RUNNER_SCREENSHOT_DIR=/absolute/path/to/folder \
  xcodebuild -scheme Amphion -destination 'platform=iOS Simulator,name=iPhone 17' test \
  -only-testing:AmphionUITests/AppShellUITests/testCaptureScreenshots
```

The files are named `<tab>-<look>-after.png`. Move each into its view's folder in `../docs/screenshots/`.

### Sign-in, songs and the Firebase emulators

Sign-in uses Firebase Auth; song records and uploads use Cloud Firestore and Cloud Storage (Swift package
`firebase-ios-sdk`, products `FirebaseAuth`, `FirebaseFirestore`, `FirebaseStorage`; P2-02, P3-05). Google sign-in adds
Google's `GoogleSignIn-iOS` package (P2-03). With
`GoogleService-Info.plist` in `App/` (from Elijah, never committed), the app uses the real project. A Debug build without
it, or launched with `-use-auth-emulator`, uses the emulators on this Mac instead (`Services/FirebaseSetup.swift`). Start
them before the tests, from `../firebase/` (Node 22; Firestore and Storage need Java 21 or later):

```sh
npm ci
npx firebase emulators:start --only auth,firestore,storage --project demo-amphion
```

The emulators enforce the real security rules from `../firebase/`. `AmphionTests/FirebaseAuthEmulatorTests`,
`AmphionTests/FirebaseSongCloudEmulatorTests`, `AmphionUITests/SignInUITests`, `AmphionUITests/AccountUITests` and `AmphionUITests/LibraryEmulatorUITests` skip when they are not running, unless
`TEST_RUNNER_AMPHION_REQUIRE_AUTH_EMULATOR=1` is set, as CI does. Every other UI test launches with `-uitest-signed-in`
(Debug builds only, `Services/StandInAuthBackend.swift` and `Services/StandInSongCloud.swift`): a stand-in account and an
in-memory song list, so it doesn't need the emulators. `-uitest-upload-fails` makes the stand-in's first upload fail; `-uitest-processing-fails` makes the first song sent end
Failed; `-uitest-failed-song-without-audio` starts the list with a Failed song whose audio isn't on the phone. The
stand-in list also holds the Ready sample song, unless `-uitest-empty-library` asks for a new user's empty Library.

**Continue with Google** (P2-03, `Services/GoogleSignInPicker.swift`) uses Google's `GoogleSignIn` Swift package: Google's
own sheet, then Firebase Auth signs in with Google's tokens, creating the account the first time. Closing the sheet leaves
the person on sign-in with no message. For the real project, Elijah once: turns on Google under Authentication > Sign-in
method, downloads `GoogleService-Info.plist` again (it then has the client ID) into `App/`, and runs
`tools/google-sign-in-config.sh`. That writes `Config/GoogleSignIn.local.xcconfig` (not in git) with the scheme Google uses
to return to the app (`Config/Info.plist`). With the emulators, Google's sheet can't run, so a stand-in Google account signs
in (`Services/EmulatorGoogleAccountPicker.swift`, Debug only): `-uitest-google-email <email>` picks its email and
`-uitest-google-cancels` acts as if the sheet was closed.

**Terms of Use and Privacy Policy** (P2-05, RC-16, `Features/Settings/LegalScreen.swift`) open from Settings' About card.
The text is in `Models/LegalText.swift`: the demo's `legalText.ts`, marked draft on screen until OD-07 is decided. The
Terms state that users need the right to use the audio they record or upload (RISK-05).

**Account** (P7-06, `Features/Settings/AccountScreen.swift`) opens from Settings' Account card. It shows how the person
signs in and their email, edits the display name (kept by Firebase Auth and in `users/{uid}`, so it is there after a
relaunch), and has Sign out. Email accounts can change their password or email; both ask for the current password first,
and a new email changes only when the link sent to it is opened. Google accounts see "Managed by Google" and no password
or email options (DD-10).

Make Tab writes the song's record (status Processing) and then uploads the exact local file to `uploads/{uid}/{songId}`
(`Models/SongsModel.swift`). The Library shows it as Processing with the upload's progress. A failed upload keeps the
local copy and shows Retry; unfinished uploads are remembered and sent again when the app next opens, unless the song is
no longer Processing. A song the service failed (or the watchdog failed after 30 minutes, `pipeline/function/README.md`)
shows "Couldn't process this song" with Retry, which sets it back to Processing and, once the server has that, sends the
copy on this phone again. Without that copy the card offers Delete instead (P4-04).

The Library (P7-01, `Features/Library/LibraryScreen.swift`) is the live Firestore list, newest first: status changes
show on the card without a refresh, and Firestore's cache on the phone keeps the list after a relaunch. Each card shows
the title, artist, status, the date added (Today, Yesterday or the date) and length; a Ready card adds key and tempo
(Unknown when the service couldn't find them) and opens its tab, read from the server's chunks (`SongCloud.tab`). A new
user sees "No songs yet" with buttons to Add Song.

Each card's More button (or a long press) offers Edit details and Delete (P7-02, US-03). Edit details
(`Features/Library/EditDetailsSheet.swift`) changes the name and artist; the write is queued on the phone like a new
song's record, so it lands when the phone is back online and lasts after a relaunch. Delete asks first, then removes the
record, its tab chunks, its artwork and any upload left in Storage (`SongCloud.deleteSong`), and the audio on this phone.

Folders (P7-03, US-16, `Features/Library/FolderChips.swift`): chips for All Songs and each folder, with song counts, and
New Folder. A chip narrows the list to its folder; the folder's menu (or a long press on its chip) renames or deletes it.
Deleting asks first and, in one Firestore batch, deletes the folder and moves its songs back to All Songs, so no song is
ever deleted. A song's More menu has Move to Folder (one folder per song, DD-11), and the review step offers the folders
too. Folder names are 1 to 60 characters, and two folders can't share a name.

Search, filter and sort (P7-04, US-17, `Models/LibraryQuery.swift`, `Features/Library/LibrarySearch.swift` and
`FilterSortSheet.swift`) work on the songs already on the phone, inside the chosen folder. Search matches the title or
artist, ignoring capitals. The filter menu limits by date saved (Last 7 days, Last 30 days or a custom range of whole
days) and by one or more artists, and sorts by Newest, Oldest, Song name A–Z or Artist A–Z (no artist goes last).
Active filters show as chips that remove themselves when tapped, with Clear all; nothing matching says "No songs match".
`-uitest-more-songs` gives the stand-in cloud three more songs to search.

Artwork (P7-05, US-18, RC-17, `Features/Artwork/`): every song shows generated art (four designs from the demo, picked
from the song's ID) until the user changes it. Change Photo on the Song screen offers Choose from Photos (the system photo
picker, so Amphion never asks for the photo library), Take Photo (the camera permission is asked only then), and Reset to
Default. A photo must be JPEG, PNG or HEIC and at most 15 MB, or it is refused with a message. The crop step ("Move and
scale") keeps a square, which is stored as a JPEG of at most 1024 × 1024 pixels and 1 MB (`Models/ArtworkImage.swift`) at
`artwork/{uid}/{songId}`; then the song's `artworkUpdatedAt` is set, and other iPhones fetch the new picture when their
live list shows the new date. The picture shows on the Song screen and the Library card at once, while it uploads; a
failed upload puts the old picture back and says so. Fetched pictures are kept in the phone's Caches folder
(`Services/ArtworkCache.swift`), so they show after a relaunch without the network. With the stand-in cloud,
`-uitest-artwork-photo png|gif|large` hands Choose from Photos a made-up photo instead of opening the system picker,
and `-uitest-artwork-upload-fails` makes the first artwork upload fail. Taking a photo is checked by hand on an iPhone,
as the simulator has no camera.

Recording (`AmphionUITests/RecordUITests`) launches the app with `-uitest-fake-recorder` (Debug builds only,
`Services/ScriptedAudioRecorder.swift`), because a simulator may have no microphone input and a hosted CI runner has none.
It replaces the microphone only: the permission prompt, the screens and the local audio store are real. The same tests save
their screens as `record-<screen>-after.png` when `TEST_RUNNER_SCREENSHOT_DIR` is set. The replay test skips on a simulator
with no audio output. Recording with the real microphone is checked by hand on an iPhone, including denying permission.
The app sets no background audio mode, and the Record screen ends a recording when the app goes to the background or the
user leaves the screen (RC-05).

After recording or importing, the review step (`Features/AddSong/ReviewScreen.swift`) asks for the song name and an
optional artist, and hands a `SongDraft` to the upload step (P3-05).

- The folders are synced with the project: a file added to `App/`, `Features/`, `Services/`, `Models/`, `DesignSystem/`,
  `AmphionTests/` or `AmphionUITests/` is part of its target without editing the project file. Xcode copies other file types, hidden ones
  too, into the app as resources, so don't add `.gitkeep` files.
- `DesignSystem/` holds the demo's colors, type sizes and fonts. A unit test reads `../demo/src/index.css` and fails if
  the colors differ. The fonts are the demo's Latin subsets of Fraunces and Outfit, converted from WOFF to TTF; their
  licenses are in `DesignSystem/Fonts/`.
- Dependencies come through Swift Package Manager. There are none yet; the Firebase SDK is added in P2.
- iPhone only, iOS 17.0 or later (RC-14), portrait only (Elijah, 2026-11-29). `AmphionTests` checks these on the built
  app.
- The bundle ID is `com.etabor3096.amphion`. It is registered with Firebase project `amphion-e368e` (P0-03; see "Cloud project" in `ARCHITECTURE.md`).

## The Song screen and the sample song

`Models/TabLayout.swift` turns the tab data (RC-20) into rows of bars; the playhead, taps and notes share its mapping.
With the stand-in cloud (`-uitest-signed-in`), Debug builds list one sample song: an original riff and its exact tab,
made by `tools/make_sample_song.py` into `Services/Sample/` and left out of Release builds.

## Playback and the song clock

`Services/PlaybackEngine.swift` plays the local file and is the only source of song time (rule A1): it reads the
player's render time, and synced views ask it once per screen refresh (`Features/Song/FrameReader.swift`). At full speed the player goes straight to the
output; below that it goes through `AVAudioUnitTimePitch`, which keeps the pitch and runs the player slightly ahead,
which the clock takes off. For an A-B loop the rest of the loop and then the looped part are queued up front, so it
repeats with no gap, and the clock wraps the same way (`PlaybackTimeline`). `PlaybackEngineTests` renders the engine
offline and checks song time against the samples that come out.

While a song plays, the tab scrolls smoothly with it (`Features/Song/PlayheadFollower.swift`, #184). Each refresh it
scrolls an invisible marker to the top of the screen. The marker moves down the tab with song time, so the row being
played starts a row down and reaches the top just as the playhead moves on, with the next row always in view. Rows
report where they are only while on screen, because the lazy stack lays out rows it is preparing off screen at places
they won't be drawn. Scrolling by hand pauses following until "Back to playhead" or Play. A leap in song time while playing (a tap to jump, a loop starting over) brings the playhead back with one animated scroll. With Reduce Motion the tab moves a row at a time
without animating.

The clock also takes off the delay iOS reports for the current speaker or headphones, plus the user's own adjustment
(Settings, Sound delay).

A song plays only if this phone holds the very audio its tab was made from (`LocalAudioStore.matches`); otherwise the
tab shows with a message and Play is off. The screen stays on only while a song is playing.

## Editing notes

Press and hold a note on the Song screen to open the note editor (`Features/Song/NoteEditorSheet.swift`, US-11): change
the fret, move the note to another string at the same pitch (only strings that can play it, and are not already sounding,
are offered), or delete it. Press and hold an empty spot on a string to add an open-string note on the nearest beat. The
edit functions are in `Models/NoteEdits.swift`; every edit marks the note user-edited (RC-20), so it never shows a "?".

Tap a chord name above the tab to see its finger diagram (`Features/Song/ChordDiagramSheet.swift`, US-08, P5-10,
OQ-06). Guitar shows one common shape for each of the 24 major and minor chords; bass shows where the chord's root is in
the first five frets (`Models/ChordShapes.swift`). VoiceOver reads a text alternative such as "G major, open position",
and each bar offers "Show chord" as an action. The sheet has Play from here and Change chord.

Press and hold a chord name above the tab to pick the right chord (`Features/Song/ChordPickerSheet.swift`, US-11). VoiceOver
offers the same as a "Change chord" action on each bar. The list is every major and minor chord, the only names the tab
format allows (`pipeline/rc20.schema.json`); `Models/ChordEdits.swift` renames the chord and marks it user-edited.

Every edit is saved at once (P6-05, US-11): `Models/TabEditor.swift` works out which stored chunks the edit changed
(`Models/TabChunking.swift`, the same "chunk where it starts" rule as the service) and `SongCloud.saveTab` rewrites only
their `notes` or `chords`, the only fields the rules let the app change (`../firebase/SCHEMA.md`), plus the song's
`flaggedCount`. Firestore queues the
write on the phone, so an edit made offline is sent when the connection returns, also after a relaunch. **Undo** next to
the tab heading takes edits back one at a time, newest first, and saves that too. The undo history lasts for the app
session, also when the song is closed and opened again, and is never saved. With the stand-in cloud, edits are kept in
memory for the run.

## Notes to check

A note or chord name Amphion isn't sure about (below the thresholds in `LowConfidence`, `Models/NoteEdits.swift`, and
not edited or confirmed) gets a dotted outline and a "?" badge on the tab (P6-02, US-10), so the marker never relies on
color alone (RC-12); VoiceOver adds "not sure" to it. The first time a song has one, an explainer above the tab says what
"?" means (`Features/Song/UnsureExplainer.swift`); closing it hides it for good on this phone. The Library card shows
the song's `flaggedCount` as "N notes to check" (a flagged chord name counts as one: the record doesn't count them apart). Every edit
or undo saves the new count with the edited chunks, so the card matches the Song screen. With the stand-in cloud,
`-uitest-unsure-chord` adds an unsure chord to the sample song (which has three unsure notes), `-uitest-no-flags` gives
it none, and `-uitest-reset-explainer` shows the explainer again.


## Accessibility

P8-01 (RC-12). What VoiceOver reads, how the checks run, and what is still checked by hand.

- **Every control has a VoiceOver label**, and every text uses the type tokens (`DesignSystem/TypeToken.swift`), whose
  fonts are made relative to a text style, so they follow Dynamic Type. At the accessibility text sizes some layouts
  change: the Library card and the Song screen header put the artwork above the text, the practice bar takes two
  lines (the no-audio message moves above the tab), button pairs stack, the chord picker shows three chords a row, and
  sheets open full height.
- **The tab reads bar by bar.** Each bar is one VoiceOver element, in reading order, for example "Bar 3. Chord C. Beat 1:
  A string, fret 3. Beat 1 and: D string, fret 2." (`TabLayout.spokenText`). A note or chord with a "?" adds "not sure".
  Double-tap plays from the bar. What a press and hold does on the drawn tab is in the bar's actions (swipe up or down):
  Show chord and Change chord for each chord, Edit note for each note ("Edit note: Beat 2: G string, open"), and Add a
  note on each string that is free at the start of the bar.
- **Nothing relies on color alone.** A "?" note or chord has a dotted outline and a "?" badge; the notes playing now are
  white numbers in filled circles. Chord diagrams have a text alternative ("G major, open position"), and a guitar shape
  is also written out under the diagram, a string at a time ("A string: fret 2").
- **Readable colors.** Text and fills behind white text use `ReadableColor` (`DesignSystem/ColorToken.swift`): darker
  shades of the demo's orange and status colors that reach 4.5:1 in both looks (`DesignSystemTests` checks each pair).
  Lines, tints and large shapes keep the demo's colors.

`AmphionUITests/AccessibilityAuditUITests.swift` runs Xcode's accessibility audit (`performAccessibilityAudit`, the
Accessibility Inspector's checks) on every screen the stand-in account reaches: the Library (with songs, empty, a
folder, search and filter), Add Song, Record and Review, Settings, Account, the Terms and Privacy pages, sign-in (by
signing the stand-in out), and the Song screen with its note editor, chord picker, chord diagram and Change Photo. It
runs once in Light at the default text size and once more (`AccessibilityAuditLargestTextUITests`) in Dark at the
largest text size (`-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL`), so the contrast of
both looks is checked. The Dynamic Type and clipped-text checks run at the largest size, where the text really is that
big. `isAccepted` lists the findings that are not real problems, each with its reason: system bar titles and glass
buttons, controls that are off, text scrolled under a bar, one-line text fields, and a short list of texts the
clipped-text check flags although the largest-text screenshots show them whole (`wrapsWhole`). `TabReadingUITests` reads the sample song's nine
bars and checks every label. With `TEST_RUNNER_SCREENSHOT_DIR` set, each audited screen is saved as
`audit-<screen>[-largest-text].png`.

The two audit classes take about half an hour together, which would push the CI job past its 60-minute limit, so they
skip unless `TEST_RUNNER_AMPHION_ACCESSIBILITY_AUDIT=1` is set. Run them before a change to any screen's layout, colors
or text. `TabReadingUITests` always runs, also on CI.

```sh
TEST_RUNNER_AMPHION_ACCESSIBILITY_AUDIT=1 xcodebuild -scheme Amphion -destination 'platform=iOS Simulator,name=iPhone 17' test \
  -only-testing:AmphionUITests/AccessibilityAuditUITests \
  -only-testing:AmphionUITests/AccessibilityAuditLargestTextUITests -only-testing:AmphionUITests/TabReadingUITests
```

Still to check by hand on an iPhone with VoiceOver on: swiping through a whole song (the tab loads rows as it
scrolls, so VoiceOver should move on to the next row by itself), the bar actions (Edit note, Add a note, Show and
Change chord), playing from a bar while VoiceOver is speaking, the note editor and chord sheets, recording (the timer
and the Stop button), and the largest text size with real songs longer than the sample.

## User-facing text and the String Catalog

Every string the app shows or VoiceOver reads is in the String Catalog `App/Localizable.xcstrings` (P8-02), so the
wording can be read in one place. It is English only for now. POLICY.md, User-facing language, sets the rules:
plain musical words, tab, BPM and tuning explained where they appear, and no internal words such as model, stem or
pipeline (`AmphionTests/LocalizableCatalogTests` checks the catalog for those).

- SwiftUI text literals (`Text("…")`, `Button("…")`, `.accessibilityLabel("…")`) are added to the catalog as they are.
- Text built as a `String` in a model, service or helper must use `String(localized: "…")`, or the catalog never sees
  it. Interpolations become format keys, such as `%lld cents flat`. Identifiers, storage keys, Firestore fields, log text
  and the Debug stand-in data stay plain strings.
- The app target builds with `SWIFT_EMIT_LOC_STRINGS = YES`, so Xcode adds new strings to the catalog when it builds.
  `xcodebuild` does not, so after changing text, re-sync from the command line:

```sh
tools/sync-strings.sh            # builds into /tmp/amphion-strings, then syncs the catalog
```

That runs the same two steps you can run by hand from `ios/` (zsh):

```sh
xcodebuild -scheme Amphion -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/amphion-strings \
  SWIFT_EMIT_LOC_STRINGS=YES build
args=(); for f in $(find /tmp/amphion-strings/Build/Intermediates.noindex/Amphion.build/Debug-iphonesimulator/Amphion.build \
  -name '*.stringsdata'); do args+=(--stringsdata "$f"); done
xcrun xcstringstool sync App/Localizable.xcstrings "${args[@]}"
```

A string that is no longer in the code stays in the catalog marked stale; delete it there (or start from
`{"sourceLanguage":"en","strings":{},"version":"1.0"}` and sync again). After deleting a Swift file, use a fresh
derived data folder so its old `.stringsdata` isn't read. Commit the catalog with the change.
