#!/usr/bin/env bash
# marks-film.sh <folder>: films the assistant's marks over a mock window, offscreen
# (Packages/MorseKit/Sources/morse-marks), then stitches each scene into an MP4 and a GIF.
# No app, no window on screen, no Screen Recording permission. Needs ffmpeg.
# `--looks` instead writes the look options as PNGs (docs/design/marks.md); `--stills
# <answers.jsonl>` writes each answer's picture and a contact sheet (ADR 0039).
set -euo pipefail
folder=${1:?usage: marks-film.sh <folder> [--looks | --stills <answers.jsonl>]}
shift
cd "$(git rev-parse --show-toplevel)"
(cd Packages/MorseKit && swift build --force-resolved-versions --product morse-marks >/dev/null)
mkdir -p "$folder"
folder=$(cd "$folder" && pwd)
Packages/MorseKit/.build/debug/morse-marks "$folder" "$@"
[[ " $* " == *" --looks "* || " $* " == *" --stills "* ]] && exit 0
command -v ffmpeg >/dev/null || { echo "marks-film: needs ffmpeg for the videos" >&2; exit 1; }
for scene in "$folder"/film/*/; do
    name=$(basename "$scene")
    ffmpeg -loglevel error -y -framerate 30 -i "$scene/frame-%05d.png" \
        -vf "format=yuv420p" -c:v libx264 -crf 16 -preset slow -movflags +faststart "$folder/$name.mp4"
    ffmpeg -loglevel error -y -i "$folder/$name.mp4" \
        -filter_complex "fps=30,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none" \
        "$folder/$name.gif"
    echo "marks-film: $folder/$name.gif"
done
