"""Writes the non-speech clips for the hallucination check: research/asr-cohere/noise/*.wav
(git ignores audio) and noise.json, a test set whose expected text is empty for every clip.

    python3 -I research/asr-cohere/noise.py

Synthetic, seeded, 3 s each at 16 kHz: digital silence, hiss below and above Morse's
silence gate (Audio.silence, RMS 0.002), mains hum, low rumble, and keyboard-like clicks.
The bench feeds them to each model directly; `raw` in its JSON is what the model wrote.
"""

import json
import math
import random
import struct
from pathlib import Path

RATE = 16000
SECONDS = 3
HERE = Path(__file__).resolve().parent / "noise"


def rms(samples):
    return math.sqrt(sum(x * x for x in samples) / len(samples))


def scaled(samples, target):
    level = rms(samples) or 1
    return [x * target / level for x in samples]


def white(rng):
    return [rng.gauss(0, 1) for _ in range(RATE * SECONDS)]


def rumble(rng):
    out, value = [], 0.0
    for _ in range(RATE * SECONDS):
        value = 0.995 * value + rng.gauss(0, 1)
        out.append(value)
    return out


def hum(rng):
    return [
        sum(math.sin(2 * math.pi * 60 * k * n / RATE) / k for k in (1, 2, 3)) + 0.05 * rng.gauss(0, 1)
        for n in range(RATE * SECONDS)
    ]


def clicks(rng):
    out = [0.002 * rng.gauss(0, 1) for _ in range(RATE * SECONDS)]
    for _ in range(14):
        start = rng.randrange(0, RATE * SECONDS - 800)
        for i in range(800):
            out[start + i] += 0.3 * math.exp(-i / 90) * rng.gauss(0, 1)
    return out


CLIPS = {
    "silence": lambda rng: [0.0] * (RATE * SECONDS),
    "hiss-under-gate": lambda rng: scaled(white(rng), 0.001),
    "hiss": lambda rng: scaled(white(rng), 0.005),
    "hiss-loud": lambda rng: scaled(white(rng), 0.03),
    "hum": lambda rng: scaled(hum(rng), 0.01),
    "rumble": lambda rng: scaled(rumble(rng), 0.01),
    "keyboard": clicks,
}


def write(path, samples):
    data = struct.pack(f"<{len(samples)}f", *samples)
    header = struct.pack(
        "<4sI4s4sIHHIIHH4sI", b"RIFF", 36 + len(data), b"WAVE", b"fmt ", 16, 3, 1, RATE, RATE * 4, 4, 32, b"data", len(data)
    )
    path.write_bytes(header + data)


if __name__ == "__main__":
    HERE.mkdir(exist_ok=True)
    prompts = []
    for index, (name, make) in enumerate(CLIPS.items()):
        write(HERE / f"{name}.wav", make(random.Random(index)))
        prompts.append({"id": name, "audio": f"{name}.wav", "expected": "", "codeWords": []})
    (HERE / "noise.json").write_text(json.dumps({"name": "noise", "voices": [], "prompts": prompts}, indent=2) + "\n")
    print(f"{len(prompts)} clips in {HERE}")
