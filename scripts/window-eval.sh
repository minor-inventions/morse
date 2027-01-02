#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $(uname) == Darwin ]]; then
    scripts/core.sh build
    pins=$(just --evaluate spm)
    (cd Packages/MorseKit && swift build "$pins" -c release --product morse-eval)
    bin=$(cd Packages/MorseKit && swift build "$pins" -c release --show-bin-path)
else
    Omarchy/build.sh
    bin=$PWD/Omarchy/.build/out
    export MORSE_HOME=$PWD/Packages/MorseKit/Sources/MorseDictation/Resources
    export MORSE_MODEL=$HOME/.local/share/morse/cohere-nano.gguf
    export MORSE_CLEANUP=off XDG_CONFIG_HOME=/nonexistent LD_LIBRARY_PATH=$bin/lib
fi
uv run --quiet --script scripts/window_eval.py --bin "$bin" --model "${1:-cohere-nano}"
