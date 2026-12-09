"""Run wake-word detectors over the test set and LibriSpeech, and score them.

    PY=research/wake-word/.venv/bin/python
    $PY -I research/wake-word/bench.py prep                 # LibriSpeech chapters -> 16 kHz WAV streams
    $PY -I research/wake-word/bench.py run sherpa           # or oww-hey, oww-morse, oww-jarvis
    $PY -I research/wake-word/bench.py cpu sherpa           # CPU per audio second, as fast as it goes
    $PY -I research/wake-word/bench.py live sherpa 300      # real time: CPU, energy, wakeups, memory
    $PY -I research/wake-word/bench.py score                # tables from every results file

Each `run` writes .data/results/<detector>.json:
    clips:   {file: [[seconds, score], ...]}   score over time for each test clip
    streams: {name: {"seconds": s, "peaks": [[seconds, score], ...]}}   LibriSpeech
Detectors that only report hits (sherpa, Parakeet) give score 1.0 at each hit. The Swift
Parakeet runner (research/wake-word/parakeet) writes the same format.
"""

import json
import resource
import sys
import time
from pathlib import Path

import numpy as np
import soundfile as sf

HERE = Path(__file__).resolve().parent
DATA = HERE / ".data"
TESTSET = DATA / "testset"
STREAMS = DATA / "streams"
RESULTS = DATA / "results"
RATE = 16000
SHERPA = DATA / "models" / "sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01"
REFRACTORY = 2.0  # seconds: hits closer than this count once


def load(path: Path) -> np.ndarray:
    audio, sr = sf.read(path, dtype="float32")
    assert sr == RATE, path
    return audio


def manifest() -> list:
    return json.loads((TESTSET / "manifest.json").read_text())


def stream_files(split: str = "test-clean") -> list:
    return sorted((STREAMS / split).glob("*.wav"))


# ---------------------------------------------------------------- prep


def prep() -> None:
    """One WAV per LibriSpeech chapter (a few minutes of one reader, utterances back to back)."""
    for split in ("test-clean", "dev-clean"):
        root = DATA / "librispeech" / "LibriSpeech" / split
        if not root.exists():
            print(f"missing {root}; run get-librispeech.sh first")
            continue
        out = STREAMS / split
        out.mkdir(parents=True, exist_ok=True)
        total = 0.0
        for chapter in sorted(p for p in root.glob("*/*") if p.is_dir()):
            parts = [load(f) for f in sorted(chapter.glob("*.flac"))]
            audio = np.concatenate(parts)
            sf.write(out / f"{chapter.parent.name}-{chapter.name}.wav", audio, RATE, subtype="PCM_16")
            total += len(audio) / RATE
        print(f"{split}: {total / 3600:.2f} h")


# ---------------------------------------------------------------- detectors


def lead_in(audio: np.ndarray, seconds: float = 2.0):
    """openWakeWord's first score needs ~2 s of audio (0.775 s per embedding plus 16 of them),
    which a live stream always has. Short clips get that much of their own first second
    (silence or noise) in front, and times are shifted back. Returns (audio, seconds added)."""
    head = audio[:RATE]
    reps = int(np.ceil(seconds * RATE / len(head)))
    pad = np.tile(head, reps)[: int(seconds * RATE)]
    return np.concatenate([pad, audio]), seconds


class OWW:
    """openWakeWord: shared mel + embedding models, then a small head on 16 x 96 embeddings."""

    def __init__(self, head: str):
        import openwakeword
        import openwakeword.utils as owu

        self.features = owu.AudioFeatures(inference_framework="onnx")
        models = Path(openwakeword.__file__).parent / "resources" / "models"
        if head == "jarvis":
            import onnxruntime as ort

            session = ort.InferenceSession(str(models / "hey_jarvis_v0.1.onnx"), providers=["CPUExecutionProvider"])
            name = session.get_inputs()[0].name
            # The released heads take one window at a time.
            self.predict = lambda windows: np.array(
                [session.run(None, {name: w[None].astype(np.float32)})[0].reshape(-1)[0] for w in windows]
            )
        else:
            import pickle

            with open(DATA / "models" / f"oww-{head}.pkl", "rb") as f:
                clf = pickle.load(f)
            self.predict = lambda windows: clf.predict_proba(windows.reshape(len(windows), -1))[:, 1]

    def scores(self, audio: np.ndarray) -> list:
        audio, pad = lead_in(audio)
        pcm = np.clip(audio * 32767, -32768, 32767).astype(np.int16)
        emb = self.features._get_embeddings(pcm)
        if len(emb) < 16:
            return []
        windows = np.stack([emb[i - 15 : i + 1] for i in range(15, len(emb))])
        out = []
        for start in range(0, len(windows), 4096):
            out.extend(self.predict(windows[start : start + 4096]).tolist())
        # Embedding k covers audio up to ~0.775 s + 0.08 s * k (checked on 1, 2 and 3 s inputs).
        return [[round(0.775 + 0.08 * (k + 15) - pad, 3), round(float(s), 4)] for k, s in enumerate(out)]


