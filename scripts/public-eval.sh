#!/usr/bin/env bash
# Public reference sets only. Keep raw responses out of the report.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/public-eval
out=$(mktemp -d ".build/public-eval/$(date +%Y%m%d-%H%M%S)-XXXXXX")
if [[ $(uname) == Darwin ]]; then
    scripts/core.sh build
    pins=$(just --evaluate spm)
    for product in morse-eval morse-meetings; do
        (cd Packages/MorseKit && swift build "$pins" -c release --product "$product")
    done
    bin=$(cd Packages/MorseKit && swift build "$pins" -c release --show-bin-path)
    search=$out/morse-command
    trap 'rm -f "$search"' EXIT
    scripts/build-command.sh "$search"
else
    Omarchy/build.sh
    bin=$PWD/Omarchy/.build/out
    search=$bin/morse-command
    export MORSE_HOME=$PWD/Packages/MorseKit/Sources/MorseDictation/Resources
    export MORSE_MODEL=$HOME/.local/share/morse/cohere-nano.gguf
    export MORSE_CLEANUP=off XDG_CONFIG_HOME=/nonexistent LD_LIBRARY_PATH=$bin/lib
fi
echo "Public report: $out/report.md"
uv run --quiet --script scripts/public_eval.py --bin "$bin" --search "$search" --baselines .build/public-eval --report "$out/report.md" --model "${1:-cohere-nano}"
