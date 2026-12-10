"""Verify exported ONNX models against PyTorch SAVA on all 320 bake-off clips.

Compares:
  - PyTorch reference (inworld/sava `sava.Session`)
  - sava_40ms_fp32.onnx  (1-frame = 40 ms = 640 samples/call)
  - sava_40ms_int8.onnx  (dynamic int8 quantized)
  - sava_160ms_fp32.onnx (4-frame = 160 ms = 2,560 samples/call)
  - sava_160ms_int8.onnx (dynamic int8 quantized)

Reports per-clip score differences (max, mean, p95, p99), AUC, caught/cut-off
rates at thresholds 0.5, 0.7, and 0.85 (all 320 clips + synth_questions 120),
and single-thread Intel Xeon CPU step latency.
"""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

import numpy as np
import onnxruntime as ort
import soundfile as sf
import torch

from inworld import sava
from export_sava import STATE_NAMES, make_zero_state


def compute_auc(labels: np.ndarray, scores: np.ndarray) -> float:
    pos = scores[labels == 1]
    neg = scores[labels == 0]
    if len(pos) == 0 or len(neg) == 0:
        return 0.0
    diff = pos[:, None] - neg[None, :]
    return float((np.sum(diff > 0) + 0.5 * np.sum(diff == 0)) / (len(pos) * len(neg)))


def at_threshold(labels: np.ndarray, scores: np.ndarray, t: float) -> dict:
    pos = labels == 1
    neg = labels == 0
    return {
        "caught_pct": round(100.0 * float(np.mean(scores[pos] >= t)), 2),
        "cutoff_pct": round(100.0 * float(np.mean(scores[neg] >= t)), 2),
    }


def make_ort_session(onnx_path: Path) -> ort.InferenceSession:
    so = ort.SessionOptions()
    so.intra_op_num_threads = 1
    so.inter_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    return ort.InferenceSession(str(onnx_path), sess_options=so, providers=["CPUExecutionProvider"])


def zero_np_state() -> dict[str, np.ndarray]:
    tensors = make_zero_state()
    return {name: t.numpy().copy() for name, t in zip(STATE_NAMES, tensors, strict=True)}


def run_onnx_clip(
    sess: ort.InferenceSession,
    wav: np.ndarray,
    step_samples: int,
) -> tuple[float, list[float]]:
    """Run an ONNX streaming model on one 16 kHz mono clip.

    For step_samples=640 (40 ms), steps every whole 40 ms frame in the clip —
    matching `sava.Session.push()` with zero padding.
    For step_samples=2560 (160 ms), steps every whole 160 ms chunk; if 1..3
    whole 40 ms frames remain at the end, right-pads to 2,560 samples and reads
    the score at index `rem_frames - 1` (the exact last real frame).
    """
    state = zero_np_state()
    out_names = [o.name for o in sess.get_outputs()]
    step_times: list[float] = []
    last_score = 0.0

    total_frames = len(wav) // 640
    if total_frames == 0:
        return 0.0, []

    frames_per_step = step_samples // 640
    for f0 in range(0, total_frames, frames_per_step):
        n_real = min(frames_per_step, total_frames - f0)
        chunk = np.zeros((1, step_samples), dtype=np.float32)
        s0 = f0 * 640
        chunk[0, : n_real * 640] = wav[s0 : s0 + n_real * 640]

        feed = {"pcm": chunk, **state}
        t0 = time.perf_counter()
        outs = sess.run(out_names, feed)
        step_times.append((time.perf_counter() - t0) * 1000.0)

        turn_prob = outs[1]  # [1, frames_per_step, 4]
        last_score = float(turn_prob[0, n_real - 1, 0])
        for i, name in enumerate(STATE_NAMES):
            state[name] = outs[2 + i]

    return last_score, step_times


def run_pytorch_clip(model, wav: np.ndarray) -> tuple[float, list[float]]:
    sess = sava.Session(model)
    step_times: list[float] = []
    turn_vals: list[float] = []
    for pos in range(0, len(wav), 2560):
        t0 = time.perf_counter()
        frames = sess.push(wav[pos : pos + 2560])
        step_times.append((time.perf_counter() - t0) * 1000.0)
        if len(frames.turn):
            turn_vals.extend(frames.turn.tolist())
    return (float(turn_vals[-1]) if turn_vals else 0.0), step_times