class Sherpa:
    """sherpa-onnx open-vocabulary keyword spotter: the phrase as BPE tokens, no training."""

    # "heyv"/"morsev" add spellings the model hears "Morse" as (MORS, MOORS, MORES): each
    # line is one way to spot the same phrase.
    TOKENS = {
        "hey": ["▁HE Y ▁MO R SE"],
        "morse": ["▁MO R SE"],
        "heyv": ["▁HE Y ▁MO R SE", "▁HE Y ▁MO R S", "▁HE Y ▁MO OR S", "▁HE Y ▁MORE S"],
        "morsev": ["▁MO R SE", "▁MO R S", "▁MO OR S", "▁MORE S"],
    }

    def __init__(self, phrase: str, threshold: float, boost: float):
        import sherpa_onnx

        kw = DATA / "models" / f"sherpa-{phrase}-{threshold}-{boost}.txt"
        kw.write_text("".join(f"{t} :{boost} #{threshold} @{phrase}\n" for t in self.TOKENS[phrase]))
        m = SHERPA
        self.spotter = sherpa_onnx.KeywordSpotter(
            tokens=str(m / "tokens.txt"),
            encoder=str(m / "encoder-epoch-12-avg-2-chunk-16-left-64.int8.onnx"),
            decoder=str(m / "decoder-epoch-12-avg-2-chunk-16-left-64.int8.onnx"),
            joiner=str(m / "joiner-epoch-12-avg-2-chunk-16-left-64.int8.onnx"),
            keywords_file=str(kw),
            num_threads=1,
            provider="cpu",
        )

    def scores(self, audio: np.ndarray) -> list:
        stream = self.spotter.create_stream()
        hits = []
        chunk = 1600  # 100 ms, as a mic callback would deliver
        fed = 0
        tail = np.zeros(int(0.5 * RATE), np.float32)
        for start in range(0, len(audio) + len(tail), chunk):
            piece = np.concatenate([audio, tail])[start : start + chunk] if start + chunk > len(audio) else audio[start : start + chunk]
            stream.accept_waveform(RATE, piece)
            fed += len(piece)
            while self.spotter.is_ready(stream):
                self.spotter.decode_stream(stream)
                if self.spotter.get_result(stream):
                    hits.append([round(fed / RATE, 3), 1.0])
                    self.spotter.reset_stream(stream)
        return hits


def one_thread():
    """ONNX Runtime on one thread with no spin-waiting, as a background listener should run
    (its default thread pool spins between steps and showed ~65% of a core for 1 ms of work)."""
    from onnxruntime import SessionOptions

    options = SessionOptions()
    options.intra_op_num_threads = 1
    options.inter_op_num_threads = 1
    options.add_session_config_entry("session.intra_op.allow_spinning", "0")
    return options


class LiveKit:
    """LiveKit WakeWord: one stateful ONNX model per phrase, 80 ms per step (Apache-2.0)."""

    def __init__(self, model: str):
        self.path = DATA / "models" / "livekit" / f"{model}.onnx"
        self.model = self.fresh()

    def fresh(self):
        from livekit.wakeword import WakeWordModel

        return WakeWordModel(models=[str(self.path)], sess_options=one_thread())

    def scores(self, audio: np.ndarray) -> list:
        self.model = self.fresh()  # fresh state per clip
        out = []
        for start in range(0, len(audio) - 1279, 1280):
            score = max(self.model.predict(audio[start : start + 1280]).values())
            out.append([round((start + 1280) / RATE, 3), round(float(score), 4)])
        return out


