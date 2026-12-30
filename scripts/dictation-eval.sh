#!/usr/bin/env bash
# `just dictation-eval`: see the justfile.
set -euo pipefail
cd "$(dirname "$0")/.."
results=.build/dictation-eval/$(date +%Y%m%d-%H%M%S)
if [[ $(uname) == Darwin ]]; then
    cache=$HOME/Library/Caches/morse-dictation-eval
    [[ $# -gt 0 ]] || set -- default
    scripts/core.sh build
    read -ra pins < <(just --evaluate spm)
    (cd Packages/MorseKit && swift build "${pins[@]}" -c release --product morse-eval)
    tool=$(cd Packages/MorseKit && swift build "${pins[@]}" -c release --show-bin-path)/morse-eval
else
    cache=${XDG_CACHE_HOME:-$HOME/.cache}/morse-dictation-eval
    home=$HOME/.local/share/morse built=$PWD/Omarchy/.build/out
    [[ -x $built/morse ]] || Omarchy/build.sh
    [[ $# -gt 0 ]] || set -- "$home/parakeet-unified-en.gguf"
    # Without the user's own words, so everyone's score is the same.
    export MORSE_HOME=$home XDG_CONFIG_HOME=/nonexistent LD_LIBRARY_PATH=$built/lib
fi
score=(uv run --quiet --script scripts/dictation_eval.py --cache "$cache")
"${score[@]}" prepare
mkdir -p "$results"
files=()
for model in "$@"; do
    if [[ $model == *.json ]]; then
        files+=("$model")
        continue
    fi
    name=$(basename "$model" .gguf)
    if [[ $(uname) == Darwin ]]; then
        [[ $model == default ]] && pick="" || pick="--model $model"
        "${score[@]}" run --name "$name" --out "$results/$name.json" --tool "$tool $pick --write-down"
    else
        MORSE_MODEL=$model "${score[@]}" run --name "$name" --out "$results/$name.json" --tool "$built/morse --write-down"
    fi
    files+=("$results/$name.json")
done
"${score[@]}" score "${files[@]}" | tee "$results/report.md"
