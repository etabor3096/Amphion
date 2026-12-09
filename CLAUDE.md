# Amphion: operating guide for Claude

Amphion turns a song (recorded or uploaded) into synced guitar and bass tabs. This file is the always-on guide. It points to
the detail; it does not repeat it. Do not put secrets in this file or anywhere else in the repo.

## Sources of truth (read by path, do not copy)

| Source | Use it for | Consult |
| --- | --- | --- |
| GitHub Issues + the Amphion Project | The work to do: scope, acceptance criteria, blockers, status | Before starting any work. `ROADMAP.md` is direction, not a substitute for an Issue |
| `docs/SDD.pdf` (text copy: `docs/SDD.txt`) | Product behavior and requirement IDs (US, RC, DD) | When behavior is unclear |
| `ARCHITECTURE.md` | Components, data flow, allowed calls, rules A1 to A10 | Before any work that touches structure, data, the clock, the pipeline or the stack |
| `POLICY.md` | Scope, privacy, accounts, legal limits, user-facing wording, what agents may do | Before any user-facing text, account/data work, or when unsure of authority |
| `ROADMAP.md` | Phases P0 to P8, gate G1, open decisions (OD) and their defaults, the pickup rule | To place an Issue and to find the default for an open decision |

The three docs live at the repo root (not `docs/`): every Issue body says "Read `AGENTS.md`, `ARCHITECTURE.md` and
`POLICY.md` first". `AGENTS.md` is the file map and rules for the React demo in `demo/`; read it before touching `demo/`.

If an Issue, these docs and the SDD disagree, or the SDD does not settle something: stop and ask in an Issue comment.
Do not guess.

## Taking work

Work only an Issue that meets all four: Status is Ready; Human Review is Reviewed (only Elijah sets this); no `blocked`
or `human-task` label; every "Blocked by #N" Issue is closed. If either the label or the "Blocked by" text says blocked,
it is blocked. One Issue is one branch and one PR. Do not start work the user has not pointed you at.

## Git and trust rules

- **Use the dev GitHub account (`FruitFlyDev42`, the AiDev identity) for everything on this project, never Elijah's own
  `etabor3096` login.** That covers `gh`, `git push`, commits, PRs, merges, Issue comments and Project changes. Check
  `gh api user -q .login` says `FruitFlyDev42` before any GitHub write. If the dev account is not available, stop and ask
  Elijah for its token; do not fall back to his account. Two traps: Parallax's `merge_when_ready` merges as Elijah, so
  merge with `gh pr merge` instead; and uncommitted files get checkpoint-committed under Elijah's git identity at the end of
  a turn, so commit your own work first.
- Branch from `dev`; open the PR into `dev` only. Never push to, merge into, or open PRs targeting `staging` or `main`.
  Promotion from `dev` to `staging` to `main` is Elijah's alone (Lab 2 rulesets `dev-integration` and `promotion-gate`).
- You may merge your own PR into `dev` when the rulesets allow it and the Definition of Done is met.
- Never change rulesets, required checks, IAM roles, billing or repo settings. Never create cloud projects or accounts.
- No force-push, history rewrites, or branch deletes on shared branches.
- Label AI-drafted Issues and PRs `ai-generated`.
- Project Status: you may move your Issue Ready, In Progress, Agent Review, then Done in Dev (after the PR merges into
  `dev`). Staging Candidate and Released are Elijah's. Never set Human Review. After every Status change, read the
  item back; if it did not change, report that as a blocker for Elijah instead of saying it moved.

## Commands

