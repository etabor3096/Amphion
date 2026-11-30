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

- The folders are synced with the project: a file added to `App/`, `Features/`, `Services/`, `Models/`, `DesignSystem/`
  or `AmphionTests/` is part of its target without editing the project file. Xcode copies other file types, hidden ones
  too, into the app as resources, so don't add `.gitkeep` files.
- Dependencies come through Swift Package Manager. There are none yet; the Firebase SDK is added in P2.
- iPhone only, iOS 17.0 or later (RC-14), portrait only (Elijah, 2026-11-29). `AmphionTests` checks these on the built
  app.
- The bundle ID is `com.etabor3096.amphion`. P0-03 registers it with Firebase.
