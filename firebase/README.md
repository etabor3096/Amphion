# firebase/

Firebase configuration that is code: `firebase.json`, the Firestore and Storage security rules, the rules tests, and
`SCHEMA.md` for the stored format (SDD 5.1, RC-01, RC-02, RC-20).

Belongs here: anything deployed to or tested against Firebase. Rules start from deny-all and allow only the owner
(ARCHITECTURE.md rule A6).

Does not belong here: service-account keys, `GoogleService-Info.plist`, `.env` files or emulator data (RC-06, rule A7).
These are ignored by `.gitignore`.

## Run the rules tests (P0-04)

From `firebase/` (Node 22 and Java 21 or later; the emulators are Java programs):

```sh
npm ci
npm run test:emulators
```

That starts the Firestore and Storage emulators with the offline project ID `demo-amphion` (the `demo-` prefix keeps it
off any real Firebase project), runs `vitest` against them and shuts them down. No account, login or key is needed.
`npm test` alone runs the same tests but needs emulators already running on the ports in `firebase.json`.

- `firestore.rules` and `storage.rules` deny every read and write. P2-04 adds the owner-only rules and their tests.
- `test/rules.test.js` checks that an unauthenticated user and a signed-in user are both denied, for reads and writes.
  Change a rule to `if true` and all of them fail.
- The Auth and Functions emulators have ports in `firebase.json`; no test uses them yet, and there is no Functions source.
- Nothing here deploys. CI runs this as job `firebase-tests` (`.github/workflows/firebase-tests.yml`) on PRs into `dev`.
