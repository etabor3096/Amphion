"""Tests for the two PR checks. Run from the repo root: python -m unittest discover -s scripts/ci"""
import unittest

import check_commit_authors as authors
import check_reviewer_verdict as verdict

HEAD = "ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12"


class ReviewerVerdictTests(unittest.TestCase):
    def test_docs_only_needs_no_verdict(self):
        ok, _ = verdict.check("", HEAD, ["docs/SDD.txt", "README.md", "CLAUDE.md"])
        self.assertTrue(ok)

    def test_code_without_verdict_fails(self):
        ok, msg = verdict.check("Closes #1", HEAD, ["ios/App/A.swift"])
        self.assertFalse(ok)
        self.assertIn("no\nline like", msg)

    def test_verdict_on_head_passes(self):
        ok, _ = verdict.check("x\nReviewer verdict: READY FOR PR at ab12cd3\n", HEAD, ["ios/App/A.swift"])
        self.assertTrue(ok)

    def test_verdict_on_an_older_commit_fails(self):
        ok, msg = verdict.check("Reviewer verdict: READY FOR PR at 1111111", HEAD, ["pipeline/a.py"])
        self.assertFalse(ok)
        self.assertIn("later commit", msg)

    def test_fix_first_fails(self):
        ok, _ = verdict.check("Reviewer verdict: FIX FIRST at ab12cd3", HEAD, ["pipeline/a.py"])
        self.assertFalse(ok)

    def test_escalate_fails(self):
        ok, _ = verdict.check("Reviewer verdict: ESCALATE at ab12cd3", HEAD, [".github/workflows/x.yml"])
        self.assertFalse(ok)

    def test_the_last_verdict_line_counts(self):
        body = "Reviewer verdict: READY FOR PR at 1111111\nReviewer verdict: FIX FIRST at ab12cd3"
        ok, _ = verdict.check(body, HEAD, ["pipeline/a.py"])
        self.assertFalse(ok)

    def test_a_short_hash_that_only_looks_similar_fails(self):
        ok, _ = verdict.check("Reviewer verdict: READY FOR PR at ab12cd4", HEAD, ["pipeline/a.py"])
        self.assertFalse(ok)

    def test_agent_and_skill_markdown_counts_as_code(self):
        ok, _ = verdict.check("", HEAD, [".claude/agents/reviewer.md"])
        self.assertFalse(ok)

    def test_one_code_file_among_docs_needs_a_verdict(self):
        ok, _ = verdict.check("", HEAD, ["docs/a.md", "benchmark/score.py"])
        self.assertFalse(ok)


class CommitAuthorTests(unittest.TestCase):
    def test_dev_account_commits_pass(self):
        lines = ["aaaaaaa1\tFruitFlyDev42\t335737191+FruitFlyDev42@users.noreply.github.com\tci: add a check"]
        self.assertEqual(authors.find_blocked(lines), [])

    def test_the_older_aidev_name_with_the_dev_email_passes(self):
        lines = ["aaaaaaa1\tAiDev\t335737191+FruitFlyDev42@users.noreply.github.com\tdocs: x"]
        self.assertEqual(authors.find_blocked(lines), [])

    def test_elijahs_commits_pass(self):
        self.assertEqual(authors.find_blocked(["aaaaaaa1\tElijahTabor\tsomeone@example.com\tdocs: x"]), [])

    def test_a_checkpoint_commit_is_blocked_for_every_author(self):
        for name in ("ElijahTabor", "FruitFlyDev42"):
            lines = [f"bbbbbbb2\t{name}\tsomeone@example.com\tparallax: checkpoint"]
            self.assertEqual(authors.find_blocked(lines), [f"bbbbbbb {name}: parallax: checkpoint"])

    def test_an_unknown_author_is_blocked(self):
        for name, email in [("Someone", "a@b.c"), ("", "")]:
            self.assertTrue(authors.is_blocked(name, email), (name, email))

    def test_name_match_ignores_case(self):
        self.assertFalse(authors.is_blocked("fruitflydev42", "x@y.z"))

    def test_blank_and_short_lines_are_skipped(self):
        self.assertEqual(authors.find_blocked(["", "abc\tonly two"]), [])


if __name__ == "__main__":
    unittest.main()
