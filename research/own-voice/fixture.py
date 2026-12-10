"""Writes the recorded clips `EchoCancellerTests` runs on (ADR 0044).

    ~/morse/.build/own-voice/venv/bin/python -I research/own-voice/fixture.py

Needs the bench's rendered Kokoro answers and LibriSpeech clips (`bench.py clips`). Writes
16 kHz mono 16-bit WAVs to Packages/MorseKit/Tests/MorseKitTests/Resources/Echo, which git
ignores (audio never goes in the repo); `echo.json` is committed. The test runs where the
clips and the model are on the Mac, and is skipped elsewhere:

- `reference.wav`: what Morse played, one Kokoro answer (Apache-2.0 model).
- `mic.wav`: its echo through monitor speakers on their own clock, 40 ms late, in a room
  (a made-up 0.4 s reverb, so no recorded room's licence applies), louder than the user,
  plus room noise; from 4.0 s a LibriSpeech test-clean reader (CC BY 4.0, speaker 1089)
  cuts in for about 2 s.
- `echo.json`: when the reader starts and stops, for the test.
"""
import importlib.util
import json
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import fftconvolve

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("bench", HERE / "bench.py")
bench = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bench)

OUT = HERE.parent.parent / "Packages/MorseKit/Tests/MorseKitTests/Resources/Echo"
RATE = bench.RATE
LENGTH = 9.0
USER_AT = 4.0
# Louder than the user at the mic: the hard case on speakers, with no canceller before it.
ECHO_RMS = 0.15


def room(seed=3, rt60=0.4):
    rng = np.random.default_rng(seed)
    n = int(rt60 * RATE)
    t = np.arange(n) / RATE
    h = rng.standard_normal(n) * np.exp(-6.9 * t / rt60) * 0.25
    h[0] = 1.0
    return h / np.sqrt(np.sum(h**2))


def main():
    answer = bench.read(bench.morse_clip(bench.ANSWERS[0], "kokoro"))
    user = bench.read(bench.DATA / "libri" / "1089-134686-0001.wav")[: int(2.2 * RATE)]
    total = int(LENGTH * RATE)
    ref = np.zeros(total)
    ref[int(0.5 * RATE) : int(0.5 * RATE) + len(answer)] = answer[: total - int(0.5 * RATE)]
    h = room()
    played = bench.monitor(bench.drift(ref, 60.0, 0.04))
    echo = fftconvolve(played, h)[:total]
    echo *= ECHO_RMS / bench.rms(echo[echo != 0])
    mic = echo + bench.noise(total, 11)
    hu = h * 0.3
    hu[0] = 1.0
    u = fftconvolve(user, hu)[: len(user)]
    u *= bench.USER_RMS / bench.rms(u[np.abs(u) > 0.1 * np.max(np.abs(u))])
    start = int(USER_AT * RATE)
    mic[start : start + len(u)] += u
    loud = np.nonzero(np.abs(u) > bench.QUIET)[0]
    peak = max(np.max(np.abs(mic)), np.max(np.abs(ref)))
    scale = 0.95 / peak if peak > 0.95 else 1.0
    OUT.mkdir(parents=True, exist_ok=True)
    sf.write(OUT / "mic.wav", (mic * scale).astype(np.float32), RATE, subtype="PCM_16")
    sf.write(OUT / "reference.wav", (ref * scale).astype(np.float32), RATE, subtype="PCM_16")
    info = {
        "userStarts": round(USER_AT + loud[0] / RATE, 3),
        "userEnds": round(USER_AT + len(u) / RATE, 3),
        "answerStarts": 0.5,
        "answerEnds": round(min(LENGTH, 0.5 + len(answer) / RATE), 3),
    }
    (OUT / "echo.json").write_text(json.dumps(info, indent=1) + "\n")
    print(info)


main()
