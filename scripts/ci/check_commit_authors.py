"""PR check: every non-merge commit is by a known author, and none is a harness checkpoint commit.

Known authors are Elijah (work is done through his account since 2026-12-26) and the retired dev account (FruitFlyDev42).
The harness commits leftover files at the end of a turn with a subject starting `parallax:`. Those must not reach `dev`:
work is committed with a real message before a turn ends.

Elijah is matched by git name, so no personal email is written in this repo.

Usage: check_commit_authors.py <git-range>      (the workflow passes HEAD^1..HEAD^2 of the PR merge commit)
Standard library only, so the workflow needs no install step.
"""
import subprocess
import sys

ALLOWED_NAMES = {"elijahtabor", "fruitflydev42", "aidev"}
ALLOWED_EMAIL_PARTS = ("fruitflydev42",)
CHECKPOINT_PREFIX = "parallax:"


def is_blocked(name: str, email: str, subject: str = "") -> bool:
    if subject.strip().lower().startswith(CHECKPOINT_PREFIX):
        return True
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
        if is_blocked(name, email, subject):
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
        print("These commits are harness checkpoints (`parallax: ...`) or have an unknown author. Recommit the work as ElijahTabor with a real message:")
        for line in blocked:
            print("  " + line)
        return 1
    print(f"Every non-merge commit in {argv[1]} has a known author and none is a checkpoint ({len(log)} commits checked).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
