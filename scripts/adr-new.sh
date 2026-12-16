#!/usr/bin/env bash
# adr-new.sh "<the decision as a sentence>": a new ADR from docs/adr/template.md, with a
# number no other session on this Mac or open PR has.
# adr-new.sh --next: print the next free number and stop.
#
# Why not "highest number in docs/adr/ plus one": parallel worktrees each saw the same
# highest number and picked the same next one (0011, later renamed 0012). The next free
# number here is one more than the highest in any of:
#   - every ADR any branch here ever had, local and fetched, deleted ones included (all
#     worktrees share one .git)
#   - every worktree's docs/adr/ folder on disk, so an ADR not committed yet still counts
#   - open PRs on GitHub (best effort: skipped offline), for sessions on other machines
# and it's taken under a lock in the shared .git, with the file written before the lock
# is let go, so two sessions running this at once get different numbers.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
dir="docs/adr"

highest() {
    {
        git worktree list --porcelain | sed -n 's/^worktree //p' | while IFS= read -r wt; do
            ls "$wt/$dir" 2>/dev/null
        done
        gh pr list --state open --limit 100 --json files --jq '.[].files[].path' 2>/dev/null || true
        git log --all --format= --name-only -- "$dir/" 2>/dev/null
    } | sed -nE 's|^(.*/)?([0-9]{4})-[^/]*\.md$|\2|p' | sort -n | tail -1
}

next() {
    local h
    h=$(highest)
    printf '%04d' $((10#${h:-0} + 1))
}

lock="$(git rev-parse --git-common-dir)/adr-new.lock"
take_lock() {
    local tries=0
    until mkdir "$lock" 2>/dev/null; do
        # A holder that crashed leaves the folder; nothing holds it for more than a minute.
        if [[ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]]; then rm -rf "$lock"; continue; fi
        ((tries++ == 0)) && echo "adr-new: another session is numbering an ADR, waiting…"
        sleep 1
    done
    trap 'rm -rf "$lock"' EXIT
}

slugify() { tr '[:upper:]' '[:lower:]' <<<"$1" | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-48 | sed -E 's/-+$//'; }

case "${1:-}" in
    "" | -h | --help)
        sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//'
        exit 2
        ;;
    --next)
        git fetch -q origin 2>/dev/null || true
        next
        echo
        ;;
    -*)
        echo "adr-new: unknown option $1" >&2
        exit 2
        ;;
    *)
        title="$1"
        slug=$(slugify "$title")
        [[ -n "$slug" ]] || { echo "adr-new: the title needs some letters" >&2; exit 2; }
        git fetch -q origin 2>/dev/null || true
        take_lock
        num=$(next)
        to="$dir/$num-$slug.md"
        sed -e "s/^# N\\. The decision as a plain sentence/# $((10#$num)). $title/" \
            "$dir/template.md" >"$to"
        echo "$to"
        echo "Next: write it and its code: list (docs/adr/README.md)."
        ;;
esac
