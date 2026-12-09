"""Build the wake-word test set from macOS `say` voices. No microphone, nothing recorded.

    research/wake-word/.venv/bin/python -I research/wake-word/make_testset.py

Writes 16 kHz mono WAVs and a manifest.json under research/wake-word/.data/testset/
(gitignored: audio never goes in the repo).

- pos_hey / pos_morse: "Hey Morse" and "Morse", alone, with 1 s of lead-in and 2 s after.
- near: near-misses ("Morse code", "more", "horse", "hey Mars", "of course", ...).
- Voices are split in two: TEST voices make every scored clip; TRAIN voices are only
  for detectors that must be trained on the phrase (the openWakeWord head), so no
  detector is scored on a voice it was trained on.
- Noise: clean, pink noise at 20 dB and 5 dB SNR, and babble (four TRAIN voices reading
  prose at once) at 10 dB SNR.
"""

import json
import random
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf

RATE = 16000
HERE = Path(__file__).resolve().parent
OUT = HERE / ".data" / "testset"
REPO = HERE.parent.parent

TEST_VOICES = [
    "Samantha", "Daniel", "Karen", "Moira", "Rishi", "Tessa", "Fred",
    "Eddy (English (US))", "Flo (English (UK))", "Reed (English (US))",
    "Sandy (English (UK))", "Shelley (English (US))", "Grandpa (English (UK))",
]
TRAIN_VOICES = [
    "Albert", "Aman", "Kathy", "Ralph", "Tara",
    "Eddy (English (UK))", "Flo (English (US))", "Reed (English (UK))",
    "Sandy (English (US))", "Shelley (English (UK))", "Grandma (English (US))",
    "Grandma (English (UK))", "Grandpa (English (US))", "Rocko (English (US))",
    "Rocko (English (UK))",
]
RATES = [150, 185, 230]  # words per minute; `say` defaults to ~175-185
CONDITIONS = [("clean", None, None), ("pink", 20, None), ("pink", 5, None), ("babble", 10, None)]

NEAR_MISSES = [
    "Morse code", "I learned Morse code as a kid", "more", "I want more of that",
    "horse", "hey horse", "hey Mars", "of course", "hey Morris", "Norse", "remorse",
    "hey moss", "hey nurse", "hey boss", "mouse", "hey, more", "it's worse",
    "hey Maurice", "the force", "hey Moe's",
]


def say(text: str, voice: str, rate: int) -> np.ndarray:
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "x.wav"
        subprocess.run(
            ["say", "-v", voice, "-r", str(rate), "-o", str(path), "--data-format=LEI16@16000", text],
            check=True,
        )
        audio, sr = sf.read(path, dtype="float32")
    assert sr == RATE
    return audio if audio.ndim == 1 else audio.mean(axis=1)


def trim(audio: np.ndarray) -> np.ndarray:
    """Cut `say`'s own leading and trailing silence, so phrase start and end are known."""
    frame = 160  # 10 ms
    energy = np.array([np.sqrt(np.mean(audio[i : i + frame] ** 2)) for i in range(0, len(audio) - frame, frame)])
    loud = np.nonzero(energy > max(energy.max() * 0.02, 1e-4))[0]
    if len(loud) == 0:
        return audio
    return audio[loud[0] * frame : (loud[-1] + 1) * frame]


def pink(n: int, rng: np.random.Generator) -> np.ndarray:
    white = rng.standard_normal(n)
    spectrum = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n)
    freqs[0] = freqs[1]
    noise = np.fft.irfft(spectrum / np.sqrt(freqs), n)
    return (noise / np.std(noise)).astype(np.float32)


def mix(speech: np.ndarray, noise: np.ndarray, snr_db: float) -> np.ndarray:
    loud = speech[np.abs(speech) > 1e-4]
    speech_power = np.mean(loud**2) if len(loud) else 1e-8
    noise_power = np.mean(noise**2)
    noise = noise * np.sqrt(speech_power / (noise_power * 10 ** (snr_db / 10)))
    out = speech + noise
    peak = np.max(np.abs(out))
    return out / peak * 0.9 if peak > 0.9 else out


