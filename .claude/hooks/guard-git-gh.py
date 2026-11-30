#!/usr/bin/env python3
"""PreToolUse hook: hard-enforces the Lab 2 trust boundary.

Blocks (exit 2, reason on stderr) commands that would let an agent:
  - push to staging/main, force-push, or delete a remote branch
  - open or merge a PR whose base is not `dev`, or retarget one with `gh pr edit --base`
  - merge through the REST or GraphQL API, or Parallax's merge_when_ready tool (neither gets the base check)
  - set Project Status to Staging Candidate/Released, or set Human Review
  - change rulesets, branch protection, secrets, or repo settings

Everything else passes (exit 0). It fails closed: an error inside the hook, or a PR base it cannot read, blocks.
A merge must name its PR and repo: `gh pr merge <number> --repo <owner>/<repo>`, or `gh pr merge <PR URL>`.
The base is read with `gh api`, because Parallax's `gh` refuses `gh pr view` from agents.

It reads commands as text, so it stops mistakes, not a determined bypass (a script file, a command held in a
variable, a `gh` alias, a direct HTTP call). The GitHub rulesets are the real boundary for branches.
Tests: `python3 -m unittest discover -s .claude/hooks`. IDs below are Project field/option IDs (not secrets);
if the Project's fields are recreated, update them.
"""
import json
import os
import re
import shlex
import subprocess
import sys

HUMAN_REVIEW_FIELD = "PVTSSF_lAHOCrib984Bl-YBzhoTMdY"
HUMAN_ONLY_STATUS_OPTIONS = {
    "79de7b4d": "Staging Candidate",
    "98236657": "Released",
}
PROTECTED = ("staging", "main")
# Commands that run text they are given: their quoted arguments, and any heredoc in the command, are checked too.
RUNNERS = ("bash", "sh", "zsh", "dash", "ksh", "ssh", "eval", "watch", "su")
MAX_DEPTH = 6
MERGE_FORM = "use `gh pr merge <number> --repo <owner>/<repo>` (or pass the PR's URL)"

# `gh pr merge` flags. Any other flag blocks, so a value can never be mistaken for the PR to check.
MERGE_VALUE_LONG = ("--author-email", "--body", "--body-file", "--subject", "--match-head-commit", "--repo")
MERGE_BOOL_LONG = ("--auto", "--delete-branch", "--disable-auto", "--help", "--merge", "--rebase", "--squash")
MERGE_VALUE_SHORT = "AbFtR"
MERGE_BOOL_SHORT = "dhmrs"

API_FIELD_FLAGS = ("--field", "--raw-field", "--input")
GRAPHQL_MERGES = re.compile(r"\b(mergePullRequest|enablePullRequestAutoMerge|enqueuePullRequest|mergeBranch)\b")
REST_MERGES = (
    re.compile(r"(^|/)pulls/[^/\s]+/merge/?(\?.*)?$"),
    re.compile(r"(^|/)repos/[^/\s]+/[^/\s]+/merges/?(\?.*)?$"),
)
HEREDOC = re.compile(r"<<(-?)[ \t]*(\\?)(['\"]?)([A-Za-z_][\w.-]*)\3")
SUBSTITUTION = re.compile(r"(?<!\\)(?:\$\(|`)")
ANSI_QUOTED = re.compile(r"\$'((?:[^'\\]|\\.)*)'", re.S)
PUNCTUATION = ";&|()<>"


def block(msg: str) -> None:
    print(f"BLOCKED by .claude/hooks/guard-git-gh.py: {msg}", file=sys.stderr)
    sys.exit(2)


# ---- reading the command ----------------------------------------------------------------------------------------


