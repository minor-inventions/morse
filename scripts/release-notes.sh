#!/usr/bin/env bash
# Group a platform's changes since its previous stable tag. Mixed commits appear once.
set -euo pipefail
# shellcheck source=scripts/release-paths.sh
. "$(dirname "$0")/release-paths.sh"
case $1 in
    mac) prefix=v; label=Mac ;;
    omarchy) prefix="omarchy-v"; label=Omarchy ;;
    *) exit 2 ;;
esac
end=$(git rev-parse --verify "$2^{commit}")
base=$(git tag --merged "$end" --sort=-version:refname -l "$prefix*" |
    awk -v p="$prefix" '$0 ~ ("^" p "[0-9]+[.][0-9]+[.][0-9]+$") && !found {print; found=1}')
if [[ -z $base && $label == Omarchy ]]; then
    first=$(git log --first-parent --format=%H "$end" -- Omarchy | tail -1)
    if [[ -n $first ]] && git rev-parse --verify -q "$first^" >/dev/null; then base="$first^"; fi
fi
range=${base:+"$base.."}$end
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git log --first-parent --format='%H %s' "$range" -- "${mac[@]}" > "$tmp/Mac"
git log --first-parent --format='%H %s' "$range" -- "${omarchy[@]}" > "$tmp/Omarchy"
cp "$tmp/$label" "$tmp/selected"
awk -v label="$label" '
    FILENAME == ARGV[1] { count[$1]++; next }
    FILENAME == ARGV[2] { count[$1]++; next }
    { key = (count[$1] == 2 ? "Shared" : label)
      notes[key] = notes[key] "- " substr($0,42) "\n" }
    END {
        if (notes["Shared"]) print "Shared\n" notes["Shared"]
        if (notes[label]) print label "\n" notes[label]
    }
' "$tmp/Mac" "$tmp/Omarchy" "$tmp/selected"
