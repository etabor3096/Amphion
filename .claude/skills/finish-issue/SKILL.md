---
name: finish-issue
description: Close out an implemented GitHub Issue. Runs the reviewer, opens the PR into dev, waits for CI, merges, closes the Issue and updates the board. Use when the code for an Issue is done and committed on its branch.
---

# Finish an Issue

For Issue `$ARGUMENTS`, implemented and committed on its own branch from `dev`. Follow the steps in order. The rules are in
`CLAUDE.md`; this is the procedure.

1. **Check.** Run the `CLAUDE.md` checks for each folder touched, and commit any screenshots. Done when all pass on a clean tree.
2. **Review.** Give the `reviewer` agent the Issue number, the branch and your test output. Fix every FAIL, commit, and run it
   again. Done on READY FOR PR for the current head commit. On ESCALATE, park the Issue and ask Elijah.
3. **Open the PR.** `git push -u origin <branch>`, then
   `gh pr create --base dev --label ai-generated --title "<type>: <summary> (#<n>)" --body-file <file>`, with this body:
   - `Reviewer verdict: READY FOR PR at <first 7 characters of the head commit>` (not needed for a docs-only PR)
   - `Closes #<n>` and the Issue's plan key
   - **Acceptance criteria**: each one PASS or UNVERIFIED, with its evidence
   - **Checks run**: commands and results, and what was not run
   - **Decisions**: choices you made, and any rule A1 to A10 or `POLICY.md` concern
   - **Not verified**: what is left to check, stated as fact. Nothing addressed to Elijah (`CLAUDE.md`, "What a PR says")
   - **Before / after**: the benchmark table, for a change that can affect speed or accuracy
   - Screenshots or GIFs, for a UI change

   Then set Status to Agent Review.
4. **Wait for CI.** Call `watch_pull_request`, and do other work or end the turn. After any new commit, repeat step 2 and update
   the verdict line. Done when every check is green.
5. **Merge** with `gh pr merge <number> --repo etabor3096/Amphion --merge`, if the change is small (`CLAUDE.md`, "Who merges") and
   nothing that needs Elijah blocks it. For a large change, ask Elijah in chat to review it, leave it open and go to step 7. An item
   blocks when it is on the "Park and ask" list in `CLAUDE.md`. A check only he can do later (a real iPhone, listening by ear) does
   not block: merge, and list it in the report.
6. **Close out.** If every criterion passes, close the Issue with `gh issue close <n>`: PRs into `dev` don't close it. Closing
   makes the board set Released by itself, so wait about 20 seconds, then set Done in Dev. If a criterion is still
   unverified, leave the Issue open, set Done in Dev, and comment with what is left.
7. **Report** in chat: PR link, verdict, what was not verified, what needs Elijah, and the Status you read back.

## Setting Status

Get the item ID, set the value, then read it back:

```sh
gh project item-list 1 --owner etabor3096 --limit 400 --format json --jq '.items[]|select(.content.number==<n>)|{id,status}'
gh project item-edit --project-id PVT_kwHOCrib984Bl-YB --id <item id> \
  --field-id PVTSSF_lAHOCrib984Bl-YBzhkpI84 --single-select-option-id <option>
```

Options: Agent Review `244683b4`, Done in Dev `d635d035`. For another Status, use `gh project field-list 1 --owner etabor3096 --format json`. If the read-back shows
the old value, report the exact error to Elijah in chat instead of saying it moved.

## When something fails

- **`reviewer-verdict` or `commit-authors` shows cancelled** after a body edit: `gh run rerun <id>` on that run.
- **`reviewer-verdict` failed on an old commit:** a rerun reuses the old body. Rerun the newer run, from the body edit.
- **A macOS job is cancelled with no log:** no runner was free. Rerun it.
