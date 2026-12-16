#!/usr/bin/env python3
"""Own-voice bench: can Morse tell its own voice, left over after the echo canceller, from
the user talking over it? Recorded and rendered audio only. No microphone is opened and
nothing leaves the Mac. See README.md and docs/research/own-voice.md.

Stages (each caches into .data/, run in order or `all`):

    clips    Morse's answers in its real voices (Kokoro and Phonon rendered on this Mac by
             own-voice-bench, Apple's Flo and Reed by `say`), user voices (6 `say` voices
             saying interruptions, 40 real LibriSpeech readers), enrollment sentences.
    scenes   Each answer through monitor speakers on their own clock (40 ppm drift, a little
             distortion), a real room's impulse response (MIT IR survey, indoor rooms) and a
             mic, with a user cutting in or not. Then a linear canceller with residual
             suppression standing in for Apple's, scaled so the echo it leaves is -10, -5 or
             -1 dB against the user's voice (Savi's Mac measured about -5: 0.05-0.09 echo
             against 0.11-0.16 voice).
    aec      Neural echo cancellation over those: LocalVQE v1.3 / v1.2 (FluidAudio, Core ML)
             after the stand-in or instead of it; DTLN-aec 512 (TFLite) on a subset.
    windows  Where the loudness gate would look, per processed signal; writes the lists of
             windows to embed.
    embed    CAM++ (FluidAudio Core ML) embeddings of those windows, the enrollments and
             Morse's voiceprints; WeSpeaker ResNet34 and TitaNet-small (ONNX) for comparison.
    asr      Parakeet transcripts of today's judge windows and of user speech (for how much
             of the user survives each canceller).
    score    results/own-voice.json and the tables in the research doc.

    PY=~/morse/.build/own-voice/venv/bin/python
    $PY research/own-voice/bench.py all
"""

import hashlib
import io
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, fftconvolve, sosfilt

RATE = 16_000
HERE = Path(__file__).resolve().parent
DATA = HERE / ".data"
RESULTS = HERE / "results"
BENCH = HERE / ".build" / "release" / "own-voice-bench"
MODELS = Path(os.environ.get("MORSE_OWN_VOICE_MODELS", Path.home() / "morse/.build/own-voice/models"))
HF = Path.home() / ".cache/huggingface/hub"
QUICK = "quick" in sys.argv[1:]

# Morse's rules (MorseCore/Audio.swift, MorseTurnTaking/BargeIn*.swift, FollowUp.margin).
QUIET = 0.01
SILENCE = 0.002
MARGIN = 0.25
SLICE = 800  # 50 ms, as AppModel+BargeIn polls
LONG, JUDGE_AFTER, RESUME_AFTER, ECHO_WINDOW = 0.3, 0.6, 1.5, 1.0
ECHO_SHARE = 0.6

USER_RMS = 0.13  # Savi's voice at the canceller's mic, mid of 0.11-0.16
LEVELS = {"mild -10 dB": -10.0, "Savi -5 dB": -5.0, "hard -1 dB": -1.0}
PPM = 40.0

MORSE_VOICES = ["kokoro", "phonon", "Flo (English (US))", "Reed (English (US))"]
SAY_USERS = ["Samantha", "Daniel", "Karen", "Moira", "Rishi", "Tessa"]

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
# Morse's voiceprint: other sentences in the same voice, never the answers above.
MORSE_PRINT = [
    "Sure, I can help with that. Give me a second to look at the window.",
    "The meeting is at four, in the small room on the second floor.",
    "That file is about two megabytes, so it will upload quickly.",
    "You have three new messages, and one of them is from your manager.",
    "The weather tomorrow looks clear, with a high of nineteen degrees.",
    "I found two matches. The first one is in the settings file.",
]
INTERRUPTIONS = [
    "Wait, go back to the first part.",
    "No, I meant the other window.",
    "Stop.",
    "Hey, what about the second one?",
    "Never mind, open the settings instead.",
    "Hold on, that's not right.",
]
# The user's own enrollment: a few spoken sentences (the ADR's "short enrollment").
ENROLL = [
    "Morse, this is my voice. I'm reading a few sentences so you can learn it.",
    "The quick brown fox jumps over the lazy dog near the river bank.",
    "I usually ask about code, email, and whatever is on my screen.",
    "When I talk over you, please stop and listen to what I say.",
    "That's the end of the sentences. Thanks for listening.",
]


# ---------------------------------------------------------------- audio helpers


def rms(x) -> float:
    return float(np.sqrt(np.mean(np.square(x)) + 1e-20))


def read(path) -> np.ndarray:
    audio, rate = sf.read(str(path), dtype="float32", always_2d=False)
    if audio.ndim > 1:
        audio = audio[:, 0]
    assert rate == RATE, (path, rate)
    return audio.astype(np.float64)


def write(path, x):
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(path), np.asarray(x, dtype=np.float32), RATE, subtype="FLOAT")


def key(*parts) -> str:
    return hashlib.sha1("|".join(map(str, parts)).encode()).hexdigest()[:14]


def say(text, voice) -> Path:
    out = DATA / "voices" / f"say-{key(voice, text)}.wav"
    if not out.exists():
        out.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["/usr/bin/say", "-v", voice, "-o", str(out), "--data-format=LEF32@16000", text], check=True)
    return out


def morse_clip(text, voice) -> Path:
    if voice in ("kokoro", "phonon"):
        return DATA / "voices" / f"{voice}-{key(voice, text)}.wav"
    return say(text, voice)


