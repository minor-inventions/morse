"""Phonon 31m (Gradium, Apache-2.0) through its maker's own runtime, `ptts` (Rust, no PyTorch),
measured the way bench_tts.py measures the mlx-audio voices, with the same sentences.

Its own venv, outside the repo (ptts 0.7.1, the newest release more than two weeks old):

    python3.12 -m venv .build/speech-landscape/ptts-venv
    .build/speech-landscape/ptts-venv/bin/pip install ptts==0.7.1 soundfile==0.14.0
    HF_HOME=.build/speech-bench/huggingface \
      .build/speech-landscape/ptts-venv/bin/python -I research/speech-landscape/bench_phonon.py

Runs on the CPU (ptts has no GPU path on macOS). Prints one JSON line; WAVs go to
.build/speech-landscape/tts/phonon-31m/ for intelligibility.py.
"""

import json
import resource
import sys
import time
from pathlib import Path

import numpy as np
import soundfile

SENTENCES = [
    "Your build failed because the settings view still imports the old audio module.",
    "Open the file on the left, and delete line forty two.",
    "That button saves the draft, and the one next to it sends it.",
    "The test runs in about three seconds, so you can try it again right away.",
    "I'd rename the function to load profile, since that's what it does now.",
    "It's a quarter past nine in London, and it's raining.",
]
MODEL = "hf://gradium/phonon-31m-en@0a1604157a6c659480e779361a61f809451d0d49"


def now():
    return time.perf_counter()


def main():
    import ptts

    runs = int(sys.argv[sys.argv.index("--runs") + 1]) if "--runs" in sys.argv else 3
    out = Path(".build/speech-landscape/tts/phonon-31m")
    out.mkdir(parents=True, exist_ok=True)

    started = now()
    tts = ptts.TTS(MODEL, lang="en")
    load_s = now() - started
    rate = tts.sample_rate

    def render(text):
        begun = now()
        first = None
        chunks = []
        with tts.stream(text) as audio:
            for chunk in audio:
                if first is None:
                    first = now() - begun
                chunks.append(np.asarray(chunk, dtype=np.float32).reshape(-1))
        return first, now() - begun, np.concatenate(chunks)

    render(SENTENCES[0])  # warm-up
    firsts, totals, lengths, rtfs = [], [], [], []
    for run in range(runs):
        first, total, audio = render(SENTENCES[0])
        firsts.append(first)
        totals.append(total)
        lengths.append(len(audio) / rate)
        spent = spoken = 0.0
        for index, sentence in enumerate(SENTENCES):
            begun = now()
            clip = np.asarray(tts.synth(sentence), dtype=np.float32).reshape(-1)
            spent += now() - begun
            spoken += len(clip) / rate
            if run == 0:
                soundfile.write(out / f"{index}.wav", clip, rate)
        rtfs.append(spent / spoken)

    def median(values):
        return sorted(values)[len(values) // 2]

    print(json.dumps({
        "model": "phonon-31m",
        "repo": MODEL,
        "licence": "Apache-2.0",
        "streamed": True,
        "voices": len(tts.voices),
        "sample_rate": rate,
        "load_s": round(load_s, 1),
        "first_audio_ms": round(median(firsts) * 1000),
        "render_ms": round(median(totals) * 1000),
        "audio_s": round(median(lengths), 2),
        "rtf": round(median(rtfs), 3),
        "rss_mb": round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1e6),
        "wavs": str(out),
    }), flush=True)


if __name__ == "__main__":
    main()
