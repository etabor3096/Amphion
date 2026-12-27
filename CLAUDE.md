# Amphion: operating guide for Claude

Amphion turns a song (recorded or uploaded) into synced guitar and bass tabs: a SwiftUI iPhone app (`ios/`), a Python
pipeline on Cloud Run (`pipeline/`), Firebase (`firebase/`) and an accuracy benchmark (`benchmark/`). `demo/` is a finished
React demo, kept as the UI reference: read it, and change it only when Elijah asks.

## How to work: autonomously

Elijah is busy. Carry work through without check-ins, then report once.

- Settle choices yourself: implementation inside the Issue's scope, the Issue's stated defaults, and the `ROADMAP.md` default for
  an open decision. Record the choice in the PR.
- When one item needs Elijah, **park** it: post the question as an Issue comment with your recommendation, then move to other
  work that qualifies. Stop only when everything left is parked or done.
- Finish with one report: what merged, what was not verified, and a single numbered list of what needs Elijah.

**Park and ask Elijah before** anything that affects:

- architecture, a rule A1 to A10, or a data schema (A8)
- security, privacy, policy or legal text
- scope beyond the Issue, or an open decision with no default
- UX or user-facing wording that neither the SDD nor `POLICY.md` settles
- production data, cloud resources or deploys, or anything destructive
- a conflict between an Issue, the docs and the SDD

An approval he already gave (in chat, an Issue comment or `docs/decisions/`) covers that case; don't ask for it twice.

## The loop

1. **Pick up.** See Taking work. Run the `issue-gate` agent; continue on GO.
2. **Branch** from fresh `origin/dev`. One Issue, one branch, one PR. Set Status to In Progress.
3. **Implement**, and run the checks for each folder you touched. Implementation stays with the lead agent.
4. **Finish** with the `/finish-issue <n>` skill: reviewer, PR, CI, merge into `dev`, Issue closed, board updated.
5. **Next Issue**, when Elijah asked for more than one.

Done means every acceptance criterion has concrete evidence and the PR is merged, or is open and waiting on Elijah's review.

### Who merges

- **Small** (a fix, chore, docs, config, tooling, tests, or a contained change to one behavior): open the PR and merge it into `dev`
  yourself once CI is green.
- **Large** (a new feature or screen, a swapped model or library, a change across several components, or a change to what the
  pipeline outputs): open the PR, ask Elijah in chat to review it, and leave it open. Keep working on something that doesn't depend on it.
- **Loosening a guardrail** (hooks, CI checks, the limits in this file) is large, unless Elijah asked for that change in chat.
- Unsure which: treat it as large.

### What a PR says

- The PR describes the change: what was done and why, before and after numbers, checks, and what was not verified.
- Never address Elijah in a PR title, body or comment: no "Elijah: this is waiting for your review" and no list of what he needs to do.
  Review requests, questions and status go in chat. A question that blocks an Issue goes on the Issue (see park, above).
- When Elijah approves a PR in chat, make any edits he asked for, then merge it.

## Taking work

Work starts when Elijah points you at it: a named Issue, a group of them, or "keep going". Either way, an Issue
qualifies only if it has no `human-task` or `blocked` label and every "Blocked by #N" Issue is closed.

- **Named by Elijah:** that is the go-ahead, whatever its Status.
- **"Keep going":** take the lowest Sequence whose Status is Ready. Only Elijah sets Ready. Human Review does not gate pickup.

Docs, config and tooling chores he asks for in chat need no Issue. Product changes do: draft one if it is missing.

## Where to look

