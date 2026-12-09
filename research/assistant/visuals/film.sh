#!/usr/bin/env bash
# film.sh <folder> [scene]: films each scene in answers/scenes.json offscreen, then an MP4 and
# a GIF per scene, and one side-by-side MP4 per question. No window, no permission. Needs ffmpeg.
set -euo pipefail
folder=${1:?usage: film.sh <folder> [scene]}
cd "$(dirname "$0")"
./build.sh
mkdir -p "$folder"
folder=$(cd "$folder" && pwd)
.build/visuals film answers/scenes.json "$folder" ${2:-}
for scene in "$folder"/film/*/; do
    name=$(basename "$scene")
    ffmpeg -loglevel error -y -framerate 30 -i "$scene/frame-%05d.png" \
        -vf "format=yuv420p" -c:v libx264 -crf 18 -preset slow -movflags +faststart "$folder/$name.mp4"
    ffmpeg -loglevel error -y -i "$folder/$name.mp4" \
        -filter_complex "fps=20,scale=640:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none" \
        "$folder/$name.gif"
    echo "film: $folder/$name.gif"
done
# The three approaches to one question side by side, each padded to the longest.
for q in llm databases space; do
    [ -f "$folder/board-$q.mp4" ] && [ -f "$folder/mermaid-$q.mp4" ] && [ -f "$folder/svg-$q.mp4" ] || continue
    ffmpeg -loglevel error -y -i "$folder/board-$q.mp4" -i "$folder/mermaid-$q.mp4" -i "$folder/svg-$q.mp4" \
        -filter_complex "[0]tpad=stop=-1:stop_mode=clone,scale=640:-1[a];[1]tpad=stop=-1:stop_mode=clone,scale=640:-1[b];[2]tpad=stop=-1:stop_mode=clone,scale=640:-1[c];[a][b][c]hstack=3,trim=duration=24,format=yuv420p" \
        -c:v libx264 -crf 20 -movflags +faststart "$folder/side-by-side-$q.mp4"
    echo "film: $folder/side-by-side-$q.mp4"
done