def scan(s, i, closer, nested, bodies):
    """Rewrite shell text from s[i] into one line that shlex can read, until `closer` (")" or "`") or the end.

    Newlines become ";" and comments are dropped. Each command substitution is replaced by "$SUB" with its
    contents added to `nested`, so it is checked as a command of its own. Heredoc bodies are moved to `bodies`;
    command_lists() decides whether they are only data. Returns (rewritten text, index after the closer)."""
    out, quote, quote_at, depth, pending = [], None, 0, 0, []

    def close_quote():
        # A quoted ">" or ";" is text, but shlex drops the quotes, so it would look like an operator.
        content = "".join(out[quote_at + 1:])
        if content and set(content) <= set(PUNCTUATION):
            out[quote_at + 1:] = ["_"]

    n = len(s)
    while i < n:
        c = s[i]
        if quote == "'":
            if c == "'":
                close_quote()
                quote = None
            out.append(c)
            i += 1
            continue
        if c == "\\":
            if s[i + 1:i + 2] != "\n":
                out.append(s[i:i + 2])
            i += 2
            continue
        if c == "`" and closer == "`" and quote is None:
            return "".join(out), i + 1
        ansi = ANSI_QUOTED.match(s, i) if quote is None else None
        if ansi:  # $'...' has its own escapes, including \'
            text = re.sub(r"\\(.)", lambda e: {"n": "\n", "t": "\t"}.get(e.group(1), e.group(1)), ansi.group(1), flags=re.S)
            out.append(shlex.quote(text))
            i = ansi.end()
            continue
        if s.startswith("$(", i) or c == "`":
            inner, i = scan(s, i + (1 if c == "`" else 2), "`" if c == "`" else ")", nested, bodies)
            nested.append(inner)
            out.append("$SUB")
            continue
        if quote == '"':
            if c == '"':
                close_quote()
                quote = None
            out.append(c)
            i += 1
            continue
        if c in "'\"":
            quote, quote_at = c, len(out)
        elif c == "#" and (not out or (not out[-1].startswith("\\") and out[-1][-1] in " \t;&|")):
            while i < n and s[i] != "\n" and not (closer == "`" and s[i] == "`"):
                i += 1
            continue
        elif s.startswith("<<<", i):
            out.append("<<<")
            i += 3
            continue
        elif s.startswith("<<", i):
            m = HEREDOC.match(s, i)
            if m:
                dash, slash, quoted, word = m.groups()
                pending.append((word, bool(dash), bool(slash or quoted)))
                out.append(f"<< {word}")
                i = m.end()
                continue
        elif c == "(":
            depth += 1
        elif c == ")":
            if depth == 0 and closer == ")":
                return "".join(out), i + 1
            depth -= 1
        elif c == "\n":
            i += 1
            for word, dash, literal in pending:
                i = read_heredoc(s, i, word, dash, literal, nested, bodies)
            pending = []
            out.append(" ; ")
            continue
        out.append(c)
        i += 1
    return "".join(out), n


def read_heredoc(s, i, word, dash, literal, nested, bodies):
    """Consume one heredoc body starting at s[i]; return the index after its end line.
    With no end line, nothing is consumed, so the text is still checked as commands."""
    pos, body = i, []
    while pos < len(s):
        end = s.find("\n", pos)
        end = len(s) if end == -1 else end
        line = s[pos:end]
        if (line.lstrip("\t") if dash else line) == word:
            text = "\n".join(body)
            bodies.append(text)
            if not literal:  # an unquoted heredoc still runs $(...) and backticks
                at = 0
                while True:
                    m = SUBSTITUTION.search(text, at)
                    if not m:
                        break
                    inner, at = scan(text, m.end(), "`" if m.group() == "`" else ")", nested, bodies)
                    nested.append(inner)
            return end + 1
        body.append(line)
        pos = end + 1
    return i


