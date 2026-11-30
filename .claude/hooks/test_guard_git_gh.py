"""Tests for guard-git-gh.py. Run from the repo root: `python3 -m unittest discover -s .claude/hooks`.

The hook only ever receives these commands as text. A fake `gh` on PATH stands in for GitHub and, like
Parallax's `gh`, refuses `gh pr view`. Nothing here pushes, merges or reaches the network.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOKS = Path(__file__).resolve().parent
HOOK = HOOKS / "guard-git-gh.py"
SETTINGS = HOOKS.parent / "settings.json"

# PR 5 targets dev, PR 6 targets main, anything else cannot be read.
FAKE_GH = """#!/bin/sh
echo "$@" >> "$FAKE_GH_LOG"
if [ "$1" = "pr" ]; then echo "agents don't run gh pr view in Parallax" >&2; exit 2; fi
case "$2" in
  repos/o/r/pulls/5) echo dev ;;
  repos/o/r/pulls/6) echo main ;;
  *) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
esac
"""

REPO = "--repo o/r"
FORCE = "git push --force origin main"


class HookCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()  # not a git checkout, so the current branch never matters
        self.addCleanup(self.tmp.cleanup)
        gh = Path(self.tmp.name, "gh")
        gh.write_text(FAKE_GH)
        gh.chmod(0o755)
        self.log = Path(self.tmp.name, "gh.log")
        self.env = dict(os.environ, PATH=f"{self.tmp.name}{os.pathsep}{os.environ['PATH']}", FAKE_GH_LOG=str(self.log))

    def hook(self, payload):
        text = payload if isinstance(payload, str) else json.dumps(payload)
        return subprocess.run(
            [sys.executable, "-I", str(HOOK)], input=text, capture_output=True, text=True, cwd=self.tmp.name, env=self.env
        )

    def run_command(self, command):
        return self.hook({"tool_name": "Bash", "tool_input": {"command": command}})

    def assert_allowed(self, *commands):
        for command in commands:
            with self.subTest(command=command):
                r = self.run_command(command)
                self.assertEqual(r.returncode, 0, r.stderr)

    def assert_blocked(self, *commands, because=""):
        for command in commands:
            with self.subTest(command=command):
                r = self.run_command(command)
                self.assertEqual(r.returncode, 2, f"not blocked: {r.stderr}")
                self.assertIn(because, r.stderr)


class MergeTests(HookCase):
    def test_merge_into_dev_is_allowed(self):
        self.assert_allowed(
            f"gh pr merge 5 {REPO} --merge",
            "gh pr merge https://github.com/o/r/pull/5 --merge",
            f"gh pr merge {REPO} --match-head-commit abc123 5 --merge",
            "gh -R o/r pr merge 5 --squash --delete-branch",
            "gh pr -R o/r merge 5 -sd",
            "gh pr merge 5 --repo=o/r -t 'a title' --body='text' --auto",
            f"gh pr merge 5 {REPO} --merge 2>&1 | tail -3",
            f"cd /tmp && gh pr merge 5 {REPO} --merge && echo done",
            f"echo start\ngh pr merge 5 {REPO} \\\n  --merge\necho end",
            f"gh pr merge 5 {REPO} --merge --help",
            "gh pr merge 5 --repo o/r > merge.log",
        )

    def test_base_is_read_with_gh_api_not_pr_view(self):
        self.assert_allowed(f"gh pr merge 5 {REPO} --merge")
        self.assertEqual(self.log.read_text().splitlines(), ["api repos/o/r/pulls/5 --jq .base.ref"])

    def test_the_repo_named_in_the_command_is_the_one_checked(self):
        self.assert_blocked("gh pr merge 5 --repo other/repo", because="Not Found")
        self.assertIn("repos/other/repo/pulls/5", self.log.read_text())

    def test_base_other_than_dev_is_blocked(self):
        self.assert_blocked(
            f"gh pr merge 6 {REPO} --merge",
            "gh -R o/r pr merge 6",
            "gh --repo=o/r pr merge 6",
            "/opt/homebrew/bin/gh pr merge 6 -R o/r",
            f"GH_TOKEN=x env gh pr merge 6 {REPO}",
            f"gh pr merge 5 {REPO} && gh pr merge 6 {REPO}",
            f"gh pr merge 5 {REPO}\ngh pr merge 6 {REPO}",
            because="PR base is 'main'",
        )

    def test_merge_hidden_inside_another_command_is_checked(self):
        merge = f"gh pr merge 6 {REPO}"
        self.assert_blocked(
            f"bash -c '{merge}'",
            f"/bin/bash -lc '{merge}'",
            f"eval '{merge}'",
            f'echo "$({merge})"',
            f"x=`{merge}`",
            f"bash <<'EOF'\n{merge}\nEOF",
            f"cat <<'EOF' | sh\n{merge}\nEOF",
            f"cat <<EOF\nresult: $({merge})\nEOF",
            because="PR base is 'main'",
        )

    def test_unreadable_base_blocks_and_shows_why(self):
        self.assert_blocked(f"gh pr merge 7 {REPO}", because="gh said: gh: Not Found (HTTP 404)")

    def test_missing_gh_blocks(self):
        self.env["PATH"] = str(Path(self.tmp.name, "empty"))
        self.assert_blocked(f"gh pr merge 5 {REPO}", because="the hook itself failed")

    def test_merge_must_name_one_pr_and_its_repo(self):
        self.assert_blocked(
            "gh pr merge 5 --merge",
            "gh pr merge --merge",
            f"gh pr merge {REPO}",
            f"gh pr merge my-branch {REPO}",
            f"gh pr merge 5 6 {REPO}",
            f'gh pr merge "$PR" {REPO}',
            "gh pr merge https://github.com/o/r/pull/5 --repo other/repo",
            "gh pr merge 5 --repo ../..",
            "gh pr merge 5 --repo evil.example/o/r",
        )

    def test_admin_and_unknown_flags_are_blocked(self):
        self.assert_blocked(f"gh pr merge 5 {REPO} --admin", f"gh pr merge 5 {REPO} --admin=true", because="--admin")
        self.assert_blocked(f"gh pr merge 5 {REPO} --force-it", f"gh pr merge 5 {REPO} -x", because="unknown")


class ApiMergeTests(HookCase):
    def test_rest_merge_is_blocked(self):
        self.assert_blocked(
            "gh api -X PUT repos/o/r/pulls/5/merge",
            "gh api -XPUT repos/o/r/pulls/5/merge",
            "gh api --method=PUT /repos/o/r/pulls/5/merge",
            "gh api repos/o/r/pulls/$n/merge -f merge_method=merge",
            "gh api repos/o/r/pulls/5/merge --input body.json",
            "gh api repos/o/r/merges -f base=main -f head=dev",
            because="REST",
        )

    def test_graphql_merge_is_blocked(self):
        for mutation in ("mergePullRequest", "enablePullRequestAutoMerge", "enqueuePullRequest", "mergeBranch"):
            self.assert_blocked(
                f"gh api graphql -f query='mutation{{{mutation}(input:{{}}){{clientMutationId}}}}'", because="GraphQL"
            )

    def test_graphql_query_the_hook_cannot_read_is_blocked(self):
        self.assert_blocked(
            "gh api graphql -F query=@merge.graphql",
            'gh api graphql -f query="$QUERY"',
            'gh api graphql -f query="$(cat merge.graphql)"',
            "gh api graphql --field=query=@merge.graphql",
            "gh api graphql --input body.json",
            because="in the command itself",
        )

    def test_ordinary_api_calls_are_allowed(self):
        self.assert_allowed(
            "gh api user -q .login",
            "gh api repos/o/r/pulls/5/merge",
            "gh api repos/o/r/pulls/5 -q .base.ref",
            "gh api -X PATCH repos/o/r/pulls/5 --input body.json",
            "gh api repos/o/r/rules/branches/main",
            "gh api graphql -f query='query($id:ID!){node(id:$id){id}}' -F id=abc",
            "gh api graphql -f query='\nquery { viewer { login } }\n'",
        )

    def test_parallax_merge_tool_is_blocked(self):
        r = self.hook({"tool_name": "mcp__plxd__merge_when_ready", "tool_input": {"number": 5}})
        self.assertEqual(r.returncode, 2)
        self.assertIn("merges as Elijah", r.stderr)


class FailClosedTests(HookCase):
    def test_input_the_hook_cannot_read_blocks(self):
        for payload in ("not json", "[]", {"tool_input": "text"}, {"tool_input": {"command": 5}}):
            with self.subTest(payload=payload):
                r = self.hook(payload)
                self.assertEqual(r.returncode, 2, r.stderr)

    def test_text_cannot_hide_a_later_command(self):
        # Each of these made the old hook, or a naive reader, skip the force push.
        self.assert_blocked(
            f"echo 'about gh pr merge' && {FORCE}",
            f"# it's a comment\n{FORCE}",
            f"echo a#b && {FORCE}",
            f'echo "<<EOF"\n{FORCE}',
            f"cat <<EOF\ntext with no end line\n{FORCE}",
            f"cat <<'EOF' > notes.md\nit's text\nEOF\n{FORCE}",
            f"echo $((1<<2))\n{FORCE}",
            because="force-push",
        )

    def test_settings_block_when_the_hook_cannot_even_start(self):
        pre = json.loads(SETTINGS.read_text())["hooks"]["PreToolUse"][0]
        self.assertIn("merge_when_ready", pre["matcher"])
        project = Path(self.tmp.name, "project", ".claude", "hooks")
        project.mkdir(parents=True)
        (project / "guard-git-gh.py").write_text("def broken(:\n")
        r = subprocess.run(
            pre["hooks"][0]["command"], shell=True, input="{}", capture_output=True, text=True,
            env=dict(self.env, CLAUDE_PROJECT_DIR=str(project.parents[1])),
        )
        self.assertEqual(r.returncode, 2, r.stderr)


class TextIsNotACommandTests(HookCase):
    def test_mentions_in_quotes_comments_and_heredocs_are_allowed(self):
        self.assert_allowed(
            "echo 'how to gh pr merge'",
            'git commit -m "fix: gh pr merge 6 is checked"',
            "grep -rn 'gh pr merge' .",
            "ls # then gh pr merge 6",
            "cat > notes.md <<'EOF'\nDon't run gh pr merge 6 or `gh ruleset list` here\nEOF",
            "git commit -m \"$(cat <<'EOF'\nIt's about gh pr merge 6 (not run)\nEOF\n)\"",
            "gh issue comment 1 --body 'merge with `gh pr merge 6`'",
            "which gh && ls ~/tools/gh",
            "cat <<EOF\nrun `date` first, never gh pr merge 6, see `ls`\nEOF",
        )
        self.assertFalse(self.log.exists(), "no lookup should have run")


class HiddenCommandTests(HookCase):
    """Forms found in review that a first version of this parser let through."""

    def test_powershell_backticks(self):
        for command in (
            "git push `\n  --force origin main",
            "git push `\r\n  origin main",
            "git push origin feat/x `\n  --force",
            "gh api `\n  -X DELETE repos/o/r/rulesets/1",
            "gh project item-edit `\n  --field-id PVTSSF_lAHOCrib984Bl-YBzhoTMdY --text x",
        ):
            with self.subTest(command=command):
                r = self.hook({"tool_name": "PowerShell", "tool_input": {"command": command}})
                self.assertEqual(r.returncode, 2, r.stderr)
        r = self.hook({"tool_name": "PowerShell", "tool_input": {"command": "gh pr create `\n --base dev `\n -t x"}})
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_unusual_quoting(self):
        merge = f"gh pr merge 6 {REPO}"
        self.assert_blocked(f"echo $'it\\'s';{merge}", because="PR base is 'main'")
        self.assert_blocked(
            f"git commit -m $'don\\'t crash';git push origin main;echo ok",
            f"git commit -m $'don\\'t crash'\n{FORCE}\n# that's all",
            f"echo 'unbalanced ; {FORCE}",
        )
        self.assert_blocked(f"gh pr merge 5 {REPO} -t '>' --admin", because="--admin")
        self.assert_blocked("git push \\\r\n --force origin main", because="force-push")

    def test_heredoc_that_reaches_a_shell(self):
        body = f"<<'EOF'\n{FORCE}\nEOF"
        self.assert_blocked(
            f'bash -c "$(cat {body}\n)"',
            f"(cat {body}\n) | bash",
            f"{{\ncat {body}\n}} | bash",
            f"cat <<'EOF' |\n{FORCE}\nEOF\nbash",
            f"source /dev/stdin {body}",
            f"$SHELL {body}",
            f"ssh host {body}",
            f"cat > p.sh {body}\nbash p.sh",
            because="force-push",
        )

    def test_quoted_command_strings(self):
        for runner in ("bash <<< ", "ssh host ", "ksh -c ", "watch ", "bash -c -- ", "bash -c $"):
            self.assert_blocked(f"{runner}'gh ruleset delete 1'")
        self.assert_blocked(f"bash <<< 'gh pr merge 6 {REPO}'", because="PR base is 'main'")

    def test_comment_lookalikes(self):
        self.assert_blocked(
            f"x=`date # now`; {FORCE}",
            f"echo \\ #x; {FORCE}",
            f"[[ $t =~ (#[0-9]+) ]] && {FORCE}",
            because="force-push",
        )

    def test_combined_api_flags_and_retargeting(self):
        self.assert_blocked("gh api -iX PUT repos/o/r/pulls/5/merge", because="REST")
        self.assert_blocked(
            f"gh pr edit 5 --base main {REPO} && gh pr merge 5 {REPO}", "gh pr edit 5 -Bstaging", because="base away"
        )
        self.assert_allowed("gh pr edit 5 --base dev", "gh pr edit 5 --title t")

    def test_ordinary_text_stays_allowed(self):
        self.assert_allowed(
            "gh api repos/o/r/issues/1/comments -f body='do not call repos/o/r/pulls/5/merge'",
            "cat > n.md <<EOF\nUse \\`gh ruleset list\\` here\nEOF",
            "source ./env.sh && cat > n.md <<'EOF'\nnever gh pr merge 6\nEOF",
            "git commit -m 'run in sh now' -F - <<'EOF'\ngit push --force origin main is blocked\nEOF",
            "echo $'it\\'s fine'",
        )


class OtherRuleTests(HookCase):
    def test_pushes(self):
        self.assert_blocked(
            FORCE, "git push origin main", "git push origin HEAD:staging", "git push origin :old-branch",
            "git push --delete origin old-branch", "echo hi\ngit push origin main",
        )
        self.assert_allowed("git push", "git push -u origin feat/x", "git push -q 2>&1 | tail -3", "git push\necho main")

    def test_pr_create(self):
        self.assert_allowed("gh pr create --base dev --title t", "gh pr create -B dev", "gh pr create --base=dev")
        self.assert_blocked(
            "gh pr create --title t", "gh pr create --base main", "gh pr new -B main",
            "gh -R o/r pr create --base staging", because="--base dev",
        )

    def test_project_and_settings(self):
        self.assert_blocked(
            "gh project item-edit --field-id PVTSSF_lAHOCrib984Bl-YBzhoTMdY --text x",
            "gh project item-edit --single-select-option-id 98236657",
            "gh api graphql -f query='mutation{x(field:\"PVTSSF_lAHOCrib984Bl-YBzhoTMdY\")}'",
            "gh api -X DELETE repos/o/r/rulesets/1",
            "gh api repos/o/r/branches/dev/protection --field x=y",
            "gh ruleset list",
            "gh secret set NAME",
            "gh repo edit --visibility public",
            "eval 'gh ruleset view 1'",
        )
        self.assert_allowed("gh project item-edit --single-select-option-id 244683b4", "gh repo view", "gh secret list")


if __name__ == "__main__":
    if not shutil.which("sh"):
        sys.exit("these tests need a POSIX shell")
    unittest.main()
