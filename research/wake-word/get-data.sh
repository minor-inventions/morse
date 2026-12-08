#!/usr/bin/env bash
# Downloads what the wake-word measurements need, into research/wake-word/.data/ (gitignored),
# and sets up the Python venv. Official sources only:
#   - LibriSpeech test-clean and dev-clean (CC BY 4.0) from OpenSLR's EU mirror (openslr.org/12
#     lists it; the main host was slow on 2026-12-08)
#   - sherpa-onnx's English keyword-spotting model from k2-fsa's GitHub releases
#   - LiveKit WakeWord's released "hey jarvis" model from livekit/livekit-wakeword's GitHub releases
#   - openWakeWord's models, which its own download_models() fetches from its GitHub releases
# About 1 GB in all. No microphone, no keys, no accounts.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .data/librispeech .data/models/livekit

[ -d .venv ] || python3 -m venv .venv
.venv/bin/pip install -q -r requirements.txt
.venv/bin/python -I -c "import openwakeword.utils as u; u.download_models()"

for split in test-clean dev-clean; do
    if [ ! -d ".data/librispeech/LibriSpeech/$split" ]; then
        curl -fSL "https://openslr.elda.org/resources/12/$split.tar.gz" | tar xz -C .data/librispeech
    fi
done

kws=sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01
if [ ! -d ".data/models/$kws" ]; then
    curl -fSL "https://github.com/k2-fsa/sherpa-onnx/releases/download/kws-models/$kws.tar.bz2" | tar xj -C .data/models
fi
for asset in hey_jarvis.onnx NOTICE; do
    [ -f ".data/models/livekit/$asset" ] ||
        curl -fsSL -o ".data/models/livekit/$asset" "https://github.com/livekit/livekit-wakeword/releases/download/v2.1.4/$asset"
done
echo "data ready"