| Read | When |
| --- | --- |
| The Issue and the [Project board](https://github.com/users/etabor3096/projects/1) | Before starting: scope, acceptance criteria, blockers |
| `ARCHITECTURE.md` (rules A1 to A10) | Before touching structure, data, the clock, the pipeline or dependencies |
| `POLICY.md` | Before writing user-facing text or touching accounts, user data or audio |
| `ROADMAP.md` | For the default on an open decision (OD, OQ), or to place an Issue |
| `docs/SDD.txt` (text of `docs/SDD.pdf`) | When behavior is unclear, by requirement ID (US, RC, DD) |
| `docs/decisions/` | Before changing accuracy bars, thresholds, limits or processing size |
| The `README.md` in the folder you are changing (`AGENTS.md` for `demo/`) | Before the first edit there: setup, layout, gotchas |

## Checks

Run the row for each folder you changed. CI repeats them on PRs into `dev`, except
the `.claude/hooks/` and function emulator tests: those run only when you run them.

| Folder | From | Command |
| --- | --- | --- |
| `ios/` | `ios/` | `xcodebuild -scheme Amphion -destination 'platform=iOS Simulator,name=iPhone 17' build test` |
| `pipeline/` | `pipeline/`, Python 3.10 venv active | `python -m pytest`, plus the benchmark for any pipeline change (A9) |
| `pipeline/function/` | `pipeline/function/` | `PYTHON=<venv python> ./run_emulator_tests.sh` (Node 22, Java 21+), plus the pipeline row |
| `benchmark/` | repo root, same venv | `python -m pytest benchmark/` and `python benchmark/check_references.py --min-songs 3` |
| `firebase/` | `firebase/` (Node 22, Java 21+) | `npm ci`, then `npm run test:emulators` |
| `demo/` | `demo/` | `npm run typecheck`, `npm run test`, `npm run build` |
| `.claude/hooks/` | repo root | `python3 -I -m unittest discover -s .claude/hooks` |
| `scripts/ci/` | repo root | `python3 -I -m unittest discover -s scripts/ci` |

Score a pipeline run with `python benchmark/score.py --results-dir <dir>`; it writes `benchmark/reports/<date>.md`.
Full `ios-tests` CI takes about 45 minutes: run the affected tests locally first, and do other work while it runs.

## Benchmark before and after

Elijah wants to see each improvement as it happens. For every change that can affect speed or accuracy:

- Measure **before** the first edit and **after** the last, with the same inputs, machine, settings and command. Commit the
  baseline report first. Give each report its own name with `--out`: the default is one file per date, so a second run replaces it.
- Speed: time each stage as well as the total, at least 3 runs, and report the median and range. Say whether it is cold or warm.
- Accuracy: run the benchmark both times, even for a pure speed change, to show the output did not get worse.
- Put a before / after / change table in the PR and in the report to Elijah. Show results that got worse or didn't move too.

## Git and trust rules

- **GitHub is Elijah's own account, `etabor3096`**, already signed in to `gh` and git. The old dev account (`FruitFlyDev42`) is
  retired. His account can bypass the gates on `staging` and `main`, so the limits below rest on you.
- **Merge with `gh pr merge <number> --repo etabor3096/Amphion --merge`.** The guard hook checks its base, and blocks Parallax's
  `merge_when_ready` because it can't.
- **Commit before ending a turn**, with a real message. The harness commits leftovers as `parallax: ...`, which the
  `commit-authors` check rejects.
- **`dev` is your ceiling.** Branch from it, open PRs into it, and merge there as Who merges allows, once the PR meets the Definition of Done.
  `staging`, `main`, and the board's Ready, Staging Candidate, Released and Human Review are Elijah's.
- Rulesets, required checks, repo settings, IAM, billing, and new cloud projects or accounts are Elijah's too.
- Shared branches keep their history: no force-pushes, rewrites or branch deletes.
- Secrets and benchmark audio stay out of git.
- Label AI-drafted Issues and PRs `ai-generated`.

Hooks in `.claude/hooks/` enforce most of this. If one blocks you, tell Elijah instead of working around it.

## Definition of Done

- Each acceptance criterion is checked, with evidence (test output, command result, screenshot).
- The checks for every folder touched pass locally, and CI is green.
- The `reviewer` agent returned READY FOR PR on the final commit, and the PR body names it. Docs-only PRs are exempt.
- Speed or accuracy changes include before and after numbers.
- UI changes include screenshots or GIFs, committed and shown in the PR.
- Docs match any changed behavior, structure or command.
- The PR links its Issue and says what was and was not verified.

## Screenshots and GIFs of changes

For any change to how the app looks or how a screen behaves:

- Capture the running iPhone app in the Simulator (`ios/README.md` has the command), or the running demo for `demo/` changes.
- Save to `docs/screenshots/<view>/<change>-before.png` and `<change>-after.png`, in kebab-case. Reuse the view's folder; a new
  screen, sheet, dialog or popover gets its own folder and needs no `before`.
- Use a GIF (`<change>-before.gif`, `<change>-after.gif`) when motion is the point: playback, scrolling, animation, a gesture or a
  multi-step flow. Use a PNG for a still screen. Keep GIFs short and under about 5 MB.
  Record with `xcrun simctl io booted recordVideo <file>.mp4`, then convert with `ffmpeg -i <file>.mp4 -vf fps=12,scale=390:-1 <file>.gif`.
- Commit them with the change. If there is no visible effect, or the app could not run, say so in the PR.
- `docs/design/screens/` is the original design reference and stays as it is.
