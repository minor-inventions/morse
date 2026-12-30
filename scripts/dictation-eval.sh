#!/usr/bin/env bash
# `just dictation-eval`: see the justfile.
set -euo pipefail
cd "$(dirname "$0")/.."
results=.build/dictation-eval/$(date +%Y%m%d-%H%M%S)
if [[ $(uname) == Darwin ]]; then
    cache=$HOME/Library/Caches/morse-dictation-eval
    [[ $# -gt 0 ]] || set -- default
    scripts/core.sh build
    pins=$(just --evaluate spm)
    (cd Packages/MorseKit && swift build "$pins" -c release --product morse-eval)
    tool=$(cd Packages/MorseKit && swift build "$pins" -c release --show-bin-path)/morse-eval
else
    cache=${XDG_CACHE_HOME:-$HOME/.cache}/morse-dictation-eval
    home=$HOME/.local/share/morse built=$PWD/Omarchy/.build/out
    Omarchy/build.sh
    [[ $# -gt 0 ]] || set -- "$home/parakeet-unified-en.gguf"
    # The repo's word lists and not the user's own, so everyone's score is the same.
    export MORSE_HOME=$PWD/Packages/MorseKit/Sources/MorseDictation/Resources XDG_CONFIG_HOME=/nonexistent LD_LIBRARY_PATH=$built/lib
fi
score=(uv run --quiet --script scripts/dictation_eval.py --cache "$cache")
"${score[@]}" prepare
mkdir -p "$results"
files=() number=0
for model in "$@"; do
    if [[ $model == *.json ]]; then
        files+=("$model")
        continue
    fi
    name=$(basename "$model" .gguf) number=$((number + 1))
    out=$results/$number-$name.json
    if [[ $(uname) == Darwin ]]; then
        [[ $model == default ]] && pick="" || pick="--model $model"
        "${score[@]}" run --name "$name" --out "$out" --tool "$(printf %q "$tool") $pick --write-down"
    else
        MORSE_MODEL=$model "${score[@]}" run --name "$name" --out "$out" --tool "$(printf %q "$built/morse") --write-down"
    fi
    files+=("$out")
done
"${score[@]}" score "${files[@]}" | tee "$results/report.md"
