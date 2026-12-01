#!/usr/bin/env python3
"""Stop hook: do not let a turn end with uncommitted files.

At the end of a turn the harness checkpoint-commits whatever is uncommitted under the repo's git user, which is
Elijah's identity, not the dev account's (CLAUDE.md, "Git and trust rules"). This hook blocks the stop once and tells the
agent to commit its own work first, as FruitFlyDev42. The `pr-rules` CI check (job `commit-authors`) is the backstop that
refuses such a commit on a PR into `dev`.

Stop-hook protocol: JSON on stdin, `{"decision": "block", "reason": ...}` on stdout to keep the agent working. When the
hook has already blocked once in this turn, `stop_hook_active` is true and the stop is allowed, so it cannot loop.
If git itself fails, the hook blocks too: an error must not read as "nothing to commit" (the lesson of the guard hook).
"""
from __future__ import annotations

import json
import os
import subprocess
import sys


def dirty_files(cwd: str) -> list[str]:
    """Return the `git status --porcelain` lines, or raise if git cannot answer."""
    out = subprocess.run(
        ["git", "status", "--porcelain", "--untracked-files=all"],
        cwd=cwd, capture_output=True, text=True, check=True,
    ).stdout
    return [line for line in out.splitlines() if line.strip()]


def decide(payload: dict, cwd: str) -> dict | None:
    """Return the block response, or None to allow the stop."""
    if payload.get("stop_hook_active"):
        return None
    try:
        files = dirty_files(cwd)
    except (OSError, subprocess.CalledProcessError) as error:
        return {"decision": "block", "reason": f"commit-before-stop could not read git status ({error}). Check the repo, then stop."}
    if not files:
        return None
    shown = "\n".join(files[:15]) + (f"\n... and {len(files) - 15} more" if len(files) > 15 else "")
    return {
        "decision": "block",
        "reason": (
            "Uncommitted files would be checkpoint-committed under Elijah's name. Commit them first as the dev account "
            "(`source ~/.parallax/aidev-env.sh`, then git add and git commit). Do not delete files you did not create; "
            "if some are not yours, say so in your reply instead. "
            "Files:\n" + shown
        ),
    }


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except (ValueError, OSError):
        payload = {}
    if not isinstance(payload, dict):
        payload = {}
    cwd = payload.get("cwd") or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
    response = decide(payload, cwd)
    if response:
        print(json.dumps(response))
    return 0


if __name__ == "__main__":
    sys.exit(main())
