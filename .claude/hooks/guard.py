"""Blocks the three Audrey Mail mistakes that cost the most (see README): a build on John's Mac without his yes,
a GitHub build that starts by itself (free minutes), and touching the update signing key.
A local build John said yes to is run with JOHN_OK=1 in front of the command."""
import json, re, sys

LOCAL_BUILD = re.compile(r"scripts/(build\.sh|safe|install-iphone\.sh)\b|\bswift\s+(build|run|test)\b|\bxcodebuild\b")
AUTO_TRIGGER = re.compile(r"^\s*-?\s*(push|pull_request|pull_request_target|schedule)\s*:", re.M)

def problem(tool, inp):
    target = inp.get("command", "") if tool == "Bash" else inp.get("file_path", "")
    if "update-signing.key" in target:
        return "Hands off the update signing key: if it leaks or is lost, installed copies cannot be updated. Only release.sh reads it."
    if tool == "Bash":
        cmd = inp.get("command", "")
        # git/gh commands only mention scripts (commit messages), they never run them
        if LOCAL_BUILD.search(cmd) and "JOHN_OK=1" not in cmd and not re.match(r"\s*(git|gh)\s", cmd):
            return "Builds run on GitHub (scripts/cloud-build.sh). A build on John's Mac needs his yes for this job; then put JOHN_OK=1 in front of the command."
    if tool in ("Edit", "MultiEdit", "Write") and ".github/workflows/" in inp.get("file_path", ""):
        new = inp.get("content", "") + inp.get("new_string", "") + "".join(e.get("new_string", "") for e in inp.get("edits", []))
        if AUTO_TRIGGER.search(new):
            return "GitHub builds start by hand only: auto-commit pushes every ~10 minutes and free build minutes are scarce. No push, pull_request or schedule trigger."
    return None

def main():
    data = json.load(sys.stdin)
    why = problem(data.get("tool_name", ""), data.get("tool_input", {}))
    if why:
        print("Blocked by the Audrey Mail guard: " + why, file=sys.stderr)
        sys.exit(2)

if __name__ == "__main__":
    main()