def levels(x) -> np.ndarray:
    n = len(x) // SLICE
    return np.sqrt(np.mean(x[: n * SLICE].reshape(n, SLICE) ** 2, axis=1))


def run_bench(*args):
    if not BENCH.exists():
        subprocess.run(["swift", "build", "-c", "release"], cwd=HERE, check=True)
    subprocess.run([str(BENCH), *map(str, args)], check=True)


# ---------------------------------------------------------------- clips


def librispeech():
    """40 real readers (LibriSpeech test-clean, CC-BY-4.0): per reader, 3 utterances to enroll
    (about 20 s) and 3 short ones (2-6 s) to cut in with."""
    import pyarrow.parquet as pq

    out = DATA / "libri"
    index = out / "index.json"
    if index.exists():
        return json.loads(index.read_text())
    path = next((HF / "datasets--openslr--librispeech_asr/snapshots").glob("*/all/test.clean/0000.parquet"))
    table = pq.read_table(path).to_pylist()
    by: dict = {}
    for row in table:
        by.setdefault(row["speaker_id"], []).append(row)
    readers = []
    for speaker, rows in sorted(by.items()):
        rows.sort(key=lambda r: r["id"])
        clips = []
        for r in rows:
            audio, rate = sf.read(io.BytesIO(r["audio"]["bytes"]), dtype="float32")
            assert rate == RATE
            clips.append((r, audio))
        enroll = [c for c in clips if 4 <= len(c[1]) / RATE <= 12][:3]
        tests = [c for c in clips if 2 <= len(c[1]) / RATE <= 6 and c not in enroll][:3]
        if len(enroll) < 3 or len(tests) < 3:
            continue
        e = np.concatenate([a for _, a in enroll])
        write(out / f"{speaker}-enroll.wav", e)
        t = []
        for r, a in tests:
            p = out / f"{r['id']}.wav"
            write(p, a)
            t.append({"path": str(p), "text": r["text"].lower()})
        readers.append({"speaker": speaker, "enroll": str(out / f"{speaker}-enroll.wav"), "tests": t})
    index.write_text(json.dumps(readers, indent=1))
    return readers


