#!/usr/bin/env python3
"""Barge-in bench: does Morse hear itself while it talks, and does it hear the user?

Prerecorded audio only. No microphone is opened and nothing leaves the Mac. Morse's
answers (`say`, in voices the users don't have) are played through a simulated echo path
(a small laptop speaker with mild distortion, a room's reverb, the room's hum), then
cleaned by an echo canceller, then put to three barge-in detectors:

- `loud`: Morse's own rule for "someone is talking" (`DictationEnd.speaking`: louder than
  `Audio.quiet` or twice the room), held for 300 or 500 ms.
- `gated`: the same, but only where the cleaned mic is at least half as loud as the
  canceller's own estimate of Morse's echo there (an echo-aware VAD; needs a canceller).
- `wake`: the bundled wake word detector (LiveKit WakeWord "hey jarvis", threshold 0.5).

Echo cancellers compared:
- `raw`: none, the mic as it comes.
- `aec`: a linear frequency-domain NLMS canceller (512 ms filter) with a simple talk-over
  guard. Linear only: the distortion is left in.
- `aec+res`: the same plus residual-echo suppression, the way WebRTC's AEC3 and Apple's
  voice processing work. Apple's (`setVoiceProcessingEnabled`) can't run on files, so it
  isn't measured; this stands in for it and is likely worse than it.

Echo levels, as Morse's echo at the mic against the user's own voice there (RMS):
speakers −6 dB (quiet), 0 dB, +6 dB (loud, or a MacBook at high volume), and headphones
(−40 dB leakage, no room).

    MORSE_PY=<venv with numpy scipy soundfile livekit-wakeword> \
        $MORSE_PY research/multi-turn/bargein.py [quick]

Writes results/bargein.json. Clips are cached in .data/ (not committed).
"""

import json
import os
import subprocess
import sys
import hashlib
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt, fftconvolve

RATE = 16_000
HERE = Path(__file__).resolve().parent
DATA = HERE / ".data"
RESULTS = HERE / "results"
WAKE_DATA = Path(
    os.environ.get(
        "MORSE_WAKE_DATA",
        Path.home() / "morse/.claude/worktrees/wake-word-0c2322/research/wake-word/.data",
    )
)
QUICK = "quick" in sys.argv[1:]
# How hard the speaker distorts at its peaks (tanh drive; 0.8 bends the loudest syllables
# by about 2 dB, 2.0 by about 6 dB). `MORSE_DRIVE` to change it.
DRIVE = float(os.environ.get("MORSE_DRIVE", "0.8"))

# Morse's rules (MorseCore/Audio.swift, MorseWake/DictationEnd.swift, WakeModel.swift).
QUIET = 0.01
SLICE = 1600  # 100 ms
WAKE_THRESHOLD = 0.5

MORSE_VOICES = ["Flo (English (US))", "Reed (English (US))"]
USER_VOICES = ["Samantha", "Daniel", "Karen", "Moira", "Rishi", "Tessa"]

# Answers the way the prompt asks for them: short first sentence, plain spoken sentences.
ANSWERS = [
    "It's a permissions error. The app can't write to that folder, so the export stops. Open the folder's info and give your account read and write access.",
    "Postgres is the safer pick here. It handles many writers at once, and you already run it in production. SQLite is simpler, but it locks the whole file on every write.",
    "A fridge moves heat, it doesn't make cold. A pump squeezes a gas until it's hot, and the coils on the back let that heat out. Then the liquid expands inside and pulls heat out of the food.",
    "Press Export, then pick PDF. The button is at the top right of the window. If it's greyed out, save the document first.",
    "It's three fifteen in the morning in Tokyo. That's seventeen hours ahead of you. Most offices there open in about six hours.",
    "The build fails on a missing package. The log says it can't find the networking module. Run the resolve command again, then build.",
    "This function returns a list of names. It skips anyone without an email address, and it sorts what's left by last name.",
    "The email reads as polite. The first line is a little abrupt, so you could open with a thank you. Everything else is fine to send.",
    "A process has its own memory. A thread shares memory with the other threads in its process. So threads are cheaper to start, but they can step on each other.",
    "Your largest cost this month is storage. It grew by about forty percent since August. Most of it is old backups you could delete.",
    "Large language models predict the next word. They learn from a huge amount of text which words tend to follow which. Asking a question just starts that prediction from your words.",
    "The chart shows revenue by quarter. It dips in the second quarter and then climbs steadily. The last quarter is the highest so far, at twelve and a half million.",
]

