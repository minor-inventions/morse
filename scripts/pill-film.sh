#!/usr/bin/env bash
# pill-film.sh <folder>: stitch the frames `just snapshots <folder> MORSE_SNAPSHOT_FILM=only`
# grabbed (App/PillFilm.swift) into one MP4 and one GIF per scene, the pill over a plain
# backdrop, cropped to the middle of its panel. Needs ffmpeg (brew install ffmpeg).
set -euo pipefail
folder=${1:?usage: pill-film.sh <folder>}
film="$folder/film"
[[ -d $film ]] || { echo "pill-film: no $film; run just snapshots $folder MORSE_SNAPSHOT_FILM=only first" >&2; exit 1; }
command -v ffmpeg >/dev/null || { echo "pill-film: needs ffmpeg" >&2; exit 1; }
for scene in "$film"/*/; do
    name=$(basename "$scene")
    [[ -f "$scene/frames.txt" ]] || continue
    # Normalize both 1× and Retina panels before cropping to the pill at the bottom.
    scene_crop="crop=1000:144:20:ih-144"
    if [[ $name == chat || $name == chat-reduced ]]; then scene_crop=null; fi
    ffmpeg -loglevel error -y -f concat -safe 0 -i "$scene/frames.txt" -f lavfi -i "color=c=0x6b7785:s=1040x1000:r=60" \
        -filter_complex "[0:v]scale=1040:-1[panel];[1:v][panel]overlay=y=H-h:shortest=1:format=auto,fps=60,$scene_crop,format=yuv420p" \
        -c:v libx264 -crf 16 -preset slow -movflags +faststart "$folder/$name.mp4"
    ffmpeg -loglevel error -y -i "$folder/$name.mp4" \
        -filter_complex "fps=50,scale=500:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none" \
        "$folder/$name.gif"
    echo "pill-film: $folder/$name.gif"
done
