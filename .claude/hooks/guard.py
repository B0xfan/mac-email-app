"""Blocks the three Audrey Mail mistakes that cost the most (see README): a build on John's Mac without his yes,
a GitHub build that starts by itself (free minutes), and touching the update signing key.
A local build John said yes to is run with JOHN_OK=1 at the start of that command.
shortcut: catches Claude's honest mistakes, not a determined bypass (e.g. a path built from variables); the key itself stays outside the repo."""
import json, re, sys

LOCAL_BUILD = re.compile(r"scripts/(build\.sh|safe|install-iphone\.sh)\b|\bswift\s+(build|run|test)\b|\bxcodebuild\b")
TOP_ON = re.compile(r"""^['"]?(on|true)['"]?\s*:(.*)$""")   # YAML 1.1 reads a bare on as true
MANUAL = {"workflow_dispatch", "workflow_call"}

def triggers_ok(text):
    """Allow-list: a workflow's top-level `on` may name only manual triggers. Anything unclear is refused."""
    lines = text.splitlines()
    tops = [i for i, line in enumerate(lines) if TOP_ON.match(line)]
    if len(tops) != 1:   # none, or a second `on` that a YAML reader might take instead
        return False
    for i in tops:
        raw = TOP_ON.match(lines[i]).group(2)
        if re.search(r"[>|&*!'\"<]", raw):   # anchors, aliases, tags, merges, quotes, block text: refuse, never guess
            return False
        inline = raw.split("#")[0].strip()
        if inline:   # on: x / on: [x, y] / on: {x: {}}, all on this one line
            opened = inline[0] in "[{"
            if inline[0] in ">|&*!'\"" or (opened and inline[-1] != {"[": "]", "{": "}"}[inline[0]]):
                return False
            words = set(re.findall(r"[\w-]+", inline))
            return bool(words) and words <= MANUAL
        keys, child = [], None
        for l in lines[i + 1:]:
            if not l.strip() or l.lstrip().startswith("#"):
                continue
            ind = len(l) - len(l.lstrip())
            if ind == 0:
                break
            child = child or ind
            if ind == child:
                keys.append(l.strip())
        return bool(keys) and all(re.fullmatch(r"(workflow_dispatch|workflow_call)\s*:.*", k) for k in keys)
    return False

def after_edit(tool, inp):
    """The workflow file as it would be after this Write/Edit/MultiEdit."""
    if tool == "Write":
        return inp.get("content", "")
    try:
        text = open(inp["file_path"]).read()
    except OSError:
        text = ""
    for e in inp.get("edits") or [inp]:
        old, new = e.get("old_string", ""), e.get("new_string", "")
        if old not in text:
            return ""   # cannot replay the edit exactly: an empty file has no `on`, so it is refused
        text = text.replace(old, new) if e.get("replace_all") else text.replace(old, new, 1)
    return text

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
    path = inp.get("file_path", "")
    if tool in ("Edit", "MultiEdit", "Write") and ".github/workflows/" in path and path.endswith((".yml", ".yaml")):
        if not triggers_ok(after_edit(tool, inp)):
            return "GitHub builds start by hand only: auto-commit pushes every ~10 minutes and free build minutes are scarce. Only workflow_dispatch."
    return None

def main():
    if sys.argv[1:2] == ["--check-workflows"]:   # used by auto-commit.sh; an unreadable file stops it too
        bad = [f for f in sys.argv[2:] if not triggers_ok(open(f).read())]
        for f in bad:
            print(f"{f}: may only start by hand (workflow_dispatch)", file=sys.stderr)
        sys.exit(1 if bad else 0)
    data = json.load(sys.stdin)
    why = problem(data.get("tool_name", ""), data.get("tool_input", {}))
    if why:
        print("Blocked by the Audrey Mail guard: " + why, file=sys.stderr)
        sys.exit(2)

if __name__ == "__main__":
    main()
