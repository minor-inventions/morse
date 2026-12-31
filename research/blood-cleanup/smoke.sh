#!/usr/bin/env bash
# End-to-end check against Spokenly's pinned weights. The first prompt repeats after unrelated text.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
./run.sh spokenly >"$tmp/out"
awk -F '\t' '
    NF != 2 || $1 !~ /^[0-9]+$/ || $2 == "" { exit 1 }
    NR == 1 { first = $2 }
    NR == 3 && $2 !~ /15 per person/ { exit 1 }
    END { if (NR != 7 || first != "Where is the station?" || first != $2) exit 1 }
' "$tmp/out"
printf 'word %.0s' {1..2000} >"$tmp/long"
status=0
./run.sh spokenly "$tmp/long" >"$tmp/out" 2>"$tmp/err" || status=$?
[[ $status == 5 && ! -s $tmp/out ]]
grep -q 'No complete cleanup' "$tmp/err"
