#!/usr/bin/env bash
# pill-film.sh <folder>: stitch the frames `just snapshots <folder> MORSE_SNAPSHOT_FILM=only`
# grabbed (App/PillFilm.swift) into one MP4 and one GIF per scene, the pill over a plain
# backdrop, cropped around the bottom of its panel. Needs ffmpeg (brew install ffmpeg).
set -euo pipefail
folder=${1:?usage: pill-film.sh <folder>}
film="$folder/film"
[[ -d $film ]] || { echo "pill-film: no $film; run just snapshots $folder MORSE_SNAPSHOT_FILM=only first" >&2; exit 1; }
command -v ffmpeg >/dev/null || { echo "pill-film: needs ffmpeg" >&2; exit 1; }
# Normalize to 2×. Only chat needs the extra 64 pt of shadow below the content.
for scene in "$film"/*/; do
    name=$(basename "$scene")
    [[ -f "$scene/frames.txt" ]] || continue
    size=1000x144
    crop="crop=1000:144:20:856"
    if [[ $name == chat || $name == chat-reduced ]]; then
        size=1040x1128
        crop=null
        # Check every original frame before compositing or changing frame rate.
        # An all-zero alpha plane means both the pill and the card disappeared.
        gaps=$(ffmpeg -v error -xerror -f concat -safe 0 -i "$scene/frames.txt" \
            -vf "setpts=N,alphaextract,blackframe=amount=100:threshold=1,metadata=print:key=lavfi.blackframe.pblack:file=-" \
            -f null -)
        if [[ -n $gaps ]]; then
            echo "pill-film: $name has fully transparent frames" >&2
            echo "$gaps" >&2
            exit 1
        fi
    fi
    backdrop="color=c=0x6b7785:s=${size}:r=60"
    ffmpeg -loglevel error -y -f concat -safe 0 -i "$scene/frames.txt" -f lavfi -i "$backdrop" \
        -filter_complex "[0:v]scale=1040:-1,${crop}[panel];[1:v][panel]overlay=shortest=1:format=auto,fps=60,format=yuv420p" \
        -c:v libx264 -crf 16 -preset slow -movflags +faststart "$folder/$name.mp4"
    ffmpeg -loglevel error -y -i "$folder/$name.mp4" \
        -filter_complex "fps=50,scale=500:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none" \
        "$folder/$name.gif"
    echo "pill-film: $folder/$name.gif"
done
