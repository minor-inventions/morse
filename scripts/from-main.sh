#!/usr/bin/env bash
# from-main.sh <script> [args...]: run origin/main's copy of a check script against this
# working tree, so a branch can't loosen a check in the same diff it's checked by (hex's
# agent-policy gate does the same). Falls back to the local copy when origin/main doesn't
# have the script yet, or there's no origin/main. To try your own edits to a check, run
# the script directly.
set -uo pipefail

script=$1
shift
cd "$(git rev-parse --show-toplevel)"

if ! git cat-file -e "origin/main:$script" 2>/dev/null; then
    exec bash "$script" "$@"
fi
copy=$(mktemp -t morse-check)
trap 'rm -f "$copy"' EXIT
git show "origin/main:$script" >"$copy"
bash "$copy" "$@"
status=$?
if ((status != 0)) && ! git diff --quiet origin/main -- "$script" 2>/dev/null; then
    echo "(This ran origin/main's $script. Your branch changes it; run $script to try your copy. Main's copy decides until it merges.)"
fi
exit $status
