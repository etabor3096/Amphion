"""Tests for commit-before-stop.py. Run: python3 -I -m unittest discover -s .claude/hooks -p 'test_commit_before_stop.py'"""
import importlib.util
import json
import pathlib
import subprocess
import tempfile
import unittest

HERE = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("commit_before_stop", HERE / "commit-before-stop.py")
hook = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hook)


def git(cwd, *args):
    subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True)


class CommitBeforeStopTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.repo = self._tmp.name
        git(self.repo, "init", "-q")
        git(self.repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init")

    def tearDown(self):
        self._tmp.cleanup()

    def test_clean_tree_allows_the_stop(self):
        self.assertIsNone(hook.decide({}, self.repo))

    def test_modified_or_untracked_file_blocks(self):
        (pathlib.Path(self.repo) / "new.txt").write_text("x")
        response = hook.decide({}, self.repo)
        self.assertEqual(response["decision"], "block")
        self.assertIn("new.txt", response["reason"])

    def test_second_stop_in_the_same_turn_is_allowed(self):
        (pathlib.Path(self.repo) / "new.txt").write_text("x")
        self.assertIsNone(hook.decide({"stop_hook_active": True}, self.repo))

    def test_a_git_failure_blocks_instead_of_passing(self):
        with tempfile.TemporaryDirectory() as not_a_repo:
            response = hook.decide({}, not_a_repo)
        self.assertEqual(response["decision"], "block")
        self.assertIn("could not read git status", response["reason"])

    def test_main_survives_a_payload_that_is_not_an_object(self):
        import io, sys
        old = sys.stdin
        sys.stdin = io.StringIO("[]")
        try:
            self.assertEqual(hook.main(), 0)
        finally:
            sys.stdin = old

    def test_the_response_is_json(self):
        (pathlib.Path(self.repo) / "a").write_text("x")
        json.dumps(hook.decide({}, self.repo))


if __name__ == "__main__":
    unittest.main()