def main() -> None:
    if "--jarvis" in sys.argv:
        return jarvis()
    rng = np.random.default_rng(7)
    random.seed(7)
    OUT.mkdir(parents=True, exist_ok=True)
    prose = [p["say"] for p in json.loads((REPO / "evals" / "prose.json").read_text())["prompts"]]

    print("babble noise from TRAIN voices…", file=sys.stderr)
    tracks = []
    for i, voice in enumerate(TRAIN_VOICES[:4]):
        lines = " ".join(random.sample(prose, 6))
        tracks.append(trim(say(lines, voice, 185)))
    length = min(len(t) for t in tracks)
    babble = np.sum([t[:length] for t in tracks], axis=0).astype(np.float32)
    sf.write(OUT / "babble.wav", babble, RATE)

    manifest = []

    def clip(kind: str, text: str, voice: str, rate: int, noise: str, snr, split: str) -> None:
        speech = trim(say(text, voice, rate))
        lead, tail = RATE, 2 * RATE
        audio = np.concatenate([np.zeros(lead, np.float32), speech, np.zeros(tail, np.float32)])
        if noise == "pink":
            audio = mix(audio, pink(len(audio), rng), snr)
        elif noise == "babble":
            start = rng.integers(0, len(babble) - len(audio))
            audio = mix(audio, babble[start : start + len(audio)], snr)
        name = f"{kind}-{len(manifest):05d}.wav"
        (OUT / kind).mkdir(exist_ok=True)
        sf.write(OUT / kind / name, audio.astype(np.float32), RATE, subtype="PCM_16")
        manifest.append({
            "file": f"{kind}/{name}", "kind": kind, "text": text, "voice": voice, "rate": rate,
            "noise": noise, "snr": snr, "split": split,
            "phraseStart": lead / RATE, "phraseEnd": (lead + len(speech)) / RATE, "seconds": len(audio) / RATE,
        })

    for split, voices in (("test", TEST_VOICES), ("train", TRAIN_VOICES)):
        print(f"{split} positives…", file=sys.stderr)
        for voice in voices:
            for rate in RATES:
                for noise, snr, _ in CONDITIONS:
                    clip("pos_hey", "Hey Morse", voice, rate, noise, snr, split)
                    clip("pos_morse", "Morse", voice, rate, noise, snr, split)
        print(f"{split} near-misses…", file=sys.stderr)
        for voice in voices:
            for text in NEAR_MISSES:
                for noise, snr in (("clean", None), ("babble", 10)):
                    clip("near", text, voice, 185, noise, snr, split)

    # Quiet-room noise for idle CPU: 10 minutes of low pink noise (about -50 dBFS).
    sf.write(OUT / "idle-room.wav", (pink(600 * RATE, rng) * 0.003).astype(np.float32), RATE, subtype="PCM_16")
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=1))
    counts = {}
    for m in manifest:
        counts[(m["split"], m["kind"])] = counts.get((m["split"], m["kind"]), 0) + 1
    print(counts, file=sys.stderr)


def jarvis() -> None:
    """Adds pos_jarvis: "Hey Jarvis" in the TEST voices and conditions. openWakeWord and LiveKit
    both ship a fully trained "hey Jarvis" model, so these clips show what a detector trained
    with its project's own recipe does on the same voices and noise."""
    rng = np.random.default_rng(11)
    manifest = json.loads((OUT / "manifest.json").read_text())
    manifest = [m for m in manifest if m["kind"] != "pos_jarvis"]
    babble, _ = sf.read(OUT / "babble.wav", dtype="float32")
    (OUT / "pos_jarvis").mkdir(exist_ok=True)
    n = 0
    for voice in TEST_VOICES:
        for rate in RATES:
            for noise, snr, _ in CONDITIONS:
                speech = trim(say("Hey Jarvis", voice, rate))
                audio = np.concatenate([np.zeros(RATE, np.float32), speech, np.zeros(2 * RATE, np.float32)])
                if noise == "pink":
                    audio = mix(audio, pink(len(audio), rng), snr)
                elif noise == "babble":
                    start = rng.integers(0, len(babble) - len(audio))
                    audio = mix(audio, babble[start : start + len(audio)], snr)
                name = f"pos_jarvis/pos_jarvis-{n:05d}.wav"
                n += 1
                sf.write(OUT / name, audio.astype(np.float32), RATE, subtype="PCM_16")
                manifest.append({
                    "file": name, "kind": "pos_jarvis", "text": "Hey Jarvis", "voice": voice, "rate": rate,
                    "noise": noise, "snr": snr, "split": "test", "phraseStart": 1.0,
                    "phraseEnd": 1.0 + len(speech) / RATE, "seconds": len(audio) / RATE,
                })
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=1))
    print(f"{n} jarvis clips", file=sys.stderr)


if __name__ == "__main__":
    main()
