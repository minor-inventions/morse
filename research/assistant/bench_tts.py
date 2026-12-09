"""Open-weight TTS on this Mac through mlx-audio: time to first audio and real-time factor.

Throwaway research script for docs/research/assistant.md. Renders to memory only:
nothing is played, nothing is saved.

    python -I bench_tts.py <model-repo> [voice] [--runs 3]
"""

import json
import sys
import time

from mlx_audio.tts.utils import load_model

model_id = sys.argv[1]
voice = sys.argv[2] if len(sys.argv) > 2 and not sys.argv[2].startswith("--") else None
runs = int(sys.argv[sys.argv.index("--runs") + 1]) if "--runs" in sys.argv else 3

# The first sentence is what would play first; the rest follows while it plays.
first_sentence = "A large language model reads your words as tokens, and predicts the next token, one at a time."
paragraph = first_sentence + " It learned which tokens follow which from a huge amount of text."

t = time.perf_counter()
model = load_model(model_id)
load_s = time.perf_counter() - t
sr = getattr(model, "sample_rate", 24000)


def render(text):
    kwargs = {"text": text}
    if voice:
        kwargs["voice"] = voice
    start = time.perf_counter()
    first = None
    samples = 0
    for result in model.generate(**kwargs):
        if first is None:
            first = time.perf_counter() - start
        samples += result.audio.shape[-1]
    total = time.perf_counter() - start
    return first, total, samples / sr


rows = []
for i in range(runs + 1):  # the first run warms up
    first, total, audio = render(first_sentence)
    _, ptotal, paudio = render(paragraph)
    if i:
        rows.append((first, total, audio, ptotal, paudio))
mid = sorted(rows)[len(rows) // 2]
print(
    json.dumps(
        {
            "model": model_id,
            "voice": voice,
            "load_s": round(load_s, 1),
            "first_sentence_first_audio_ms": round(mid[0] * 1000),
            "first_sentence_render_ms": round(mid[1] * 1000),
            "first_sentence_audio_s": round(mid[2], 2),
            "paragraph_rtf": round(mid[3] / mid[4], 3),
        }
    )
)
