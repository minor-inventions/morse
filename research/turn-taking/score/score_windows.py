"""Score the windows `turn-bench mine` saves (TURN_DUMP) with other end-of-turn models.

Each .wav in the folder is one pause in one of Savi's recorded questions, exactly the audio
Smart Turn is asked about there (16 kHz mono, up to 8 s ending 0.2 s into the pause).
Writes {model: {window key: probability}} as JSON, which `turn-bench mine` reads back with
TURN_SCORES and TURN_MODEL, so every model goes through the same listening and scoring.

Models (both Apache-2.0; weights from Hugging Face, cached under ~/.cache/huggingface):
  sava  Inworld SAVA (inworld/sava), streamed in 160 ms pushes; the last frame's turn score.
  haku  Haku Machiwake (ShahirHF/haku-machiwake), fp32 ONNX with its own preprocessing.
Runs and timings follow research/turn-models/benchmark.py (saviii/morse#141).

  python score_windows.py <windows folder> <out.json> [sava] [haku]

The audio never leaves the Mac; only the scores file is written.
"""

import json
import sys
import time
from pathlib import Path

import numpy as np
import soundfile as sf

SR = 16000
HERE = Path(__file__).parent
# The Hugging Face revisions scored on 2026-12-10. Haku's preprocessing is Python from its
# repo that this script imports and runs, so it's pinned rather than taken from main.
HAKU_REVISION = "fdf0f811b7479535046ab1ba25f4eed9b82931e7"
SAVA_REVISION = "1beae7c1dd0df6b0f92030644fc905eb087dc6a0"


def sava_scorer():
    import torch
    from inworld import sava

    torch.set_num_threads(1)
    # Its code is the pinned inworld-sava package; the Hub gives only the weights (data,
    # nothing run). `sava.load` takes no revision; SAVA_REVISION is the one scored.
    model = sava.load("inworld/sava", device="cpu")

    def score(wav: np.ndarray) -> float:
        session = sava.Session(model)
        turn: list[float] = []
        for pos in range(0, len(wav), 2560):
            frames = session.push(wav[pos : pos + 2560])
            if len(frames.turn):
                turn.extend(frames.turn.tolist())
        return float(turn[-1]) if turn else 0.0

    return score


def haku_scorer():
    import onnxruntime as ort
    from huggingface_hub import hf_hub_download

    folder = HERE / ".models" / "haku"
    model = hf_hub_download("ShahirHF/haku-machiwake", "onnx/eot_model.onnx", revision=HAKU_REVISION, local_dir=str(folder))
    mel = np.load(hf_hub_download("ShahirHF/haku-machiwake", "mel.npz", revision=HAKU_REVISION, local_dir=str(folder)))
    hf_hub_download("ShahirHF/haku-machiwake", "eot_preprocess.py", revision=HAKU_REVISION, local_dir=str(folder))
    sys.path.insert(0, str(folder))
    import eot_preprocess  # noqa: E402

    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    options.inter_op_num_threads = 1
    session = ort.InferenceSession(model, options, providers=["CPUExecutionProvider"])

    def score(wav: np.ndarray) -> float:
        inputs = eot_preprocess.preprocess(wav, mel["mel_window"], mel["mel_filters"])
        return float(session.run(["prob"], inputs)[0].reshape(-1)[0])

    return score


def main() -> None:
    folder, out = Path(sys.argv[1]), Path(sys.argv[2])
    names = sys.argv[3:] or ["sava"]
    makers = {"sava": sava_scorer, "haku": haku_scorer}
    windows = sorted(folder.glob("*.wav"))
    print(f"{len(windows)} windows")
    results: dict[str, dict[str, float]] = json.loads(out.read_text()) if out.exists() else {}
    for name in names:
        score = makers[name]()
        scores: dict[str, float] = {}
        times: list[float] = []
        for path in windows:
            wav, rate = sf.read(path, dtype="float32")
            assert rate == SR, path
            started = time.perf_counter()
            scores[path.stem] = round(score(wav), 5)
            times.append((time.perf_counter() - started) * 1000)
        results[name] = scores
        print(f"{name}: {len(scores)} scored, whole window p50 {np.percentile(times, 50):.0f} ms")
    out.write_text(json.dumps(results, indent=1, sort_keys=True))


if __name__ == "__main__":
    main()
