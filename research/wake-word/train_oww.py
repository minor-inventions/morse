"""Train a small "hey Morse" / "Morse" head on openWakeWord's frozen embeddings.

    research/wake-word/.venv/bin/python -I research/wake-word/train_oww.py

This is NOT openWakeWord's official recipe (that one generates ~100k Piper TTS clips and
uses ~2,000 h of CC BY-NC-SA negative features, and runs on Linux). It's the cheapest
version that runs on this Mac in minutes, to see whether the family can learn the
phrase at all:

- positives: the TRAIN-voice `say` clips (15 voices x 3 rates x 4 noise conditions),
  the embedding windows that end just after the phrase;
- negatives: TRAIN-voice near-misses, the windows before the phrase ends, the other
  phrase where it doesn't contain this one, and LibriSpeech dev-clean (never test-clean).

Scored only on TEST voices and test-clean, so nothing it's scored on was trained on.
Writes .data/models/oww-hey.pkl and oww-morse.pkl.
"""

import json
import pickle
import sys
from pathlib import Path

import numpy as np
from sklearn.neural_network import MLPClassifier

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bench  # noqa: E402

rng = np.random.default_rng(3)
features = None


def windows(audio: np.ndarray):
    """(times, flattened 16x96 windows) for a clip."""
    global features
    if features is None:
        import openwakeword.utils as owu

        features = owu.AudioFeatures(inference_framework="onnx")
    audio, pad = bench.lead_in(audio)
    pcm = np.clip(audio * 32767, -32768, 32767).astype(np.int16)
    emb = features._get_embeddings(pcm)
    if len(emb) < 16:
        return np.zeros(0), np.zeros((0, 16 * 96), np.float32)
    w = np.stack([emb[i - 15 : i + 1].reshape(-1) for i in range(15, len(emb))]).astype(np.float32)
    times = 0.775 + 0.08 * np.arange(15, len(emb)) - pad
    return times, w


def main() -> None:
    train = [m for m in bench.manifest() if m["split"] == "train"]
    cache = {m["file"]: windows(bench.load(bench.TESTSET / m["file"])) for m in train}
    print("train clips embedded:", len(cache), file=sys.stderr)

    libri = []
    for f in bench.stream_files("dev-clean"):
        _, w = windows(bench.load(f))
        libri.append(w[rng.choice(len(w), size=min(len(w), 1500), replace=False)])
    libri = np.concatenate(libri)
    print("dev-clean negative windows:", len(libri), file=sys.stderr)

    for phrase in ("hey", "morse"):
        pos, neg = [], [libri]
        for m in train:
            times, w = cache[m["file"]]
            if len(w) == 0:
                continue
            target = m["kind"] == f"pos_{phrase}" or (phrase == "morse" and m["kind"] == "pos_hey")
            if target:
                end = m["phraseEnd"]
                pos.append(w[(times >= end - 0.05) & (times <= end + 0.35)])
                neg.append(w[times < end - 0.3])
            elif m["kind"] == "near" and phrase == "morse" and "Morse" in m["text"]:
                continue  # "Morse code" really does contain the word
            else:
                neg.append(w)
        pos, neg = np.concatenate(pos), np.concatenate(neg)
        x = np.concatenate([np.repeat(pos, 20, axis=0), neg])
        y = np.concatenate([np.ones(len(pos) * 20), np.zeros(len(neg))])
        print(f"{phrase}: {len(pos)} positive windows (x20), {len(neg)} negative", file=sys.stderr)
        clf = MLPClassifier(hidden_layer_sizes=(64, 32), alpha=1e-3, max_iter=60, early_stopping=True, random_state=0)
        clf.fit(x, y)
        with open(bench.DATA / "models" / f"oww-{phrase}.pkl", "wb") as f:
            pickle.dump(clf, f)
        print(f"{phrase}: saved; validation score {clf.best_validation_score_:.4f}", file=sys.stderr)


if __name__ == "__main__":
    main()
