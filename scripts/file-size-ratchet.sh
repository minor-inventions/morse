#!/usr/bin/env bash
# Fails when a Swift file grows past its line limit, or when a limit goes up.
#
# Big files are where parallel sessions collide (App/AppModel.swift was 821 lines
# and 25 of 44 PRs touched it). Every Swift file in the repo may have up to 400
# lines. The files already over that are listed in scripts/file-size-limits.txt,
# each with its own limit, and those limits can only go down:
#
#   - a file longer than its limit fails;
#   - a limit higher than the same file's limit in origin/main's copy of the list
#     fails, and so does a new entry above 400 (a file that was under the default);
#   - an entry for a file that no longer exists, or that is back under 400, fails
#     with a note to remove it.
#
# When a listed file shrinks, `--update` lowers its limit to its new size (it never
# raises one). Run it and commit the list with the change that made the file smaller.
#
#   scripts/file-size-ratchet.sh                  check
#   scripts/file-size-ratchet.sh --update         lower limits to today's sizes
#   scripts/file-size-ratchet.sh --base <ref>     compare limits with another ref
#
# Paths are read as the second space-separated field, so a path with a space in it
# isn't supported (none in this repo).
#
# Counts tracked and new (not ignored) .swift files. With no origin/main, or no list
# there yet, limits are checked against this branch's list only, and it says so.
set -euo pipefail

default_limit=400
base_ref="origin/main"
update=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --update) update=1 ;;
        --base)
            [[ $# -ge 2 ]] || { echo "file-size-ratchet: --base needs a ref" >&2; exit 2; }
            base_ref="$2"; shift ;;
        *) echo "file-size-ratchet: unknown option $1" >&2; exit 2 ;;
    esac
    shift
done

cd "$(git rev-parse --show-toplevel)"
limits="scripts/file-size-limits.txt"
[[ -f "$limits" ]] || { echo "file-size-ratchet: $limits is missing" >&2; exit 2; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# "<lines> <path>" for every Swift file.
git ls-files -z --cached --others --exclude-standard -- '*.swift' |
    while IFS= read -r -d '' file; do
        # A tracked file deleted but not yet staged is skipped.
        if [[ -f "$file" ]]; then printf '%s %s\n' "$(wc -l <"$file" | tr -d ' ')" "$file"; fi
    done >"$tmp/sizes"

base_note=""
if git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    if ! git show "$base_ref:$limits" >"$tmp/base" 2>/dev/null; then
        : >"$tmp/base"
        base_note="$base_ref has no $limits yet: limits checked against this branch's list only"
    fi
else
    : >"$tmp/base"
    base_note="no $base_ref to compare limits with (git fetch origin to check)"
fi

if [[ $update -eq 1 ]]; then
    [[ -s "$tmp/sizes" ]] || { echo "file-size-ratchet: found no Swift files, nothing updated" >&2; exit 2; }
    # Keep the header comments; lower each limit to the file's size; drop entries
    # for files that are gone or back under the default.
    awk -v def="$default_limit" '
        FNR == NR { size[$2] = $1; next }
        /^#/ || NF == 0 { print; next }
        {
            path = $2
            if (!(path in size) || size[path] <= def) next
            limit = $1 + 0
            if (size[path] < limit) limit = size[path]
            print limit, path
        }
    ' "$tmp/sizes" "$limits" >"$tmp/new"
    if cmp -s "$tmp/new" "$limits"; then
        echo "file-size-ratchet: limits already match today's sizes"
    else
        diff -u "$limits" "$tmp/new" | sed -n '3,$p' | grep '^[-+]' || true
        cp "$tmp/new" "$limits"
        echo "file-size-ratchet: lowered limits in $limits"
    fi
    exit 0
fi

has_base=1
[[ -z "$base_note" ]] || has_base=0
awk -v def="$default_limit" -v limits_file="$limits" -v has_base="$has_base" '
    FILENAME == ARGV[1] { if ($0 !~ /^#/ && NF == 2) base[$2] = $1 + 0; next }
    FILENAME == ARGV[2] {
        if ($0 ~ /^#/ || NF == 0) next
        if (NF != 2 || $1 !~ /^[0-9]+$/) { bad[++nbad] = limits_file ":" FNR ": expected \"<lines> <path>\""; next }
        limit[$2] = $1 + 0
        next
    }
    { size[$2] = $1 + 0 }
    END {
        for (path in limit) {
            was = (path in base) ? base[path] : def
            if (has_base && limit[path] > was)
                bad[++nbad] = path ": limit raised to " limit[path] " (was " was "). Limits only go down: make the file smaller instead"
            if (!(path in size))
                bad[++nbad] = path ": listed in " limits_file " but not found. Remove its line"
            else if (size[path] <= def)
                bad[++nbad] = path ": " size[path] " lines, under " def " now. Remove its line from " limits_file " (or run --update)"
        }
        for (path in size) {
            max = (path in limit) ? limit[path] : def
            if (size[path] > max)
                bad[++nbad] = path ": " size[path] " lines, over its limit of " max ". Split it by concern, or move logic into MorseKit"
            else if ((path in limit) && size[path] < limit[path])
                lower[++nlower] = path " (" size[path] " < " limit[path] ")"
            files++
        }
        if (nbad) {
            print "file sizes: " nbad " problem" (nbad > 1 ? "s" : "") ":"
            for (i = 1; i <= nbad; i++) print "  " bad[i]
            exit 1
        }
        n = 0; for (path in limit) n++
        printf "file sizes ok: %d Swift files, %d over %d on the limits list\n", files, n, def
        if (nlower) {
            print "  smaller than their limits, lower them with --update:"
            for (i = 1; i <= nlower; i++) print "    " lower[i]
        }
    }
' "$tmp/base" "$limits" "$tmp/sizes"

[[ -z "$base_note" ]] || echo "  $base_note"