# What a user says to cut in. "Hey Jarvis" ones are what the wake detector can catch.
INTERRUPTIONS = [
    "Hey Jarvis, stop.",
    "Hey Jarvis, wait, what about Postgres?",
    "Stop.",
    "Never mind.",
    "Wait, go back to the first part.",
    "No, I meant the other window.",
]
# What a listener says while listening, which shouldn't stop Morse.
BACKCHANNELS = ["Mm-hmm.", "Okay.", "Right.", "Yeah."]

USER_RMS = 0.05
SCENARIOS = {
    "speakers -6 dB": dict(echo_db=-6.0, room=True),
    "speakers 0 dB": dict(echo_db=0.0, room=True),
    "speakers +6 dB": dict(echo_db=6.0, room=True),
    "headphones": dict(echo_db=-40.0, room=False),
}


def say(text: str, voice: str) -> np.ndarray:
    cache = DATA / "say"
    cache.mkdir(parents=True, exist_ok=True)
    name = cache / (hashlib.sha1(f"{voice}|{text}".encode()).hexdigest()[:16] + ".wav")
    if not name.exists():
        subprocess.run(
            ["/usr/bin/say", "-v", voice, "-o", str(name), "--data-format=LEF32@16000", text], check=True
        )
    audio, rate = sf.read(name, dtype="float32")
    assert rate == RATE
    return audio.astype(np.float64)


def rms(x: np.ndarray) -> float:
    return float(np.sqrt(np.mean(x**2) + 1e-20))


def room_hum(n: int, offset: int) -> np.ndarray:
    path = WAKE_DATA / "testset" / "idle-room.wav"
    if path.exists():
        hum, rate = sf.read(path, dtype="float32")
        if rate == RATE and hum.ndim == 1:
            idx = (np.arange(n) + offset) % len(hum)
            return hum[idx].astype(np.float64)
    return np.random.default_rng(offset).uniform(-0.002, 0.002, n)


def echo_path(seed: int, room: bool) -> np.ndarray:
    """Impulse response from the speaker to the mic: a few ms of travel, early reflections,
    and an exponential tail (RT60 0.35–0.5 s) for a room; just the leak for headphones."""
    rng = np.random.default_rng(seed)
    if not room:
        h = np.zeros(64)
        h[8] = 1.0
        return h
    rt60 = rng.uniform(0.35, 0.5)
    n = int(0.6 * RATE)
    t = np.arange(n) / RATE
    tail = rng.standard_normal(n) * np.exp(-6.9 * t / rt60) * 0.08
    tail[: int(0.004 * RATE)] = 0
    h = tail
    direct = int(0.0015 * RATE) + 160  # 1.5 ms of air + 10 ms of output/input latency
    h[direct] += 1.0
    for _ in range(6):
        h[direct + rng.integers(20, 400)] += rng.uniform(-0.4, 0.4)
    return h


SPEAKER_BAND = butter(4, [250, 7000], btype="bandpass", fs=RATE, output="sos")


def speaker(x: np.ndarray) -> np.ndarray:
    """A small laptop speaker: no bass, and it distorts a little at the peaks."""
    y = sosfilt(SPEAKER_BAND, x)
    peak = np.max(np.abs(y)) + 1e-9
    drive = DRIVE
    return np.tanh(drive * y / peak) * peak / np.tanh(drive)