def split_simple_commands(line):
    """One token list per simple command, splitting on ; && || | ( ) outside quotes, without redirections."""
    lex = shlex.shlex(line, posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    lex.commenters = ""  # scan() has already removed comments
    try:
        toks = list(lex)
    except ValueError:  # unreadable quoting: ignore the quotes, so that every word is checked as a command
        toks = re.findall(r"[;&|()<>]+|[^\s;&|()<>'\"`]+", line)
    cur, skip_target = [], False
    for t in toks + [";"]:
        punctuation = bool(t) and set(t) <= set(PUNCTUATION)
        if punctuation and ("<" in t or ">" in t):
            if set(t) & set(";()"):
                if cur:
                    yield cur
                cur = []
            elif cur and cur[-1] in ("0", "1", "2"):
                cur.pop()  # the 2 in 2>&1
            skip_target = "(" not in t and t != "<<<"  # a here-string is text a shell may run
        elif punctuation:
            if cur:
                yield cur
            cur, skip_target = [], False
        elif skip_target:
            skip_target = False
        else:
            cur.append(t)


def runs_text(word):
    return os.path.basename(word) in RUNNERS


def may_run_a_heredoc(words):
    if any(runs_text(w) or w in ("$SHELL", "${SHELL}") for w in words):
        return True
    return words[0] in ("source", ".") and any("/dev/stdin" in w for w in words)


def command_lists(cmd: str, depth: int = 0):
    """Every simple command in `cmd`, including those inside substitutions and text handed to a shell."""
    if depth > MAX_DEPTH:
        block("the command is nested too deeply to check.")
    nested, bodies, found = [], [], []
    line, _ = scan(cmd, 0, None, nested, bodies)
    for words in split_simple_commands(line):
        found.append(words)
        at = next((i for i, w in enumerate(words) if runs_text(w)), None)
        if at is None:
            continue
        rest = words[at + 1:]
        if words[at] == "eval":
            found += command_lists(" ".join(rest), depth + 1)
        for word in rest:
            if re.search(r"\s", word):
                found += command_lists(word, depth + 1)
    for inner in nested:
        found += command_lists(inner, depth + 1)
    # A heredoc is data (a commit message, a file) unless something in the command could run it.
    if any(may_run_a_heredoc(words) for words in found):
        for body in bodies:
            found += command_lists(body, depth + 1)
    return found


def gh_command(args):
    """Split the words after `gh` into (command words, remaining args, --repo given before them)."""
    path, repo, i = [], None, 0
    while i < len(args) and len(path) < 2:
        a = args[i]
        if a in ("-R", "--repo", "--hostname"):
            if a != "--hostname" and i + 1 < len(args):
                repo = args[i + 1]
            i += 2
            continue
        if a.startswith("--repo="):
            repo = a.split("=", 1)[1]
        elif a.startswith("-R"):
            repo = a[2:].lstrip("=")
        elif not a.startswith("-"):
            path.append(a)
            if path[0] == "api":
                i += 1
                break
        i += 1
    return path, args[i:], repo


# ---- the checks -------------------------------------------------------------------------------------------------


def check_push(w):
    args = w[w.index("push") + 1:]
    for a in args:
        if a in ("-f", "--force", "--force-with-lease", "--mirror", "--delete", "-d") or a.startswith("--force"):
            block("force-push or remote branch deletion is not allowed.")
        ref = a.split(":")[-1].removeprefix("refs/heads/")
        if a.startswith("+") or (":" in a and not a.startswith("-") and a.split(":")[0] == ""):
            block("force or delete refspec is not allowed.")
        if ref in PROTECTED:
            block(f"pushing to '{ref}' is human-controlled; open a PR into dev instead.")
    # bare `git push` / `git push origin` from a protected branch
    cur = subprocess.run(["git", "branch", "--show-current"], capture_output=True, text=True).stdout.strip()
    if cur in PROTECTED:
        block(f"current branch is '{cur}'; work on a branch from dev.")


def option(w, *names):
    for i, a in enumerate(w):
        for n in names:
            if a == n and i + 1 < len(w):
                return w[i + 1]
            if a.startswith(n + "="):
                return a.split("=", 1)[1]
            if len(n) == 2 and a.startswith(n) and len(a) > 2:
                return a[2:]
    return None


def check_pr_create(args):
    if option(args, "--base", "-B") != "dev":
        block("`gh pr create` must pass `--base dev` explicitly (the default base is main).")


def check_pr_edit(args):
    base = option(args, "--base", "-B")
    if base is not None and base != "dev":
        block("an agent may not move a PR's base away from dev.")


def parse_merge(args, repo):
    """Return (targets, repo) from the arguments of `gh pr merge`."""
    targets, i = [], 0
    while i < len(args):
        a = args[i]
        i += 1
        if a.split("=", 1)[0] == "--admin":
            block("`gh pr merge --admin` bypasses branch rules and is not allowed.")
        if a.startswith("--"):
            name, eq, value = a.partition("=")
            if name in MERGE_VALUE_LONG:
                if not eq:
                    value = args[i] if i < len(args) else ""
                    i += 1
                if name == "--repo":
                    repo = value
            elif name not in MERGE_BOOL_LONG:
                block(f"unknown `gh pr merge` flag '{name}'; {MERGE_FORM}.")
        elif a.startswith("-") and len(a) > 1:
            for j in range(1, len(a)):
                if a[j] in MERGE_VALUE_SHORT:
                    value = a[j + 1:].lstrip("=")
                    if not value:
                        value = args[i] if i < len(args) else ""
                        i += 1
                    if a[j] == "R":
                        repo = value
                    break
                if a[j] not in MERGE_BOOL_SHORT:
                    block(f"unknown `gh pr merge` flag '-{a[j]}'; {MERGE_FORM}.")
        else:
            targets.append(a)
    return targets, repo


def check_pr_merge(args, repo):
    targets, repo = parse_merge(args, repo)
    if len(targets) != 1:
        block(f"name exactly one PR to merge; {MERGE_FORM}.")
    if repo is not None:
        repo = re.sub(r"^(https://)?github\.com/", "", repo)
    url = re.fullmatch(r"https://github\.com/([^/]+/[^/]+)/pull/(\d+)/?", targets[0])
    if url:
        if repo is not None and repo.lower() != url.group(1).lower():
            block("the PR URL and --repo name different repos.")
        repo, number = url.group(1), url.group(2)
    elif targets[0].isdigit() and repo:
        number = targets[0]
    else:
        block(f"cannot tell which PR and repo this merges; {MERGE_FORM}.")
    parts = repo.split("/")
    if len(parts) != 2 or not all(re.fullmatch(r"[\w.-]+", p) and p not in (".", "..") for p in parts):
        block(f"'{repo}' is not an <owner>/<repo> name on github.com; {MERGE_FORM}.")
    lookup = ["gh", "api", f"repos/{repo}/pulls/{number}", "--jq", ".base.ref"]
    r = subprocess.run(lookup, capture_output=True, text=True, timeout=30)
    base = r.stdout.strip()
    if r.returncode != 0 or not base:
        why = " ".join(r.stderr.split())[:300] or "no output"
        block(f"could not determine the PR's base branch; refusing to merge (fail closed). gh said: {why}")
    if base != "dev":
        block(f"PR base is '{base}'; only PRs into dev may be merged by an agent.")


def check_project_edit(w):
    if option(w, "--field-id") == HUMAN_REVIEW_FIELD:
        block("Human Review is set only by Elijah.")
    opt = option(w, "--single-select-option-id")
    if opt in HUMAN_ONLY_STATUS_OPTIONS:
        block(f"Status '{HUMAN_ONLY_STATUS_OPTIONS[opt]}' is human-controlled (staging/main promotion).")


def check_api(args):
    args = [re.sub(r"^-i+(?=[XfF])", "-", a) for a in args]  # -iX PUT is -i -X PUT
    seg = " ".join(args)
    has_fields = any(a.startswith(("-f", "-F")) or a.split("=", 1)[0] in API_FIELD_FLAGS for a in args)
    method = (option(args, "-X", "--method") or ("POST" if has_fields else "GET")).upper()
    if any(a == "graphql" or a.endswith("/graphql") for a in args):
        if HUMAN_REVIEW_FIELD in seg or any(o in seg for o in HUMAN_ONLY_STATUS_OPTIONS):
            block("setting Human Review or a human-only Status through GraphQL is not allowed.")
        if GRAPHQL_MERGES.search(seg):
            block(f"merging through GraphQL skips the base check; {MERGE_FORM}.")
        # A query the hook cannot read could be a merge.
        if any(a.split("=", 1)[0] == "--input" for a in args) or re.search(r"(^|\s|=|-[fF])query=[@$]", seg):
            block("write the GraphQL query in the command itself, so it can be checked.")
    endpoints = [a for a in args if not re.search(r"\s", a)]  # text with spaces is a body, not a path
    if method != "GET" and any(p.search(a) for a in endpoints for p in REST_MERGES):
        block(f"merging through the REST API skips the base check; {MERGE_FORM}.")
    if re.search(r"rulesets|/protection|actions/secrets|dependabot/secrets|/hooks\b", seg):
        if method != "GET" or has_fields:
            block("changing rulesets, branch protection, secrets or webhooks is not allowed.")


def check_gh(args):
    path, rest, repo = gh_command(args)
    if not path:
        return
    group, verb = path[0], path[1] if len(path) > 1 else ""
    if group == "api":
        check_api(rest)
    elif group == "pr" and verb in ("create", "new"):
        check_pr_create(rest)
    elif group == "pr" and verb == "edit":
        check_pr_edit(rest)
    elif group == "pr" and verb == "merge":
        check_pr_merge(rest, repo)
    elif group == "project" and verb == "item-edit":
        check_project_edit(rest)
    elif (
        (group == "repo" and verb in ("edit", "delete", "archive", "rename"))
        or (group == "secret" and verb in ("set", "delete"))
        or group == "ruleset"
    ):
        block("changing repo settings, secrets or rulesets is not allowed.")


def main():
    data = json.load(sys.stdin)
    if data.get("tool_name", "").endswith("merge_when_ready"):
        block(f"merge_when_ready merges as Elijah and skips the base check; {MERGE_FORM}.")
    cmd = (data.get("tool_input") or {}).get("command", "")
    if not cmd:
        sys.exit(0)
    if data.get("tool_name") == "PowerShell":  # there a backtick escapes or continues a line; it runs nothing
        cmd = re.sub(r"`\r?\n", " ", cmd).replace("`", "")
    cmd = cmd.replace("\r\n", "\n")

    for w in command_lists(cmd):
        if "git" in w and "push" in w[w.index("git"):]:
            check_push(w[w.index("git"):])
        for i, word in enumerate(w):
            if os.path.basename(word) == "gh":
                check_gh(w[i + 1:])
    sys.exit(0)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:  # exit 1 would let the command run, so every failure here must block
        block(f"the hook itself failed ({type(error).__name__}: {error}); blocking to be safe.")