- React demo, run from `demo/` (`cd demo` first): `npm install`, `npm run dev` (Vite, http://localhost:5173), `npm run typecheck`, `npm run test` (Vitest unit tests), `npm run build` (typecheck + build).
- Pipeline, run from `pipeline/` with its Python 3.10 virtualenv active (setup in `pipeline/README.md`): `python -m pytest` (about a minute); run it on a song with `python -m amphion_pipeline song.wav -o result.json`.
- Upload-triggered function (`pipeline/function/`): its unit tests run with the pipeline's `python -m pytest`; the emulator tests run with `PYTHON=<python> ./run_emulator_tests.sh` from that folder (Node 22, Java 21+). `deploy.sh` there is Elijah's to run (details in `pipeline/function/README.md`).
- Benchmark, run from the repo root with the pipeline virtualenv active: `python benchmark/check_references.py --min-songs 3` (schema check on the manifest and references; the full set needs 10 songs), `python benchmark/score.py --results-dir <dir>` (score pipeline results against the references, writes `benchmark/reports/<date>.md`; `--self-test` scores the references against themselves) and `python -m pytest benchmark/`.
- iPhone app, run from `ios/`: `xcodebuild -scheme Amphion -destination 'platform=iOS Simulator,name=iPhone 17' build test` (details in `ios/README.md`). The PR check `.github/workflows/ios-tests.yml` (job `ios-tests`, macOS runner) runs the same build and tests on PRs into `dev` when `ios/` or `demo/src/index.css` changed.
- Firebase rules, run from `firebase/` (Node 22, Java 21+): `npm ci`, then `npm run test:emulators` (details in `firebase/README.md`). The PR check `.github/workflows/firebase-tests.yml` (job `firebase-tests`) runs it on PRs into `dev` when `firebase/` changed.
- These cover the React demo, the pipeline, the benchmark, the iPhone app and the Firebase rules.

## Definition of Done

- Each acceptance criterion in the Issue is checked, with concrete evidence (test output, command result, screenshot).
- `npm run typecheck`, `npm run test` and `npm run build` pass (in `demo/`), and any other tests that exist pass. The PR build check
  (`.github/workflows/build.yml`, job `build`: `npm ci`, `npm test` and `npm run build` in `demo/` on PRs into `dev`) is green.
- UI changes include screenshots saved in `docs/screenshots/` (see Screenshots of changes) and shown in the PR. Non-UI changes do not need them.
- Docs are updated if behavior, structure or commands changed.
- The PR links the Issue, states what was and was not verified, and is labeled `ai-generated`.
- A PR that changes code names the reviewer's verdict on its final commit in the body: `Reviewer verdict: READY FOR PR at <first 7 characters of the head commit>`. Job `reviewer-verdict` (`.github/workflows/pr-rules.yml`, logic in `scripts/ci/`) fails without it, and when a later commit was pushed after the review. Docs-only PRs are exempt.
- No commit in the PR is authored under Elijah's name, except merges (job `commit-authors`). The Stop hook `.claude/hooks/commit-before-stop.py` blocks the end of a turn while files are uncommitted, so commit your own work first.

## Screenshots of changes

Any change that affects what the app looks like or how a screen behaves needs screenshots, so Elijah can see what changed.

- Save them in `docs/screenshots/`, in one subfolder per view, for example `docs/screenshots/library/`, `docs/screenshots/song-screen/`, `docs/screenshots/chord-view/`. Use a short kebab-case name for the view.
- Reuse the view's subfolder if it exists. When a change adds a new type of view (a new screen, sheet, dialog or popover), create a new subfolder for it. Never put screenshots loose in `docs/screenshots/`.
- Take them from the running app (`npm run dev` in `demo/`, then the `run` skill), not mockups. Capture the app at phone size, as the phone frame shows it.
- Capture the screen after the change. If the screen already existed, also capture it before, so the difference is visible.
- Name files `<change>-before.png` and `<change>-after.png`, for example `docs/screenshots/tab-view/playhead-before.png`. Use a short kebab-case change name.
- Commit the screenshots with the change they show.
- Skip screenshots for changes with no visible effect (docs, refactors, tests, config), and say so in the PR.
- If the app can't be run to capture them, say so in the PR instead of leaving them out silently.
- `docs/design/screens/` holds the original design reference. Don't add change screenshots there.

## Project agents, skills and hooks (`.claude/`)

- `issue-gate` agent: run before starting an Issue, or to ask "does anything qualify?". Read-only; returns GO, NO-GO or ESCALATE.
- `reviewer` agent: run after implementing and before the PR. Read-only; checks acceptance criteria, A1 to A10, `POLICY.md`, screenshots for UI changes, typecheck and build.
- `/finish-issue <n>` skill: reviewer, then PR into `dev` with the evidence body, then Project status to Agent Review.
- `hooks/commit-before-stop.py` (Stop hook): blocks ending a turn with uncommitted files, because the harness would checkpoint-commit them as Elijah. Tests: `python3 -I -m unittest discover -s .claude/hooks -p 'test_commit_before_stop.py'`. The CI scripts' tests: `python3 -I -m unittest discover -s scripts/ci`.
- `.claude/settings.json` + `hooks/guard-git-gh.py`: deterministic block on pushes to `staging`/`main`, force-pushes, PRs not based on `dev`,
  Staging Candidate/Released/Human Review changes, and ruleset or repo-settings changes. It also blocks merges through the REST or GraphQL API and Parallax's
  `merge_when_ready`. Merge with `gh pr merge <number> --repo etabor3096/Amphion --merge`; the hook needs the repo to check
  the PR's base. If the hook hits an error, it blocks. Test changes to it with `python3 -m unittest discover -s .claude/hooks`.
  These are enforced, not advisory: do not try to work around a block, tell Elijah.

Flow: `issue-gate` (GO), implement, `reviewer` (READY FOR PR), `/finish-issue`. Implementation stays in the lead agent.

## Proceed alone, or stop and ask

Proceed alone on implementation choices inside the Issue's scope and the chosen stack (A10), and on open decisions only
by using the default in `ROADMAP.md`.

Stop and ask Elijah (an Issue comment, or in chat) before anything that affects: architecture or a rule A1 to A10;
security or privacy; policy or legal text; scope beyond the Issue; UX or user-facing wording not settled by the SDD or
`POLICY.md`; a schema change (A8); an open decision with no default; destructive actions; production data or cloud
resources; or any higher-trust branch.