def cancel(mic: np.ndarray, ref: np.ndarray, suppress: bool) -> np.ndarray:
    """Partitioned-block frequency-domain NLMS (overlap-save), 256-sample blocks, 32
    partitions (512 ms). Adaptation pauses when the mic is much louder than the echo
    estimate (the user talking over Morse). With `suppress`, a per-bin gain takes out what's
    left of the echo (over-subtraction 2, floor −20 dB)."""
    B, P = 256, 32
    N = 2 * B
    blocks = len(mic) // B
    X = np.zeros((P, N // 2 + 1), dtype=np.complex128)  # reference spectra, newest first
    W = np.zeros((P, N // 2 + 1), dtype=np.complex128)
    power = np.full(N // 2 + 1, 1e-6)
    out = np.zeros(blocks * B)
    estimate = np.zeros(blocks * B)
    prev = np.zeros(B)
    mu = 0.4
    learned = 0
    residual = 0.0
    for k in range(blocks):
        cur = ref[k * B : (k + 1) * B]
        X = np.roll(X, 1, axis=0)
        X[0] = np.fft.rfft(np.concatenate([prev, cur]))
        prev = cur
        Y = np.sum(W * X, axis=0)
        y = np.fft.irfft(Y)[B:]
        d = mic[k * B : (k + 1) * B]
        e = d - y
        estimate[k * B : (k + 1) * B] = y
        power = 0.9 * power + 0.1 * np.abs(X[0]) ** 2
        # The user talking over Morse: what's left after cancelling jumps well above the
        # residual seen while only Morse talked. Before the filter has had 1.5 s of Morse to
        # learn from, it always adapts.
        far = rms(cur) > 1e-4
        level = rms(e) ** 2
        talking_over = learned >= 1.5 * RATE / B and level > 6.0 * residual
        if far and not talking_over:
            learned += 1
            residual = level if residual == 0 else 0.95 * residual + 0.05 * level
            E = np.fft.rfft(np.concatenate([np.zeros(B), e]))
            G = mu * np.conj(X) * E / (P * power + 1e-6)
            g = np.fft.irfft(G, axis=1)
            g[:, B:] = 0  # gradient constraint
            W += np.fft.rfft(g, axis=1)
        if suppress:
            seg_e = np.fft.rfft(np.concatenate([e_prev if k else np.zeros(B), e]))
            seg_y = np.fft.rfft(np.concatenate([y_prev if k else np.zeros(B), y]))
            Pe = np.abs(seg_e) ** 2
            Py = np.abs(seg_y) ** 2
            gain = np.clip(1 - 2.0 * Py / (Pe + 1e-12), 0.1, 1.0)
            cleaned = np.fft.irfft(seg_e * gain)[B:]
            e_prev, y_prev = e, y
            out[k * B : (k + 1) * B] = cleaned
        else:
            out[k * B : (k + 1) * B] = e
        if not suppress:
            e_prev, y_prev = e, y
    return out, estimate


def process(mic: np.ndarray, ref: np.ndarray, how: str):
    """The cleaned mic, and the canceller's estimate of Morse's echo in it (None when raw)."""
    if how == "raw":
        return mic, None
    return cancel(mic, ref, suppress=how == "aec+res")


def levels(x: np.ndarray) -> np.ndarray:
    n = len(x) // SLICE
    return np.sqrt(np.mean(x[: n * SLICE].reshape(n, SLICE) ** 2, axis=1))


# `gated`: a slice counts as the user only when it's louder than the room's rule and at
# least half (−6 dB) of the echo the canceller predicted for that slice. Echo the
# canceller missed stays well under its own prediction; a person talking over it doesn't.
GATE = 0.5


def loud_fires(x: np.ndarray, speaking: float, hold: int, estimate: np.ndarray | None = None) -> list:
    """Times (s) a detector fires: `hold` loud slices in a row; 2 s apart at most once."""
    loud_slices = levels(x) >= speaking
    if estimate is not None:
        loud_slices &= levels(x) >= GATE * levels(estimate)[: len(loud_slices)]
    fires, run, last = [], 0, -9.0
    for i, loud in enumerate(loud_slices):
        run = run + 1 if loud else 0
        t = (i + 1) * SLICE / RATE
        if run >= hold and t - last >= 2.0:
            fires.append(t)
            last = t
            run = 0
    return fires


class Wake:
    def __init__(self):
        from livekit.wakeword import WakeWordModel
        from onnxruntime import SessionOptions

        options = SessionOptions()
        options.intra_op_num_threads = 1
        options.inter_op_num_threads = 1
        self.model_path = str(WAKE_DATA / "models" / "livekit" / "hey_jarvis.onnx")
        self.options = options
        self.cls = WakeWordModel

    def fires(self, x: np.ndarray) -> list:
        model = self.cls(models=[self.model_path], sess_options=self.options)
        pcm = np.clip(x * 32767, -32768, 32767).astype(np.int16)
        out, last = [], -9.0
        for start in range(0, len(pcm) - 1279, 1280):
            score = max(model.predict(pcm[start : start + 1280]).values())
            t = (start + 1280) / RATE
            if score >= WAKE_THRESHOLD and t - last >= 2.0:
                out.append(t)
                last = t
        return out


def scene(answer: np.ndarray, seed: int, cfg: dict, user: np.ndarray | None, at: float):
    """The mic while Morse speaks `answer` (and the user says `user` at `at` s), plus the
    reference the canceller gets (what Morse played)."""
    lead = int(1.0 * RATE)  # a second of room before Morse starts, for the room's level
    ref = np.concatenate([np.zeros(lead), answer, np.zeros(RATE)])
    echo = fftconvolve(speaker(ref), echo_path(seed, cfg["room"]))[: len(ref)]
    played = echo[lead : lead + len(answer)]
    echo *= USER_RMS * 10 ** (cfg["echo_db"] / 20) / (rms(played) + 1e-12)
    mic = echo + room_hum(len(ref), seed * 7919)
    onset = None
    if user is not None:
        u = user * USER_RMS / rms(user)
        start = lead + int(at * RATE)
        end = min(len(mic), start + len(u))
        mic[start:end] += u[: end - start]
        loud = np.nonzero(np.abs(u) > QUIET)[0]
        onset = (start + (loud[0] if len(loud) else 0)) / RATE
        offset = end / RATE
        return mic, ref, onset, offset, lead / RATE
    return mic, ref, None, None, lead / RATE


def speaking_level(x: np.ndarray, lead: float) -> float:
    """`DictationEnd.speaking`: Audio.quiet, or twice the room's level before Morse spoke."""
    before = x[: int(lead * RATE)]
    n = len(before) // SLICE
    levels = np.sqrt(np.mean(before[: n * SLICE].reshape(n, SLICE) ** 2, axis=1))
    background = float(np.sort(levels)[len(levels) // 4]) if n else 0.0
    return max(QUIET, 2 * background)


def detect(out, estimate, wake, lead, phrase_has_wake=True):
    level = speaking_level(out, lead)
    found = {
        "loud300": loud_fires(out, level, 3),
        "loud500": loud_fires(out, level, 5),
    }
    if estimate is not None:
        found["gated300"] = loud_fires(out, level, 3, estimate)
    if phrase_has_wake:
        found["wake"] = wake.fires(out)
    return found


# Morse's own answers that say the wake phrase, or something close (saviii/morse#122: the wake
# word during an answer stops it and starts a new question, so a self-wake costs the answer).
SELF_WAKE = {
    "says the phrase": [
        "Say hey Jarvis, then your question. I'll answer out loud.",
        "The wake phrase is hey Jarvis. You can change it in Settings.",
        "Hey Jarvis works from any app. Then ask, and I look at the front window.",
        "You said hey Jarvis twice, so I stopped and listened again.",
    ],
    "says the name": [
        "Jarvis is the assistant in the Iron Man films. It runs Tony Stark's house.",
        "The name Jarvis comes from an old English surname. It means a spear servant.",
        "I'm called Jarvis here. The app itself is Morse.",
    ],
    "near misses": [
        "Hey Travis, the meeting moved to three. That's what the message says.",
        "Harvest season starts in late August. The jars fill by October.",
        "Hey, Jarvis Street is two blocks north. Turn left at the bakery.",
    ],
}


def gated_before(out, estimate, lead, t, window=1.5, need=3):
    """At least `need` slices in the `window` s before `t` where the cleaned mic beat both the
    room's rule and half the predicted echo: someone other than Morse was talking."""
    level = speaking_level(out, lead)
    lv = levels(out)
    ok = (lv >= level) & (lv >= GATE * levels(estimate)[: len(lv)])
    end = int(t * RATE / SLICE)
    start = max(0, end - int(window * RATE / SLICE))
    return int(ok[start:end].sum()) >= need


def guarded_wakes(out, estimate, lead, wake):
    """Wake hits while Morse talks, kept only when `gated_before` says a person was talking."""
    hits = wake.fires(out)
    if estimate is None:
        return hits
    return [t for t in hits if gated_before(out, estimate, lead, t)]


def self_wake():
    """Wake hits while Morse says the phrase itself, per condition. Each answer in both Morse voices."""
    RESULTS.mkdir(exist_ok=True)
    wake = Wake()
    report = {"threshold": WAKE_THRESHOLD, "groups": {}}
    for group, texts in SELF_WAKE.items():
        clips = [(say(t, v), 7000 + i * 10 + j) for i, t in enumerate(texts) for j, v in enumerate(MORSE_VOICES)]
        rows = {}
        # What the detector hears with nothing in the way: Morse's voice straight in.
        rows["clean (no speaker or room)"] = f"{sum(bool(wake.fires(a)) for a, _ in clips)}/{len(clips)}"
        for name, cfg in SCENARIOS.items():
            for how in ["raw", "aec", "aec+res"]:
                if name == "headphones" and how != "raw":
                    continue
                woke = guarded = 0
                for answer, seed in clips:
                    mic, ref, _, _, lead = scene(answer, seed, cfg, None, 0)
                    out, estimate = process(mic, ref, how)
                    woke += bool(wake.fires(out))
                    guarded += bool(guarded_wakes(out, estimate, lead, wake))
                rows[f"{name}, {how}"] = f"{woke}/{len(clips)}" + (
                    f", guarded {guarded}/{len(clips)}" if how != "raw" else "")
        report["groups"][group] = rows
        print(group, json.dumps(rows), flush=True)
    # The guard mustn't cost real interruptions: "Hey Jarvis, …" said over every answer.
    answers = [(say(t, v), i * 10 + j) for i, t in enumerate(ANSWERS) for j, v in enumerate(MORSE_VOICES)]
    phrases = [p for p in INTERRUPTIONS if p.startswith("Hey Jarvis")]
    kept = {}
    for name, cfg in SCENARIOS.items():
        if name == "headphones":
            continue
        for how in ["aec", "aec+res"]:
            plain = guarded = n = 0
            for idx, (answer, seed) in enumerate(answers):
                for k, phrase in enumerate(phrases):
                    user = say(phrase, USER_VOICES[(idx + k) % len(USER_VOICES)])
                    mic, ref, onset, offset, lead = scene(answer, seed + 1000 * k, cfg, user, 0.35 * len(answer) / RATE)
                    out, estimate = process(mic, ref, how)
                    n += 1
                    plain += any(onset <= t <= offset + 0.5 for t in wake.fires(out))
                    guarded += any(onset <= t <= offset + 0.5 for t in guarded_wakes(out, estimate, lead, wake))
            kept[f"{name}, {how}"] = f"plain {plain}/{n}, guarded {guarded}/{n}"
            print(name, how, kept[f"{name}, {how}"], flush=True)
    report["interruptions caught"] = kept
    out = RESULTS / "selfwake.json"
    out.write_text(json.dumps(report, indent=2) + "\n")
    print("wrote", out)


def main():
    if "selfwake" in sys.argv[1:]:
        return self_wake()
    RESULTS.mkdir(exist_ok=True)
    answers = [(say(text, voice), i * 10 + j) for i, text in enumerate(ANSWERS) for j, voice in enumerate(MORSE_VOICES)]
    if QUICK:
        answers = answers[:6]
    speech_minutes = sum(len(a) for a, _ in answers) / RATE / 60
    wake = Wake()
    report = {
        "speech_minutes": round(speech_minutes, 2),
        "answers": len(answers),
        "drive": DRIVE,
        "gate": GATE,
        "scenarios": {},
    }
    for name, cfg in SCENARIOS.items():
        row = {}
        for how in ["raw", "aec", "aec+res"]:
            if name == "headphones" and how != "raw":
                continue
            stats = {}
            # 1. Morse alone: every fire is a false barge-in.
            false = {}
            for answer, seed in answers:
                mic, ref, _, _, lead = scene(answer, seed, cfg, None, 0)
                out, estimate = process(mic, ref, how)
                for key, fires in detect(out, estimate, wake, lead).items():
                    false[key] = false.get(key, 0) + len([t for t in fires if t > lead])
            for key, n in false.items():
                stats[f"{key} false/min"] = round(n / speech_minutes, 2)
            # 2. The user cuts in part-way through.
            hits, lat = {}, {}
            for idx, (answer, seed) in enumerate(answers):
                for k, phrase in enumerate(INTERRUPTIONS):
                    user = say(phrase, USER_VOICES[(idx + k) % len(USER_VOICES)])
                    mic, ref, onset, offset, lead = scene(answer, seed + 1000 * k, cfg, user, 0.35 * len(answer) / RATE)
                    out, estimate = process(mic, ref, how)
                    for key, fires in detect(out, estimate, wake, lead, phrase.startswith("Hey Jarvis")).items():
                        caught = [t for t in fires if onset <= t <= offset + 0.5]
                        hits.setdefault(key, []).append(bool(caught))
                        if caught:
                            lat.setdefault(key, []).append(caught[0] - onset)
            for key in hits:
                stats[f"{key} caught"] = f"{sum(hits[key])}/{len(hits[key])}"
                stats[f"{key} ms"] = int(np.median(lat[key]) * 1000) if lat.get(key) else None
            # 3. Backchannels ("mm-hmm"), which ideally don't stop Morse.
            stops, n_bc = {}, 0
            for idx, (answer, seed) in enumerate(answers[::2]):
                for k, phrase in enumerate(BACKCHANNELS):
                    user = say(phrase, USER_VOICES[(idx + k) % len(USER_VOICES)])
                    mic, ref, onset, offset, lead = scene(answer, seed + 5000 + k, cfg, user, 0.5 * len(answer) / RATE)
                    out, estimate = process(mic, ref, how)
                    n_bc += 1
                    for key, fires in detect(out, estimate, wake, lead, False).items():
                        stops[key] = stops.get(key, 0) + any(onset <= t <= offset + 0.5 for t in fires)
            for key, n in stops.items():
                stats[f"{key} backchannel stops"] = f"{n}/{n_bc}"
            row[how] = stats
            print(name, how, json.dumps(stats), flush=True)
        report["scenarios"][name] = row
    out = RESULTS / ("bargein-quick.json" if QUICK else "bargein.json")
    out.write_text(json.dumps(report, indent=2) + "\n")
    print("wrote", out)


if __name__ == "__main__":
    main()
