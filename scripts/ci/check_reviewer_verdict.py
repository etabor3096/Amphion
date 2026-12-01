"""PR check: a pull request that changes code must name a reviewer verdict on its final commit.

The PR body needs a line like

    Reviewer verdict: READY FOR PR at 1a2b3c4

where the hash is the start of the PR's head commit. Pushing another commit changes the head, so the old line stops
matching and the reviewer has to run again. Pull requests that only change docs (under docs/ or any .md file outside .claude/) are exempt. Markdown under .claude/
(agents, skills) changes how the agent behaves, so it counts as code.

This proves the verdict is named for the right commit. It cannot prove the reviewer ran; the PR body is the author's claim.

Usage: check_reviewer_verdict.py <pr-body-file> <head-sha> <changed-files-file>
Standard library only, so the workflow needs no install step.
"""
import re
import sys

VERDICT_LINE = re.compile(
    r"^\s*Reviewer verdict:\s*(READY FOR PR|FIX FIRST|ESCALATE)\s+at\s+([0-9a-fA-F]{7,40})\b",
    re.MULTILINE,
)


def is_code_file(path: str) -> bool:
    if path.startswith(".claude/"):
        return True
    return not (path.startswith("docs/") or path.lower().endswith(".md"))


def check(body: str, head_sha: str, changed_files: list[str]) -> tuple[bool, str]:
    code_files = [f for f in changed_files if is_code_file(f)]
    if not code_files:
        return True, "Docs-only change: no reviewer verdict needed."
    found = VERDICT_LINE.findall(body)
    if not found:
        return False, (
            "This PR changes code (" + ", ".join(code_files[:3]) + (", ..." if len(code_files) > 3 else "") + ") but its body has no\n"
            "line like: Reviewer verdict: READY FOR PR at <first 7+ characters of the head commit>\n"
            f"The head commit is {head_sha}. Run the reviewer on it, then add the line to the PR body."
        )
    verdict, sha = found[-1]
    if not head_sha.lower().startswith(sha.lower()):
        return False, (
            f"The reviewer verdict names commit {sha}, but the PR's head commit is {head_sha}.\n"
            "A later commit was pushed after the review. Run the reviewer again on the head commit and update the line."
        )
    if verdict != "READY FOR PR":
        return False, f"The reviewer verdict on the head commit is {verdict}, not READY FOR PR."
    return True, f"Reviewer verdict READY FOR PR is named on the head commit {sha}."


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(__doc__)
        return 2
    body = open(argv[1], encoding="utf-8").read()
    head_sha = argv[2].strip()
    changed = [line.strip() for line in open(argv[3], encoding="utf-8").read().splitlines() if line.strip()]
    ok, message = check(body, head_sha, changed)
    print(message)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
