import json, subprocess, sys
import os; HERE = os.path.dirname(os.path.abspath(__file__)); G = os.path.join(HERE, "guard.py")  # run: python3 .claude/hooks/guard_test.py
K = "update-signing.key"; B = "scripts/build.sh"; W = "/p/.github/workflows/build.yml"
cases = [
 ("Bash", {"command": B}, 2),
 ("Bash", {"command": "JOHN_OK=1 " + B}, 0),
 ("Bash", {"command": "echo JOHN_OK=1; " + B}, 2),
 ("Bash", {"command": "swift build -c release"}, 2),
 ("Bash", {"command": "xcodebuild -project x"}, 2),
 ("Bash", {"command": "scripts/install-iphone.sh"}, 2),
 ("Bash", {"command": "git commit -m 'guard stops " + B + "'"}, 0),
 ("Bash", {"command": "git status && " + B}, 2),
 ("Bash", {"command": "git log $(" + B + ")"}, 2),
 ("Bash", {"command": "git status & " + B}, 2),
 ("Bash", {"command": "(" + B + ")"}, 2),
 ("Grep", {"pattern": "x", "glob": "*update-signing*"}, 2),
 ("Bash", {"command": "scripts/cloud-build.sh --core"}, 0),
 ("Bash", {"command": "scripts/release.sh 'x' --publish"}, 0),
 ("Bash", {"command": "cat ~/x/" + K}, 2),
 ("Bash", {"command": "echo 'on: push' > .github/workflows/build.yml"}, 2),
 ("Bash", {"command": "cat .github/workflows/build.yml"}, 0),
 ("Bash", {"command": "sed -e x <<'E' > out.py\nopen('.github/workflows/build.yml')\nE"}, 0),
 ("Bash", {"command": "cp /tmp/x.yml .github/workflows/build.yml"}, 2),
 ("Bash", {"command": "sed -i '' s/a/b/ .github/workflows/build.yml"}, 2),
 ("Read", {"file_path": "/a/" + K}, 2),
 ("Grep", {"pattern": "x", "path": "/a/" + K}, 2),
 ("Glob", {"pattern": "**/update-signing*"}, 2),
 ("Edit", {"file_path": "/p/README.md", "old_string": K, "new_string": "x"}, 0),
 ("Edit", {"file_path": W, "old_string": "on:", "new_string": "on:\n  push:\n    branches: [main]"}, 2),
 ("Write", {"file_path": W, "content": "on: [push, workflow_dispatch]\n"}, 2),
 ("Write", {"file_path": W, "content": "on: push\n"}, 2),
 ("Write", {"file_path": W, "content": "\"on\":\n  push:\n"}, 2),
 ("Write", {"file_path": W, "content": "on: {push: {branches: [main]}}\n"}, 2),
 ("Write", {"file_path": W, "content": "on:\n  - push\n"}, 2),
 ("Write", {"file_path": W, "content": "on:\n  workflow_dispatch:\n  repository_dispatch:\n"}, 2),
 ("Write", {"file_path": W, "content": "name: x\njobs: {}\n"}, 2),
 ("Write", {"file_path": "/p/.github/workflows/b.yaml", "content": "on:\n  schedule:\n    - cron: '0 0 * * *'\n"}, 2),
 ("Write", {"file_path": W, "content": "on: [workflow_dispatch]\n"}, 0),
 ("Write", {"file_path": W, "content": "on: [workflow_dispatch,\n  push]\n"}, 2),
 ("Write", {"file_path": W, "content": "on: >\n  push\n"}, 2),
 ("Write", {"file_path": W, "content": "on:\n  workflow_dispatch:\non:\n  push:\n"}, 2),
 ("Write", {"file_path": W, "content": "on: []\n"}, 2),
 ("Write", {"file_path": W, "content": "x: &t {push: {}}\non: [workflow_dispatch, *t]\n"}, 2),
 ("Write", {"file_path": W, "content": "on: {workflow_dispatch: {}, <<: {push: {}}}\n"}, 2),
 ("Edit", {"file_path": os.path.join(HERE, "../../.github/workflows/build.yml"), "old_string": "not in the file", "new_string": "on: push"}, 2),
 ("Edit", {"file_path": os.path.join(HERE, "../../.github/workflows/build.yml"), "old_string": "default: false", "new_string": "default: true"}, 0),
 ("Edit", {"file_path": os.path.join(HERE, "../../.github/workflows/build.yml"), "old_string": "  workflow_dispatch:\n", "new_string": "  workflow_dispatch:\n  push:\n"}, 2),
 ("Write", {"file_path": W, "content": "on:\n  workflow_dispatch:\n    inputs:\n      core_only:\n        description: Only the quick check\n"}, 0),
 ("Write", {"file_path": W, "content": open(os.path.join(HERE, "../../.github/workflows/build.yml")).read()}, 0),
]
bad = 0
for tool, inp, want in cases:
    r = subprocess.run(["python3", "-I", G], input=json.dumps({"tool_name": tool, "tool_input": inp}), capture_output=True, text=True)
    if r.returncode != want:
        bad += 1; print("FAIL", tool, inp, "got", r.returncode, r.stderr)
print(len(cases), "cases, failures:", bad); sys.exit(bad > 0)
