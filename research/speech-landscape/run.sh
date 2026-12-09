#!/bin/bash
# Reruns the local measurements in docs/research/speech-landscape.md. Never opens the
# microphone, never calls a paid API, needs no key.
#
#   research/speech-landscape/run.sh stt [provider ...]   speech-to-text on Morse's eval clips
#   research/speech-landscape/run.sh tts [model ...]      the open voices, then intelligibility
#
# Speech-to-text: each provider through `just speech-bench` in its own process (the 65 clips
# of synthetic, holdout and prose, `say` voices, 5 timed runs after a warm-up), then the
# transcripts replayed with the scoreboard's names around. JSON goes to
# .build/speech-landscape/stt/; research/asr-cohere/summarize.py turns it into the tables.
# `fa-*` are FluidAudio's Parakeet-family models (Core ML), `py:mlx-*` the mlx-audio ones
# (Python; the venv in Tools/speech-bench/python, see its requirements.txt).
#
# Voices: research/speech-landscape/bench_tts.py per model (mlx-audio, same venv),
# bench_phonon.py for Phonon 31m (its own venv, see the script), then intelligibility.py.
set -euo pipefail
cd "$(dirname "$0")/../.."
export HF_HOME="$PWD/.build/speech-bench/huggingface"
what=${1:-stt}
shift || true

if [ "$what" = stt ]; then
    out=.build/speech-landscape/stt
    mkdir -p "$out/names"
    providers=("$@")
    if [ ${#providers[@]} -eq 0 ]; then
        providers=(
            parakeet parakeet-plain fa-v2 fa-v3 fa-ultra fa-phonon25
            py:mlx-qwen3-asr-0.6b py:mlx-qwen3-asr-1.7b py:mlx-granite-1b
        )
    fi
    for provider in "${providers[@]}"; do
        name=${provider#py:}
        echo "=== $provider"
        just speech-bench --providers "$provider" --runs "${RUNS:-5}" --json "$out/$name.json" | tail -4
        just speech-bench --providers "replay:$out/$name.json" --runs 1 --names --json "$out/names/$name.json" | tail -1
    done
    python3 -I research/asr-cohere/summarize.py "$out"
else
    models=("$@")
    if [ ${#models[@]} -eq 0 ]; then
        models=(pocket-tts soprano chatterbox-turbo qwen3-tts-0.6b vibevoice-rt orpheus-3b zonos3-mini)
    fi
    for model in "${models[@]}"; do
        Tools/speech-bench/python/.venv/bin/python -I research/speech-landscape/bench_tts.py "$model" 2>/dev/null | tail -1
    done
    if [ -x .build/speech-landscape/ptts-venv/bin/python ]; then
        .build/speech-landscape/ptts-venv/bin/python -I research/speech-landscape/bench_phonon.py 2>/dev/null | tail -1
        models+=(phonon-31m)
    fi
    Tools/speech-bench/python/.venv/bin/python -I research/speech-landscape/intelligibility.py "${models[@]}" 2>/dev/null
fi
