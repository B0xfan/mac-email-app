#!/bin/zsh
# Plain list of what changed since the last published update, to say what is new or to feed release.sh.
#   scripts/whats-new.sh [commit]   (default: HEAD)
# shortcut: "auto backup" commits are left out, so work saved only by an auto backup is not listed; write a named commit for it.
set -euo pipefail
cd "$(dirname "$0")/.."
TO="${1:-HEAD}"
git fetch -q --tags origin 2>/dev/null || true
LAST=$(git describe --tags --abbrev=0 --match 'v*' "$TO" 2>/dev/null || true)
echo "What is new since ${LAST:-the start}:"
git log --no-merges --format='- %s' ${LAST:+$LAST..}"$TO" | grep -v '^- auto backup:' || echo "- nothing named yet"
