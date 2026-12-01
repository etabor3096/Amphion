"""PR check: no commit in the pull request is authored under Elijah's identity, except merge commits.

The harness checkpoint-commits uncommitted files under the repo's git user at the end of a turn. Those commits must not
reach `dev`: work is committed as the dev account (FruitFlyDev42) before a turn ends. Merge commits are allowed, because
merging through Parallax is recorded under Elijah.

The check is an allowlist (the dev account's names), not a list of Elijah's spellings and emails, so a changed display
name or another email cannot get past it, and no personal email is written in this repo.

Usage: check_commit_authors.py <git-range>      (the workflow passes HEAD^1..HEAD^2 of the PR merge commit)
Standard library only, so the workflow needs no install step.
"""
import subprocess
import sys

ALLOWED_NAMES = {"fruitflydev42", "aidev"}
ALLOWED_EMAIL_PARTS = ("fruitflydev42",)


def is_blocked(name: str, email: str) -> bool:
    allowed = name.strip().lower() in ALLOWED_NAMES or any(p in email.lower() for p in ALLOWED_EMAIL_PARTS)
    return not allowed


def find_blocked(log_lines: list[str]) -> list[str]:
    """Each line is `<sha>\\t<author name>\\t<author email>\\t<subject>`, from `git log --no-merges`."""
    blocked = []
    for line in log_lines:
        parts = line.split("\t")
        if len(parts) < 4:
            continue
        sha, name, email, subject = parts[0], parts[1], parts[2], "\t".join(parts[3:])
        if is_blocked(name, email):
            blocked.append(f"{sha[:7]} {name}: {subject}")
    return blocked


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__)
        return 2
    log = subprocess.run(
        ["git", "log", "--no-merges", "--format=%H%x09%an%x09%ae%x09%s", argv[1]],
        capture_output=True, text=True, check=True,
    ).stdout.splitlines()
    blocked = find_blocked(log)
    if blocked:
        print("These commits are not authored by the dev account (FruitFlyDev42), for example harness checkpoint commits under Elijah's name. Recommit the work as the dev account:")
        for line in blocked:
            print("  " + line)
        return 1
    print(f"No non-merge commit in {argv[1]} is authored by anyone but the dev account ({len(log)} commits checked).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
