#!/bin/bash
# Reruns the Cohere Transcribe 2 measurements (docs/research/cohere-transcribe.md).
#
#   research/asr-cohere/run.sh [provider ...]
#
# Each provider runs in its own process, so its peak memory is its own: the 65 eval clips
# (synthetic, holdout, prose; macOS `say`), 5 timed runs each after a warm-up, then the
# noise clips once, then the transcripts replayed with names around. JSON goes to .build/cohere-runs/; summarize.py turns it into tables.
# Needs: python3 -I research/asr-cohere/fetch.py <builds>, and for py: providers the venv
# in Tools/speech-bench/python (see its requirements.txt). Never opens the microphone.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=.build/cohere-runs
mkdir -p "$out"
providers=("$@")
if [ ${#providers[@]} -eq 0 ]; then
    providers=(
        parakeet
        cohere-nano-clean cohere-nano-verbatim cohere-nano-clean-auto
        cohere-2b-clean cohere-2b-verbatim
        py:cohere-mlx-nano-clean py:cohere-mlx-2b-clean
        py:cohere-hf-nano-clean py:cohere-hf-2b-clean
    )
fi
python3 -I research/asr-cohere/noise.py
for provider in "${providers[@]}"; do
    name=${provider#py:}
    echo "=== $provider"
    just speech-bench --providers "$provider" --runs "${RUNS:-5}" --json "$out/$name.json" | tail -4
    just speech-bench --providers "$provider" --runs 1 --set research/asr-cohere/noise/noise.json \
        --json "$out/$name.noise.json" | tail -3
done
# Every run's transcripts again, with the scoreboard's names around (ADR 0019).
mkdir -p "$out/names"
for provider in "${providers[@]}"; do
    name=${provider#py:}
    just speech-bench --providers "replay:$out/$name.json" --runs 1 --names --json "$out/names/$name.json" | tail -1
done
# Fast speech: `say` at 280 and 350 wpm, and 1.3x / 1.5x time-stretched, with names around.
python3 -I research/asr-cohere/fast.py
fast=()
for set in research/asr-cohere/fast/*.json; do fast+=(--set "$set"); done
mkdir -p "$out/fast"
for provider in "${providers[@]}"; do
    name=${provider#py:}
    just speech-bench --providers "$provider" --runs 1 --names "${fast[@]}" --json "$out/fast/$name.json" | tail -1
done
python3 -I research/asr-cohere/summarize.py "$out"
python3 -I research/asr-cohere/summarize.py "$out/names"
python3 -I research/asr-cohere/summarize.py --fast "$out/fast"