def summarize_variant(
    name: str,
    scores: np.ndarray,
    ref_scores: np.ndarray,
    labels: np.ndarray,
    is_synth: np.ndarray,
    step_times: list[float],
    size_mb: float | None,
    step_ms: int,
) -> dict:
    diffs = np.abs(scores - ref_scores)
    res = {
        "name": name,
        "step_ms": step_ms,
        "size_mb": size_mb,
        "max_abs_diff": float(np.max(diffs)),
        "mean_abs_diff": float(np.mean(diffs)),
        "p95_abs_diff": float(np.percentile(diffs, 95)),
        "p99_abs_diff": float(np.percentile(diffs, 99)),
        "xeon_step_ms_p50": round(float(np.percentile(step_times, 50)), 2) if step_times else 0.0,
        "xeon_step_ms_p90": round(float(np.percentile(step_times, 90)), 2) if step_times else 0.0,
        "all_320": {
            "auc": round(compute_auc(labels, scores), 4),
            "t0.5": at_threshold(labels, scores, 0.5),
            "t0.7": at_threshold(labels, scores, 0.7),
            "t0.85": at_threshold(labels, scores, 0.85),
        },
        "synth_120": {
            "auc": round(compute_auc(labels[is_synth], scores[is_synth]), 4),
            "t0.5": at_threshold(labels[is_synth], scores[is_synth], 0.5),
            "t0.7": at_threshold(labels[is_synth], scores[is_synth], 0.7),
            "t0.85": at_threshold(labels[is_synth], scores[is_synth], 0.85),
        },
    }
    return res


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path(__file__).parent.parent / ".data" / "manifest.json",
    )
    parser.add_argument(
        "--artifacts",
        type=Path,
        default=Path(__file__).parent / "artifacts",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=Path(__file__).parent / "results" / "onnx_verification.json",
    )
    args = parser.parse_args()

    manifest = json.loads(args.manifest.read_text())
    clips_dir = args.manifest.parent
    wavs: list[np.ndarray] = []
    labels = np.array([int(r["label"]) for r in manifest], dtype=np.int32)
    is_synth = np.array([r["split"] == "synth_questions" for r in manifest], dtype=bool)
    for row in manifest:
        wav, sr = sf.read(clips_dir / row["wav"], dtype="float32")
        assert sr == 16000
        if wav.ndim > 1:
            wav = wav.mean(axis=1)
        wavs.append(wav)
    print(f"Loaded {len(wavs)} clips ({int(is_synth.sum())} synth_questions, {int((~is_synth).sum())} human_public)")

    torch.set_num_threads(1)
    print("Running PyTorch reference (inworld/sava)...")
    pt_model = sava.load("inworld/sava", device="cpu").eval()
    run_pytorch_clip(pt_model, wavs[0])  # warmup
    pt_scores = []
    pt_times = []
    for wav in wavs:
        p, ts = run_pytorch_clip(pt_model, wav)
        pt_scores.append(p)
        pt_times.extend(ts)
    pt_scores_arr = np.array(pt_scores, dtype=np.float64)

    summary = []
    summary.append(
        summarize_variant(
            "pytorch_bf16_ref",
            pt_scores_arr,
            pt_scores_arr,
            labels,
            is_synth,
            pt_times,
            51.1,
            160,
        )
    )

    variants = [
        ("onnx_160ms_fp32", args.artifacts / "sava_160ms_fp32.onnx", 2560, 160),
        ("onnx_160ms_int8_woq", args.artifacts / "sava_160ms_int8.onnx", 2560, 160),
        ("onnx_40ms_fp32", args.artifacts / "sava_40ms_fp32.onnx", 640, 40),
        ("onnx_40ms_int8_woq", args.artifacts / "sava_40ms_int8.onnx", 640, 40),
    ]
    for name, path, step_samples, step_ms in variants:
        if not path.exists():
            print(f"Skipping missing {path}")
            continue
        size_mb = round(path.stat().st_size / 1e6, 2)
        print(f"Running {name} ({size_mb} MB)...")
        sess = make_ort_session(path)
        run_onnx_clip(sess, wavs[0], step_samples)  # warmup
        scores = []
        times = []
        for wav in wavs:
            p, ts = run_onnx_clip(sess, wav, step_samples)
            scores.append(p)
            times.extend(ts)
        scores_arr = np.array(scores, dtype=np.float64)
        s = summarize_variant(name, scores_arr, pt_scores_arr, labels, is_synth, times, size_mb, step_ms)
        summary.append(s)
        print(
            f"  {name}: max_diff={s['max_abs_diff']:.2e}, mean_diff={s['mean_abs_diff']:.2e}, "
            f"p50={s['xeon_step_ms_p50']} ms/{step_ms}ms, "
            f"all320 AUC={s['all_320']['auc']}, synth120 AUC={s['synth_120']['auc']}"
        )

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps({"clips": len(wavs), "variants": summary}, indent=2) + "\n")
    print(f"\nSaved {args.out}")


if __name__ == "__main__":
    main()