class Null:
    """No detector: the harness alone (wake every 100 ms, slice the audio), to subtract."""

    def scores(self, audio: np.ndarray) -> list:
        return []


def detector(name: str):
    if name == "none":
        return Null()
    if name.startswith("lk-"):
        return LiveKit(name[3:])
    if name.startswith("oww-"):
        return OWW(name[4:])
    if name.startswith("sherpa"):
        # sherpa-<phrase>-<threshold>-<boost>, e.g. sherpa-hey-0.25-1.0
        _, phrase, threshold, boost = name.split("-")
        return Sherpa(phrase, float(threshold), float(boost))
    raise SystemExit(f"unknown detector {name}")


def peaks(series: list, floor: float = 0.05) -> list:
    """Local maxima above `floor`, at least REFRACTORY apart (keeps the higher)."""
    out = []
    for t, s in series:
        if s < floor:
            continue
        if out and t - out[-1][0] < REFRACTORY:
            if s > out[-1][1]:
                out[-1] = [t, s]
            continue
        out.append([t, s])
    return out


def run(name: str, limit_streams: int | None = None) -> None:
    det = detector(name)
    RESULTS.mkdir(parents=True, exist_ok=True)
    result = {"detector": name, "clips": {}, "streams": {}}
    clips = [m for m in manifest() if m["split"] == "test"]
    started = time.time()
    for m in clips:
        result["clips"][m["file"]] = det.scores(load(TESTSET / m["file"]))
    print(f"{name}: {len(clips)} clips in {time.time() - started:.0f} s", file=sys.stderr)
    files = stream_files()[:limit_streams]
    started = time.time()
    audio_seconds = 0.0
    for f in files:
        audio = load(f)
        audio_seconds += len(audio) / RATE
        result["streams"][f.stem] = {"seconds": len(audio) / RATE, "peaks": peaks(det.scores(audio))}
    print(f"{name}: {audio_seconds / 3600:.2f} h of LibriSpeech in {time.time() - started:.0f} s", file=sys.stderr)
    (RESULTS / f"{name}.json").write_text(json.dumps(result))


# ---------------------------------------------------------------- cpu and memory


def cpu(name: str) -> None:
    """CPU time per second of audio, fed in 100 ms chunks the way a mic would, plus peak memory.

    Runs over 10 minutes of quiet-room noise and 10 minutes of LibriSpeech speech. Faster
    than real time, so CPU seconds / audio seconds is the share of one core it would use
    listening live.
    """
    before_rss = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    det = detector(name)
    out = {"detector": name}
    for label, audio in (
        ("quiet", load(TESTSET / "idle-room.wav")),
        ("speech", np.concatenate([load(f) for f in stream_files()[:4]])[: 600 * RATE]),
    ):
        r0 = resource.getrusage(resource.RUSAGE_SELF)
        if isinstance(det, OWW):
            # Streaming: openWakeWord's own Model.predict path, 80 ms at a time.
            det.features.reset()
            pcm = np.clip(audio * 32767, -32768, 32767).astype(np.int16)
            for start in range(0, len(pcm) - 1280, 1280):
                det.features(pcm[start : start + 1280])
                emb = det.features.get_features(16)
                det.predict(emb)
        else:
            det.scores(audio)
        r1 = resource.getrusage(resource.RUSAGE_SELF)
        cpu_s = (r1.ru_utime - r0.ru_utime) + (r1.ru_stime - r0.ru_stime)
        out[label] = {"audioSeconds": len(audio) / RATE, "cpuSeconds": round(cpu_s, 2),
                      "percentOfOneCore": round(100 * cpu_s / (len(audio) / RATE), 3)}
    out["peakMemoryMB"] = round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1_048_576, 1)
    out["baselineMemoryMB"] = round(before_rss / 1_048_576, 1)
    RESULTS.mkdir(parents=True, exist_ok=True)
    (RESULTS / f"cpu-{name}.json").write_text(json.dumps(out, indent=1))
    print(json.dumps(out, indent=1))


