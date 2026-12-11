"""Blocks the three Audrey Mail mistakes that cost the most (see README): a build on John's Mac without his yes,
a GitHub build that starts by itself (free minutes), and touching the update signing key.
A local build John said yes to is run with JOHN_OK=1 at the start of that command.
shortcut: catches Claude's honest mistakes, not a determined bypass (e.g. a path built from variables); the key itself stays outside the repo."""
import json, re, sys

LOCAL_BUILD = re.compile(r"scripts/(build\.sh|safe|install-iphone\.sh)\b|\bswift\s+(build|run|test)\b|\bxcodebuild\b")
# a trigger as its own key (push:) or inline after on: (on: push / on: [push, workflow_dispatch])
AUTO_TRIGGER = re.compile(r"^\s*-?\s*(push|pull_request|pull_request_target|schedule|workflow_run)\s*:"
                          r"|^\s*['\"]?on['\"]?\s*:\s*\[?[^\n#]*\b(push|pull_request|schedule|workflow_run)\b", re.M)
SHELL_SPLIT = re.compile(r"[;&|\n`(){}]")
SHELL_WRITE = re.compile(r">\s*['\"]?\S*\.github/workflows|(\btee\b|\bsed\s+-i|\bperl\s+-\w*i|\bcp\b|\bmv\b|\bln\b)[^;|&\n]*\.github/workflows")

def problem(tool, inp):
    # every field except the text being written, so README edits that name the key stay allowed
    paths = " ".join(str(v) for k, v in inp.items() if k not in ("content", "old_string", "new_string", "edits", "new_source"))
    if "update-signing" in paths:
        return "Hands off the update signing key: if it leaks or is lost, installed copies cannot be updated. Only release.sh reads it."
    if tool == "Bash":
        cmd = inp["command"] if "command" in inp else ""
        for part in SHELL_SPLIT.split(cmd):
            part = part.strip()
            # a git/gh call only mentions scripts (commit messages); JOHN_OK=1 counts only on the build's own part
            if LOCAL_BUILD.search(part) and not part.startswith("JOHN_OK=1 ") and not re.match(r"(git|gh)\s", part):
                return "Builds run on GitHub (scripts/cloud-build.sh). A build on John's Mac needs his yes for this job; then start that command with JOHN_OK=1."
        if SHELL_WRITE.search(cmd):
            return "Change the GitHub build file with the edit tools, so the guard can check it for automatic triggers."
    if tool in ("Edit", "MultiEdit", "Write") and ".github/workflows/" in inp.get("file_path", ""):
        new = inp.get("content", "") + inp.get("new_string", "") + "".join(e.get("new_string", "") for e in inp.get("edits", []))
        if AUTO_TRIGGER.search(new):
            return "GitHub builds start by hand only: auto-commit pushes every ~10 minutes and free build minutes are scarce. Only workflow_dispatch."
    return None

def main():
    data = json.load(sys.stdin)
    why = problem(data.get("tool_name", ""), data.get("tool_input", {}))
    if why:
        print("Blocked by the Audrey Mail guard: " + why, file=sys.stderr)
        sys.exit(2)

if __name__ == "__main__":
    main()