def clips():
    renders = []
    for voice in ("kokoro", "phonon"):
        for text in ANSWERS + MORSE_PRINT:
            p = morse_clip(text, voice)
            if not p.exists():
                renders.append({"text": text, "voice": voice, "out": str(p)})
    if renders:
        (DATA / "voices").mkdir(parents=True, exist_ok=True)
        lst = DATA / "render.json"
        lst.write_text(json.dumps(renders))
        run_bench("render", lst)
    for voice in MORSE_VOICES[2:]:
        for text in ANSWERS + MORSE_PRINT:
            say(text, voice)
    for voice in SAY_USERS:
        for text in INTERRUPTIONS:
            say(text, voice)
        enroll = DATA / "voices" / f"enroll-{voice}.wav"
        if not enroll.exists():
            write(enroll, np.concatenate([np.concatenate([read(say(t, voice)), np.zeros(RATE // 4)]) for t in ENROLL]))
    readers = librispeech()
    print(f"clips: {len(MORSE_VOICES) * len(ANSWERS)} answers, {len(SAY_USERS)} say users, {len(readers)} readers")


# ---------------------------------------------------------------- scenes

ROOMS = ("Bedroom", "Kitchen", "Livingroom", "LivingRoom", "Office", "Diningroom", "Hallway_House")


def room_irs():
    folder = next((HF / "datasets--davidscripka--MIT_environmental_impulse_responses/snapshots").glob("*/16khz"))
    irs = []
    for p in sorted(folder.glob("*.wav")):
        if any(f"_{r}" in p.name for r in ROOMS):
            h = read(p)[: int(0.5 * RATE)]
            peak = int(np.argmax(np.abs(h)))
            h = h[max(0, peak - 16) :]
            irs.append((p.name, h / (np.max(np.abs(h)) + 1e-9)))
    return irs


MONITOR = butter(4, [120, 7_600], btype="bandpass", fs=RATE, output="sos")


def monitor(x, drive=1.5):
    """A monitor's speakers: no deep bass, a little distortion at the peaks."""
    y = sosfilt(MONITOR, x)
    peak = np.max(np.abs(y)) + 1e-9
    return np.tanh(drive * y / peak) * peak / np.tanh(drive)


def drift(x, ppm, delay):
    """Played on another clock: `ppm` faster than the mic's, `delay` s late (display audio)."""
    t = np.arange(len(x)) * (1 + ppm * 1e-6) - delay * RATE
    return np.interp(t, np.arange(len(x)), x, left=0, right=0)


def noise(n, seed):
    rng = np.random.default_rng(seed)
    w = rng.standard_normal(n)
    pink = sosfilt(butter(1, 400, fs=RATE, output="sos"), w)
    return pink / rms(pink) * 0.003


def cancel(mic, ref, suppress=True):
    """Stand-in for Apple's canceller: partitioned-block NLMS (512 ms) with a talk-over guard,
    then residual-echo suppression (as research/multi-turn/bargein.py)."""
    B, P = 256, 32
    N = 2 * B
    blocks = len(mic) // B
    X = np.zeros((P, N // 2 + 1), dtype=np.complex128)
    W = np.zeros((P, N // 2 + 1), dtype=np.complex128)
    power = np.full(N // 2 + 1, 1e-6)
    out = np.zeros(len(mic))
    prev = np.zeros(B)
    e_prev = y_prev = np.zeros(B)
    learned, residual = 0, 0.0
    for k in range(blocks):
        cur = ref[k * B : (k + 1) * B]
        X = np.roll(X, 1, axis=0)
        X[0] = np.fft.rfft(np.concatenate([prev, cur]))
        prev = cur
        y = np.fft.irfft(np.sum(W * X, axis=0))[B:]
        d = mic[k * B : (k + 1) * B]
        e = d - y
        power = 0.9 * power + 0.1 * np.abs(X[0]) ** 2
        far = rms(cur) > 1e-4
        level = rms(e) ** 2
        talking_over = learned >= 1.5 * RATE / B and level > 6.0 * residual
        if far and not talking_over:
            learned += 1
            residual = level if residual == 0 else 0.95 * residual + 0.05 * level
            E = np.fft.rfft(np.concatenate([np.zeros(B), e]))
            g = np.fft.irfft(0.4 * np.conj(X) * E / (P * power + 1e-6), axis=1)
            g[:, B:] = 0
            W += np.fft.rfft(g, axis=1)
        if suppress:
            se = np.fft.rfft(np.concatenate([e_prev, e]))
            sy = np.fft.rfft(np.concatenate([y_prev, y]))
            gain = np.clip(1 - 2.0 * np.abs(sy) ** 2 / (np.abs(se) ** 2 + 1e-12), 0.1, 1.0)
            out[k * B : (k + 1) * B] = np.fft.irfft(se * gain)[B:]
        else:
            out[k * B : (k + 1) * B] = e
        e_prev, y_prev = e, y
    return out


LEAD = 1.0


WARM = 0.5


def build(answer, warm, user, at, seed, room, irs, scale):
    """The raw mic, what Morse played (the canceller's reference) and the canceller's output.
    Apple's canceller runs for the whole conversation, so it has already heard Morse: the
    stand-in first hears `warm` (an earlier answer) through the same room, then the answer;
    everything before the answer's lead-in is cut off."""
    rng = np.random.default_rng(seed)
    name, h = irs[room % len(irs)]
    lead = int(LEAD * RATE)
    pre = len(warm) + int(WARM * RATE)
    ref = np.concatenate([warm, np.zeros(int(WARM * RATE)), np.zeros(lead), answer, np.zeros(RATE)])
    played = monitor(drift(ref, PPM * rng.uniform(0.5, 1.5), rng.uniform(0.02, 0.06)))
    echo = fftconvolve(played, h)[: len(ref)]
    echo *= scale / (rms(echo[pre + lead : pre + lead + len(answer)]) + 1e-12)
    mic = echo + noise(len(ref), seed)
    onset = offset = None
    if user is not None:
        # The user is nearer the mic than the speakers: the same room, a stronger direct path.
        hu = h * 0.3
        hu[0] = 1.0
        u = fftconvolve(user, hu)[: len(user)]
        u *= USER_RMS / rms(u[np.abs(u) > 0.1 * np.max(np.abs(u))])
        start = pre + lead + int(at * RATE)
        end = min(len(mic), start + len(u))
        mic[start:end] += u[: end - start]
        loud = np.nonzero(np.abs(u) > QUIET)[0]
        onset = (start - pre + (loud[0] if len(loud) else 0)) / RATE
        offset = (end - pre) / RATE
    cleaned = cancel(mic, ref)
    return mic[pre:], ref[pre:], cleaned[pre:], onset, offset, name


def scenes():
    out = DATA / "scenes"
    index = out / "index.json"
    if index.exists():
        return json.loads(index.read_text())
    irs = room_irs()
    readers = librispeech()
    answers = [(i, v, read(morse_clip(t, v))) for v in MORSE_VOICES for i, t in enumerate(ANSWERS)]
    warms = {(i, v): read(morse_clip(ANSWERS[(i + 1) % len(ANSWERS)], v)) for v in MORSE_VOICES for i in range(len(ANSWERS))}
    if QUICK:
        answers = answers[::4]
    rows = []
    started = time.time()
    for n, (i, voice, answer) in enumerate(answers):
        seed = n * 101 + 7
        users = [None]
        for k in range(3):
            v = SAY_USERS[(n + k) % len(SAY_USERS)]
            text = INTERRUPTIONS[(n + 2 * k) % len(INTERRUPTIONS)]
            users.append({"set": "say", "who": v, "text": text.lower(), "path": str(say(text, v))})
        for k in range(3):
            r = readers[(n * 3 + k) % len(readers)]
            t = r["tests"][(n + k) % len(r["tests"])]
            users.append({"set": "libri", "who": r["speaker"], "text": t["text"], "path": t["path"]})
        for level, db in LEVELS.items():
            # Scale the echo so the stand-in canceller leaves `db` against the user's voice.
            warm = warms[(i, voice)]
            _, _, cleaned, *_ = build(answer, warm, None, 0, seed, n, irs, USER_RMS)
            span = slice(int(LEAD * RATE), int(LEAD * RATE) + len(answer))
            left = rms(cleaned[span])
            scale = USER_RMS * USER_RMS * 10 ** (db / 20) / left
            for u_idx, user in enumerate(users):
                at = [0.0, 0.25, 0.4, 0.55, 0.7, 0.35, 0.5][u_idx] * len(answer) / RATE
                audio = read(user["path"]) if user else None
                mic, ref, cleaned, onset, offset, room = build(answer, warm, audio, at, seed + 13 * u_idx, n, irs, scale)
                sid = f"{key(level)}-{n:03d}-{u_idx}"
                write(out / f"{sid}-raw.wav", mic)
                write(out / f"{sid}-apple.wav", cleaned)
                write(out / f"{sid}-ref.wav", ref)
                rows.append({
                    "id": sid, "answer": i, "voice": voice, "level": level, "room": room,
                    "answer_seconds": len(answer) / RATE, "lead": LEAD,
                    "user": user, "onset": onset, "offset": offset,
                })
        print(f"scenes: answer {n + 1}/{len(answers)} ({time.time() - started:.0f} s)", flush=True)
    index.write_text(json.dumps(rows, indent=1))
    return rows


# ---------------------------------------------------------------- neural echo cancellation

PROCESSINGS = {
    # name: (input, model)
    "apple": ("apple", None),
    "apple+vqe1.3": ("apple", "v1.3"),
    "vqe1.3 alone": ("raw", "v1.3"),
    "apple+vqe1.2": ("apple", "v1.2"),
    "apple+dtln": ("apple", "dtln"),
    "dtln alone": ("raw", "dtln"),
}


def processed(row, name) -> Path:
    src, model = PROCESSINGS[name]
    base = DATA / "scenes" / f"{row['id']}-{src}.wav"
    if model is None:
        return base
    return DATA / "aec" / f"{row['id']}-{src}-{model}.wav"


def wanted(row, name) -> bool:
    """LocalVQE v1.3 everywhere; v1.2 and DTLN only at Savi's level (they're slow here)."""
    if name in ("apple", "apple+vqe1.3", "vqe1.3 alone"):
        return True
    if row["level"] != "Savi -5 dB":
        return False
    return name.startswith("apple+vqe1.2") or (row["user"] is None or row["user"]["set"] == "say")


def dtln(mic, ref, interpreters):
    """DTLN-aec (Westhausen and Meyer 2021, MIT), its own block loop: 32 ms blocks, 8 ms hops."""
    one, two = interpreters
    i1, o1 = one.get_input_details(), one.get_output_details()
    i2, o2 = two.get_input_details(), two.get_output_details()
    L, S = 512, 128
    pad = np.zeros(L - S)
    mic = np.concatenate([pad, mic, pad]).astype("float32")
    ref = np.concatenate([pad, ref, pad]).astype("float32")
    s1 = np.zeros(i1[1]["shape"], dtype="float32")
    s2 = np.zeros(i2[1]["shape"], dtype="float32")
    buf, lpb, outbuf = np.zeros(L, "float32"), np.zeros(L, "float32"), np.zeros(L, "float32")
    out = np.zeros(len(mic), "float32")
    for idx in range((len(mic) - (L - S)) // S):
        buf[:-S] = buf[S:]
        buf[-S:] = mic[idx * S : idx * S + S]
        lpb[:-S] = lpb[S:]
        lpb[-S:] = ref[idx * S : idx * S + S]
        f = np.fft.rfft(buf)
        one.set_tensor(i1[0]["index"], np.abs(f).reshape(1, 1, -1).astype("float32"))
        one.set_tensor(i1[2]["index"], np.abs(np.fft.rfft(lpb)).reshape(1, 1, -1).astype("float32"))
        one.set_tensor(i1[1]["index"], s1)
        one.invoke()
        mask = one.get_tensor(o1[0]["index"])
        s1 = one.get_tensor(o1[1]["index"])
        est = np.fft.irfft(f * mask).reshape(1, 1, -1).astype("float32")
        two.set_tensor(i2[1]["index"], s2)
        two.set_tensor(i2[0]["index"], est)
        two.set_tensor(i2[2]["index"], lpb.reshape(1, 1, -1).astype("float32"))
        two.invoke()
        block = two.get_tensor(o2[0]["index"])
        s2 = two.get_tensor(o2[1]["index"])
        outbuf[:-S] = outbuf[S:]
        outbuf[-S:] = 0
        outbuf += np.squeeze(block)
        out[idx * S : idx * S + S] = outbuf[:S]
    return out[L - S : L - S + len(mic) - 2 * len(pad)].astype(np.float64)


def aec():
    rows = scenes()
    (DATA / "aec").mkdir(parents=True, exist_ok=True)
    report = {}
    for variant in ("v1.3", "v1.2"):
        todo = []
        for row in rows:
            for name, (src, model) in PROCESSINGS.items():
                if model == variant and wanted(row, name):
                    todo.append({
                        "mic": str(DATA / "scenes" / f"{row['id']}-{src}.wav"),
                        "ref": str(DATA / "scenes" / f"{row['id']}-ref.wav"),
                        "out": str(processed(row, name)), "variant": variant, "chunk": "256ms",
                    })
        lst = DATA / f"aec-{variant}.json"
        lst.write_text(json.dumps(todo))
        run_bench("vqe", lst, DATA / f"aec-{variant}-timing.json")
    # Live cost: one minute of audio, 16 ms at a time, as it would run on the mic.
    live = [{"mic": str(DATA / "scenes" / f"{r['id']}-apple.wav"), "ref": str(DATA / "scenes" / f"{r['id']}-ref.wav"),
             "out": str(DATA / "aec" / f"live-{v}-{r['id']}.wav"), "variant": v, "chunk": "16ms"}
            for v in ("v1.3", "v1.2") for r in rows[:6]]
    (DATA / "aec-live.json").write_text(json.dumps(live))
    run_bench("vqe", DATA / "aec-live.json", DATA / "aec-live-timing.json")
    from ai_edge_litert.interpreter import Interpreter

    interpreters = []
    for part in (1, 2):
        it = Interpreter(model_path=str(MODELS / f"dtln_aec_512_{part}.tflite"), num_threads=1)
        it.allocate_tensors()
        interpreters.append(it)
    spent = audio = 0.0
    for row in rows:
        for name, (src, model) in PROCESSINGS.items():
            if model != "dtln" or not wanted(row, name) or processed(row, name).exists():
                continue
            mic = read(DATA / "scenes" / f"{row['id']}-{src}.wav")
            ref = read(DATA / "scenes" / f"{row['id']}-ref.wav")
            t = time.perf_counter()
            write(processed(row, name), dtln(mic, ref, interpreters))
            spent += time.perf_counter() - t
            audio += len(mic) / RATE
    if audio:
        report["dtln"] = {"rtf": spent / audio, "audio_seconds": audio}
        (DATA / "aec-dtln-timing.json").write_text(json.dumps(report))
    print("aec done", report)


# ---------------------------------------------------------------- the loudness gate


def bargein(lv, start, background, user_level, echo_floor=True):
    """Today's BargeIn (BargeIn.swift + AppModel+BargeIn.swift): from `start` (s), listen
    ECHO_WINDOW for the echo floor, then dip after 300 ms loud, judge at 600 ms, resume after
    1.5 s quiet. Returns [(since, judge time)] per dip."""
    dt = SLICE / RATE
    i0 = int(round(start / dt))
    first = lv[i0 : i0 + int(ECHO_WINDOW / dt)]
    floor = background
    if echo_floor and len(first):
        floor = max(background, float(np.sort(first)[len(first) // 2]))
    speaking = max(QUIET, floor * 2, user_level * MARGIN)
    dips, loud_since, duck = [], None, None
    for i in range(i0 + int(ECHO_WINDOW / dt), len(lv)):
        t = (i + 1) * dt
        loud = lv[i] >= speaking
        if duck is not None:
            if loud:
                duck["last"] = t
            if not duck["judged"] and t - duck["since"] >= JUDGE_AFTER - 1e-6:
                duck["judged"] = True
                dips[-1] = (duck["since"], t)
            if not loud and t - duck["last"] >= RESUME_AFTER - 1e-6:
                duck, loud_since = None, None
            continue
        if not loud:
            loud_since = None
            continue
        since = loud_since if loud_since is not None else t - dt
        loud_since = since
        if t - since >= LONG - 1e-6:
            duck = {"since": since, "last": t, "judged": False}
            dips.append((since, None))
    return [(s, j if j is not None else s + JUDGE_AFTER) for s, j in dips], speaking


def background_of(lv):
    first = lv[: int(LEAD * RATE / SLICE)]
    return float(np.sort(first)[len(first) // 4]) if len(first) else 0.0


CHECK_HOP = 0.3
WINDOWS = (0.5, 1.0)


def check_times(lv, start, speaking, w):
    """Speaker-check variant: every 300 ms, once the last `w` s were mostly above the gate,
    embed them. The times (window ends) to look at."""
    dt = SLICE / RATE
    loud = lv >= speaking
    times = []
    n = int(w / dt)
    for i in range(int((start + ECHO_WINDOW) / dt) + n, len(lv), int(round(CHECK_HOP / dt))):
        seg = loud[i - n : i]
        if seg.mean() >= 0.5 and loud[max(0, i - 3) : i].any():
            times.append(round((i * dt), 3))
    return times


def windows():
    rows = scenes()
    plan = {}
    for row in rows:
        for name in PROCESSINGS:
            if not wanted(row, name) or not processed(row, name).exists():
                continue
            x = read(processed(row, name))
            lv = levels(x)
            bg = background_of(lv)
            entry = {}
            # The user's level is known as heard through Apple's canceller. A neural canceller
            # also lowers the user while Morse talks (double talk), so after one the gate
            # keeps only the room's rule (QUIET, twice the room).
            user_level = USER_RMS if PROCESSINGS[name][1] is None else 0.0
            for floor in (True, False):
                dips, speaking = bargein(lv, row["lead"], bg, user_level, echo_floor=floor)
                entry["dips" if floor else "dips-room"] = dips
                entry["speaking" if floor else "speaking-room"] = speaking
                for w in WINDOWS:
                    entry[f"checks-{w}-{'echo' if floor else 'room'}"] = check_times(lv, row["lead"], speaking, w)
            # The answer's own opening, for a live print of Morse's echo (no enrollment).
            entry["live"] = [row["lead"] + 0.2, row["lead"] + 1.7]
            plan[f"{row['id']}|{name}"] = entry
    (DATA / "windows.json").write_text(json.dumps(plan))
    n = sum(len(v[k]) for v in plan.values() for k in v if k.startswith("checks"))
    print(f"windows: {len(plan)} signals, {n} check windows")


# ---------------------------------------------------------------- embeddings


def embed_lists():
    """Per audio file, the windows to embed; and the enrollment / print entries."""
    rows = {r["id"]: r for r in scenes()}
    plan = json.loads((DATA / "windows.json").read_text())
    items = {}
    for k, entry in plan.items():
        sid, name = k.split("|")
        path = str(processed(rows[sid], name))
        wins = set()
        for kk, times in entry.items():
            if kk.startswith("checks"):
                w = float(kk.split("-")[1])
                wins |= {(round(t - w, 3), t) for t in times}
            elif kk.startswith("dips"):
                wins |= {(round(s, 3), round(s + JUDGE_AFTER, 3)) for s, _ in times}
        wins.add(tuple(entry["live"]))
        items[path] = sorted(wins)
    prints = {}
    for v in MORSE_VOICES:
        for t in MORSE_PRINT:
            p = str(morse_clip(t, v))
            items[p] = [(0.0, len(read(p)) / RATE)]
            prints.setdefault(f"morse:{v}", []).append(p)
    for v in SAY_USERS:
        p = str(DATA / "voices" / f"enroll-{v}.wav")
        items[p] = [(0.0, len(read(p)) / RATE)]
        prints[f"user:{v}"] = [p]
    for r in librispeech():
        items[r["enroll"]] = [(0.0, len(read(r["enroll"])) / RATE)]
        prints[f"user:{r['speaker']}"] = [r["enroll"]]
    # Enrollment as short as the ADR suggests: the first 10 s only.
    for v in SAY_USERS:
        p = str(DATA / "voices" / f"enroll-{v}.wav")
        items[p].append((0.0, 10.0))
    return items, prints


def embed():
    items, prints = embed_lists()
    lst = [{"path": p, "windows": [list(w) for w in ws]} for p, ws in items.items()]
    (DATA / "embed.json").write_text(json.dumps(lst))
    if not (DATA / "embed-campplus.f32").exists():
        run_bench("embed", DATA / "embed.json", DATA / "embed-campplus")
    # Python-side models over the same windows, for comparison (sherpa-onnx, CPU, 1 thread).
    import sherpa_onnx

    for model in ("wespeaker_en_voxceleb_resnet34_LM", "nemo_en_titanet_small"):
        out = DATA / f"embed-{model}.f32"
        if out.exists():
            continue
        cfg = sherpa_onnx.SpeakerEmbeddingExtractorConfig(model=str(MODELS / f"{model}.onnx"), num_threads=1)
        ex = sherpa_onnx.SpeakerEmbeddingExtractor(cfg)
        vecs, times = [], {}
        for item in lst:
            audio = read(item["path"]).astype(np.float32)
            for a, b in item["windows"]:
                chunk = audio[int(a * RATE) : int(b * RATE)]
                if len(chunk) < 3200:
                    chunk = np.zeros(3200, np.float32)
                t = time.perf_counter()
                s = ex.create_stream()
                s.accept_waveform(RATE, chunk)
                s.input_finished()
                v = np.array(ex.compute(s), dtype=np.float32)
                times.setdefault(f"{b - a:.1f}", []).append(time.perf_counter() - t)
                vecs.append(v / (np.linalg.norm(v) + 1e-9))
        np.concatenate(vecs).astype(np.float32).tofile(out)
        summary = {k: {"n": len(v), "median_ms": 1000 * float(np.median(v)), "p90_ms": 1000 * float(np.quantile(v, 0.9))}
                   for k, v in times.items()}
        Path(str(out).replace(".f32", ".json")).write_text(json.dumps(summary, indent=1))
        print(model, "done")


def load_embeddings(model):
    items, prints = embed_lists()
    raw = np.fromfile(DATA / f"embed-{model}.f32", dtype=np.float32)
    lst = json.loads((DATA / "embed.json").read_text())
    total = sum(len(i["windows"]) for i in lst)
    vecs = raw.reshape(total, -1)
    table, n = {}, 0
    for item in lst:
        for a, b in item["windows"]:
            table[(item["path"], round(a, 3), round(b, 3))] = vecs[n]
            n += 1
    return table, prints


# ---------------------------------------------------------------- transcripts


def words(text):
    return re.findall(r"[a-z0-9']+", text.lower().replace("-", " "))


BACKCHANNELS = {"mm", "hmm", "mhm", "uh", "huh", "okay", "ok", "right", "cool", "nice", "great", "alright", "oh", "ah", "yeah"}


def verdict(text, playing):
    """Python port of BargeIn.verdict (the text check today): backchannel, echo, or a stop."""
    w = words(text)
    if not w or all(x in BACKCHANNELS for x in w):
        return "backchannel"
    spoken = set(words(playing))
    if sum(x in spoken for x in w) >= len(w) * ECHO_SHARE:
        return "echo"
    return "stop"


def asr():
    rows = {r["id"]: r for r in scenes()}
    plan = json.loads((DATA / "windows.json").read_text())
    todo = []
    for k, entry in plan.items():
        sid, name = k.split("|")
        path = str(processed(rows[sid], name))
        for s, j in entry["dips"] + entry["dips-room"]:
            todo.append({"path": path, "start": round(s, 3), "end": round(j, 3)})
        r = rows[sid]
        if r["user"] is not None:
            # How much of the user's words survive each canceller: the whole interruption.
            todo.append({"path": path, "start": r["onset"] - 0.1, "end": r["offset"] + 0.3, "whole": True})
    # And each interruption clean, for a baseline.
    for r in rows.values():
        if r["user"] is not None and r["level"] == "Savi -5 dB":
            todo.append({"path": r["user"]["path"], "start": 0.0, "end": 60.0, "whole": True, "clean": True})
    uniq = {json.dumps(t, sort_keys=True): t for t in todo}
    (DATA / "asr.json").write_text(json.dumps(list(uniq.values())))
    if not (DATA / "asr-out.json").exists():
        run_bench("transcribe", DATA / "asr.json", DATA / "asr-out.json")


def recall(ref, hyp):
    """Share of the user's words that are in the transcript (Morse's own words heard back
    don't count against it, as they do in WER)."""
    from collections import Counter

    r, h = Counter(words(ref)), Counter(words(hyp))
    return sum(min(n, h[w]) for w, n in r.items()) / max(1, sum(r.values()))


def wer(ref, hyp):
    r, h = words(ref), words(hyp)
    d = np.arange(len(h) + 1)
    for i in range(1, len(r) + 1):
        prev, d[0] = d[0], i
        for j in range(1, len(h) + 1):
            cur = min(d[j] + 1, d[j - 1] + 1, prev + (r[i - 1] != h[j - 1]))
            prev, d[j] = d[j], cur
    return d[len(h)] / max(1, len(r))


# ---------------------------------------------------------------- score


def score():
    rows = scenes()
    by_id = {r["id"]: r for r in rows}
    plan = json.loads((DATA / "windows.json").read_text())
    texts = {(t["path"], round(t["start"], 3), round(t["end"], 3)): t["text"] for t in json.loads((DATA / "asr-out.json").read_text())}
    report = {"levels": list(LEVELS), "processings": {}, "speakers": {}, "asr": {}, "costs": {}}
    morse_minutes = {}

    def is_morse_only(r):
        return r["user"] is None

    # 1. Echo left and what the gate does, per processing and level.
    for name in PROCESSINGS:
        for level in LEVELS:
            sel = [r for r in rows if r["level"] == level and wanted(r, name) and f"{r['id']}|{name}" in plan]
            if not sel:
                continue
            alone = [r for r in sel if is_morse_only(r)]
            minutes = sum(r["answer_seconds"] for r in alone) / 60
            morse_minutes[(name, level)] = minutes
            stats = {"morse minutes": round(minutes, 2)}
            # Echo left over the answer, against the user's level (dB).
            left = [rms(read(processed(r, name))[int(r["lead"] * RATE) : int((r["lead"] + r["answer_seconds"]) * RATE)]) for r in alone]
            stats["echo left dB re user"] = round(20 * np.log10(np.median(left) / USER_RMS), 1)
            for floor, dk in (("echo floor (today)", "dips"), ("room floor", "dips-room")):
                false = sum(len(plan[f"{r['id']}|{name}"][dk]) for r in alone)
                stops = sum(
                    verdict(texts.get((str(processed(r, name)), round(s, 3), round(j, 3)), ""), ANSWERS[r["answer"]]) == "stop"
                    for r in alone for s, j in plan[f"{r['id']}|{name}"][dk])
                caught, lat, stopped = 0, [], 0
                users = [r for r in sel if not is_morse_only(r)]
                for r in users:
                    hit = [(s, j) for s, j in plan[f"{r['id']}|{name}"][dk] if r["onset"] - 0.2 <= s <= r["offset"]]
                    if hit:
                        caught += 1
                        lat.append(hit[0][0] + LONG - r["onset"])
                        txt = texts.get((str(processed(r, name)), round(hit[0][0], 3), round(hit[0][1], 3)), "")
                        stopped += verdict(txt, ANSWERS[r["answer"]]) == "stop"
                stats[floor] = {
                    "false dips/min": round(false / minutes, 2),
                    "false stops/min (text check)": round(stops / minutes, 2),
                    "interruptions dipped": f"{caught}/{len(users)}",
                    "interruptions stopped (text check)": f"{stopped}/{len(users)}",
                    "dip ms (median)": int(1000 * np.median(lat)) if lat else None,
                }
            report["processings"].setdefault(name, {})[level] = stats
            print(name, level, json.dumps(stats), flush=True)

    # 2. Speaker checks, per embedding model, on the gate's windows.
    for model in ("campplus", "wespeaker_en_voxceleb_resnet34_LM", "nemo_en_titanet_small"):
        if not (DATA / f"embed-{model}.f32").exists():
            continue
        table, prints = load_embeddings(model)

        def mean_print(paths, full=True):
            vs = []
            for p in paths:
                ks = [k for k in table if k[0] == p]
                ks = [max(ks, key=lambda k: k[2] - k[1])] if full else [min(ks, key=lambda k: k[2] - k[1])]
                vs.append(table[ks[0]])
            v = np.mean(vs, axis=0)
            return v / np.linalg.norm(v)

        morse_print = {v: mean_print(prints[f"morse:{v}"]) for v in MORSE_VOICES}
        user_print = {k.split(":", 1)[1]: mean_print(p) for k, p in prints.items() if k.startswith("user:")}
        user_print_10s = {v: mean_print(prints[f"user:{v}"], full=False) for v in SAY_USERS}
        mrep = {}
        for name in ("apple", "apple+vqe1.3", "vqe1.3 alone"):
            for level in LEVELS:
                sel = [r for r in rows if r["level"] == level and f"{r['id']}|{name}" in plan]
                minutes = morse_minutes.get((name, level))
                if not sel or not minutes:
                    continue
                for w in WINDOWS:
                    for floor in ("echo", "room"):
                        scores = {"user": [], "anti": [], "live": [], "both": []}

                        def feats(r, t):
                            path = str(processed(r, name))
                            e = table.get((path, round(t - w, 3), round(t, 3)))
                            if e is None:
                                return None
                            e = e / (np.linalg.norm(e) + 1e-9)
                            who = str(r["user"]["who"]) if r["user"] else None
                            entry = plan[f"{r['id']}|{name}"]
                            live = table.get((path, round(entry["live"][0], 3), round(entry["live"][1], 3)))
                            f = {"anti": -float(e @ morse_print[r["voice"]])}
                            f["live"] = -float(e @ (live / (np.linalg.norm(live) + 1e-9))) if live is not None else 0.0
                            return e, f, who

                        # Every check time is a decision: Morse-only clips give false accepts;
                        # user clips give the first accept inside the interruption.
                        neg, pos = [], []
                        for r in sel:
                            times = plan[f"{r['id']}|{name}"][f"checks-{w}-{floor}"]
                            if r["user"] is None:
                                # The user isn't there, so score against a user print picked per answer.
                                who = SAY_USERS[r["answer"] % len(SAY_USERS)] if r["answer"] % 2 else librispeech()[r["answer"]]["speaker"]
                                for t in times:
                                    x = feats(r, t)
                                    if x is None:
                                        continue
                                    e, f, _ = x
                                    f["user"] = float(e @ user_print[str(who)])
                                    f["both"] = f["user"] + f["anti"]
                                    neg.append((r["id"], t, f))
                            else:
                                who = str(r["user"]["who"])
                                cand = []
                                for t in times:
                                    if not (r["onset"] + w * 0.5 <= t <= r["offset"] + 0.5):
                                        continue
                                    x = feats(r, t)
                                    if x is None:
                                        continue
                                    e, f, _ = x
                                    f["user"] = float(e @ user_print[who])
                                    if r["user"]["set"] == "say":
                                        f["user10"] = float(e @ user_print_10s[who])
                                    f["both"] = f["user"] + f["anti"]
                                    cand.append((t, f))
                                pos.append((r, cand))
                        res = {}
                        for rule in ("user", "anti", "live", "both"):
                            # Threshold: the lowest that keeps Morse-only false accepts at or
                            # under 0.5 a minute (1.5 s apart at most once), then also at 0.
                            for budget in (0.0, 0.5):
                                # False accepts only fall as the threshold rises: bisect.
                                ths = [-2.0] + sorted({f[rule] for _, _, f in neg}) + [2.0]
                                lo, hi = 0, len(ths) - 1
                                while lo < hi:
                                    mid = (lo + hi) // 2
                                    if false_accepts(neg, rule, ths[mid]) / minutes <= budget + 1e-9:
                                        hi = mid
                                    else:
                                        lo = mid + 1
                                best = ths[lo]
                                caught, lat = 0, []
                                for r, cand in pos:
                                    ok = [t for t, f in cand if f[rule] > best]
                                    if ok:
                                        caught += 1
                                        lat.append(ok[0] - r["onset"])
                                by_set = {}
                                for (r, cand) in pos:
                                    s = r["user"]["set"]
                                    by_set.setdefault(s, [0, 0])
                                    by_set[s][1] += 1
                                    by_set[s][0] += any(f[rule] > best for t, f in cand)
                                res[f"{rule} @{budget}/min"] = {
                                    "threshold": round(best, 3),
                                    "false accepts/min": round(false_accepts(neg, rule, best) / minutes, 2),
                                    "caught": f"{caught}/{len(pos)}",
                                    "by set": {k: f"{a}/{b}" for k, (a, b) in by_set.items()},
                                    "ms from onset (median)": int(1000 * np.median(lat)) if lat else None,
                                }
                        mrep[f"{name} | {level} | {w}s | {floor} floor"] = res
                        print(model, name, level, w, floor, json.dumps({k: (v["caught"], v["false accepts/min"]) for k, v in res.items()}), flush=True)
        report["speakers"][model] = mrep

    # 3. Words that survive each canceller (Parakeet, whole interruptions).
    clean = {t["path"]: t["text"] for t in json.loads((DATA / "asr-out.json").read_text()) if t.get("clean")}
    for name in PROCESSINGS:
        for level in LEVELS:
            sel = [r for r in rows if r["level"] == level and r["user"] and wanted(r, name) and processed(r, name).exists()]
            if not sel:
                continue
            ws, base, kept = [], [], []
            for r in sel:
                path = str(processed(r, name))
                t = texts.get((path, round(r["onset"] - 0.1, 3), round(r["offset"] + 0.3, 3)))
                if t is None:
                    continue
                ws.append(wer(r["user"]["text"], t))
                kept.append(recall(r["user"]["text"], t))
                base.append(wer(r["user"]["text"], clean.get(r["user"]["path"], "")))
            if ws:
                report["asr"].setdefault(name, {})[level] = {"user words heard": round(float(np.mean(kept)), 3), "WER": round(float(np.mean(ws)), 3), "clean WER": round(float(np.mean(base)), 3), "n": len(ws)}
    for f in DATA.glob("*timing*.json"):
        report["costs"][f.stem] = json.loads(f.read_text())
    for f in DATA.glob("embed-*.json"):
        if f.name != "embed.json":
            report["costs"][f.stem] = json.loads(f.read_text())
    RESULTS.mkdir(exist_ok=True)
    (RESULTS / "own-voice.json").write_text(json.dumps(report, indent=1) + "\n")
    print("wrote", RESULTS / "own-voice.json")


def false_accepts(neg, rule, th):
    """Accepts in Morse-only clips, at most one per 1.5 s per clip (a dip lasts that long)."""
    n, last = 0, {}
    for sid, t, f in sorted(neg, key=lambda x: (x[0], x[1])):
        if f[rule] > th and t - last.get(sid, -9) >= RESUME_AFTER:
            n += 1
            last[sid] = t
    return n


STAGES = {"clips": clips, "scenes": scenes, "aec": aec, "windows": windows, "embed": embed, "asr": asr, "score": score}

if __name__ == "__main__":
    wanted_stages = [a for a in sys.argv[1:] if a in STAGES] or []
    if "all" in sys.argv[1:]:
        wanted_stages = list(STAGES)
    for s in wanted_stages:
        STAGES[s]()