def usage() -> dict:
    """This process's counters from proc_pid_rusage (RUSAGE_INFO_V6). Energy is ri_energy_nj
    (the kernel's estimate of the energy this process's CPU time cost); ri_billed_energy, an
    older field, stayed near zero here. Wakeups are interrupt wakeups."""
    import ctypes
    import os

    libproc = ctypes.CDLL("/usr/lib/libproc.dylib")
    buf = (ctypes.c_uint64 * 64)()
    assert libproc.proc_pid_rusage(os.getpid(), 6, ctypes.byref(buf)) == 0
    f = list(buf)[2:]  # after the 16-byte uuid
    tb = ctypes.CDLL("/usr/lib/libSystem.dylib")

    class Timebase(ctypes.Structure):
        _fields_ = [("numer", ctypes.c_uint32), ("denom", ctypes.c_uint32)]

    t = Timebase()
    tb.mach_timebase_info(ctypes.byref(t))
    ticks = t.numer / t.denom
    return {"cpuNs": (f[0] + f[1]) * ticks, "wakeups": f[3], "footprint": f[7], "peakFootprint": f[28], "energyNj": f[40]}


def live(name: str, seconds: int) -> None:
    """Listen in real time: audio handed over every 100 ms (80 ms for the 80 ms engines), as a
    mic callback would, then sleep until the next chunk is due. CPU, idle wakeups and the
    kernel's energy estimate for this process over `seconds` of quiet room, then `seconds`
    of LibriSpeech. Mic capture itself (coreaudiod) isn't in these numbers."""
    det = detector(name)
    step = 1280 if isinstance(det, (OWW, LiveKit)) else 1600
    out = {"detector": name, "chunkMs": step * 1000 // RATE}
    talk = np.concatenate([load(f) for f in stream_files()[4:8]])
    for label, audio in (("quiet", load(TESTSET / "idle-room.wav")), ("speech", talk)):
        audio = audio[: seconds * RATE]
        if isinstance(det, OWW):
            det.features.reset()
            pcm = np.clip(audio * 32767, -32768, 32767).astype(np.int16)
            process = lambda chunk: det.predict(  # noqa: E731
                (det.features(chunk), det.features.get_features(16))[1])
            chunks = (pcm[i : i + step] for i in range(0, len(pcm) - step + 1, step))
        elif isinstance(det, LiveKit):
            process = det.fresh().predict
            chunks = (audio[i : i + step] for i in range(0, len(audio) - step + 1, step))
        elif isinstance(det, Null):
            process = lambda chunk: None  # noqa: E731
            chunks = (audio[i : i + step] for i in range(0, len(audio) - step + 1, step))
        else:
            stream = det.spotter.create_stream()

            def process(chunk):
                stream.accept_waveform(RATE, chunk)
                while det.spotter.is_ready(stream):
                    det.spotter.decode_stream(stream)
                    if det.spotter.get_result(stream):
                        det.spotter.reset_stream(stream)

            chunks = (audio[i : i + step] for i in range(0, len(audio) - step + 1, step))
        u0, wall0 = usage(), time.monotonic()
        due = wall0
        for chunk in chunks:
            process(chunk)
            due += step / RATE
            pause = due - time.monotonic()
            if pause > 0:
                time.sleep(pause)
        u1, wall = usage(), time.monotonic() - wall0
        out[label] = {
            "seconds": round(wall, 1),
            "cpuPercent": round(100 * (u1["cpuNs"] - u0["cpuNs"]) / (wall * 1e9), 3),
            "milliwatts": round((u1["energyNj"] - u0["energyNj"]) / wall / 1e6, 2),
            "wakeupsPerSecond": round((u1["wakeups"] - u0["wakeups"]) / wall, 1),
        }
    out["footprintMB"] = round(usage()["footprint"] / 1_048_576, 1)
    out["peakFootprintMB"] = round(usage()["peakFootprint"] / 1_048_576, 1)
    RESULTS.mkdir(parents=True, exist_ok=True)
    (RESULTS / f"live-{name}.json").write_text(json.dumps(out, indent=1))
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "prep":
        prep()
    elif command == "run":
        run(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else None)
    elif command == "cpu":
        cpu(sys.argv[2])
    elif command == "live":
        live(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 300)
    elif command == "score":
        sys.path.insert(0, str(HERE))
        from score import main as score_main

        score_main(sys.argv[2:])
    else:
        print(__doc__)
