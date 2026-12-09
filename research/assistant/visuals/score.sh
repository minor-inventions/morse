#!/usr/bin/env bash
# score.sh <answers.jsonl>: renders and scores every answer into results/<name>/ (summary.md,
# scores.json, one picture per answer) and tiles the pictures into one sheet per approach.
# LENIENT=0 scores without the parser's two forgiving rules. Needs ffmpeg for the sheets.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
input=$1
out=${OUT:-results/$(basename "$input" .jsonl)$([ "${LENIENT:-1}" = 0 ] && echo -strict || true)}
mkdir -p "$out"
.build/visuals score "$input" "$out" > "$out/summary.md"
sed -n '/^| |/,$p' "$out/summary.md"
for a in board mermaid svg; do
    n=$(ls "$out"/pictures/$a-*.png 2>/dev/null | wc -l | tr -d ' ')
    [ "$n" -gt 0 ] || continue
    ffmpeg -loglevel error -y -pattern_type glob -i "$out/pictures/$a-*.png" \
        -vf "scale=720:-1,tile=5x$(( (n + 4) / 5 )):padding=8:color=0x6b7885" -frames:v 1 "$out/sheet-$a.png"
done
