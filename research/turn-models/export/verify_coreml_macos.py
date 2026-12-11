"""Verify exported Core ML (.mlpackage) SAVA models on macOS (Apple Silicon).

Run on Savi's Mac after generating the clips and exporting the .mlpackage files:

    cd research/turn-models/export
    uv sync --python 3.12
    uv pip install torch --index-url https://download.pytorch.org/whl/cpu
    uv pip install inworld-sava
    .venv/bin/python export_sava.py --frames 4
    .venv/bin/python verify_coreml_macos.py

Compares each Core ML model (`fp16` and `int8`) against the PyTorch reference
scores from `../results/per_clip.json` (or live PyTorch if `--live-pytorch` is
passed) on all 320 bake-off clips, reporting:
  - Per-clip score difference (max, mean, p95, p99)
  - AUC and caught / wrong cut-off % at thresholds 0.5, 0.7, and 0.85
  - Measured Apple Silicon latency (p50 / p90 ms per step)
"""

from __future__ import annotations

import argparse
import json
import platform
import subprocess
import sys
import time
from pathlib import Path

import coremltools as ct
import numpy as np
import soundfile as sf


STATE_SPECS = [
    ("frontend", (1, 240), np.float32),
    ("mixer_tail", (1, 1, 513), np.float32),
    ("mamba0_conv", (1, 3, 1280), np.float32),
    ("mamba0_ssm", (1, 16, 64, 128), np.float32),
    ("mamba1_conv", (1, 3, 1280), np.float32),
    ("mamba1_ssm", (1, 16, 64, 128), np.float32),
    ("mamba2_conv", (1, 3, 1280), np.float32),
    ("mamba2_ssm", (1, 16, 64, 128), np.float32),
    ("attn_k", (1, 512, 2, 64), np.float32),
    ("attn_v", (1, 512, 2, 64), np.float32),
    ("vad_k", (1, 512, 2, 64), np.float32),
    ("vad_v", (1, 512, 2, 64), np.float32),
    ("turn_k", (1, 512, 2, 64), np.float32),
    ("turn_v", (1, 512, 2, 64), np.float32),
    ("prev_speech", (1,), np.float32),
    ("frame_offset", (1,), np.int32),
]

COMPUTE_UNITS = {
    "all": ct.ComputeUnit.ALL,
    "cpu_and_ne": ct.ComputeUnit.CPU_AND_NE,
    "cpu_and_gpu": ct.ComputeUnit.CPU_AND_GPU,
    "cpu_only": ct.ComputeUnit.CPU_ONLY,
}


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


def zero_state() -> dict[str, np.ndarray]:
    return {name: np.zeros(shape, dtype=dtype) for name, shape, dtype in STATE_SPECS}


def run_coreml_clip(mlmodel: ct.models.MLModel, wav: np.ndarray, step_samples: int) -> tuple[float, list[float]]:
    state = zero_state()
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
        out = mlmodel.predict(feed)
        step_times.append((time.perf_counter() - t0) * 1000.0)

        turn_prob = out["turn_prob"]  # [1, frames_per_step, 4]
        last_score = float(turn_prob[0, n_real - 1, 0])
        for name, _, dtype in STATE_SPECS:
            state[name] = np.asarray(out[f"next_{name}"], dtype=dtype)

    return last_score, step_times


def chip_name() -> str:
    try:
        return subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip()
    except Exception:
        return platform.machine()


def main():
    if sys.platform != "darwin":
        raise SystemExit("Core ML prediction requires macOS (Apple Silicon). Run this script on a Mac.")

    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=Path, default=Path(__file__).parent.parent / ".data" / "manifest.json")
    parser.add_argument("--ref-json", type=Path, default=Path(__file__).parent.parent / "results" / "per_clip.json")
    parser.add_argument("--artifacts", type=Path, default=Path(__file__).parent / "artifacts")
    parser.add_argument("--compute-units", choices=list(COMPUTE_UNITS), default="all")
    parser.add_argument("--limit", type=int, default=0, help="Optional clip limit for a quick smoke test (0 = all 320)")
    parser.add_argument("--out", type=Path, default=Path(__file__).parent / "results" / "coreml_verification_macos.json")
    args = parser.parse_args()

    if not args.manifest.exists():
        raise SystemExit(
            f"Missing {args.manifest}. Generate the 320 clips first:\n"
            f"  cd {args.manifest.parent.parent} && .venv/bin/python dataset.py"
        )

    manifest = json.loads(args.manifest.read_text())
    ref_rows = {r["id"]: float(r["scores"]["sava"]) for r in json.loads(args.ref_json.read_text())}
    if args.limit > 0:
        manifest = manifest[: args.limit]

    clips_dir = args.manifest.parent
    wavs = []
    labels = np.array([int(r["label"]) for r in manifest], dtype=np.int32)
    is_synth = np.array([r["split"] == "synth_questions" for r in manifest], dtype=bool)
    ref_scores = np.array([ref_rows[r["id"]] for r in manifest], dtype=np.float64)
    for row in manifest:
        wav, sr = sf.read(clips_dir / row["wav"], dtype="float32")
        assert sr == 16000
        if wav.ndim > 1:
            wav = wav.mean(axis=1)
        wavs.append(wav)

    chip = chip_name()
    print(f"Hardware: {chip} | compute_units={args.compute_units} | clips={len(wavs)}")

    candidates = [
        ("coreml_160ms_fp16", args.artifacts / "sava_160ms_fp16.mlpackage", 2560, 160),
        ("coreml_160ms_int8", args.artifacts / "sava_160ms_int8.mlpackage", 2560, 160),
        ("coreml_40ms_fp16", args.artifacts / "sava_40ms_fp16.mlpackage", 640, 40),
        ("coreml_40ms_int8", args.artifacts / "sava_40ms_int8.mlpackage", 640, 40),
    ]
    results = []
    for name, path, step_samples, step_ms in candidates:
        if not path.exists():
            continue
        size_mb = round(sum(p.stat().st_size for p in path.rglob("*") if p.is_file()) / 1e6, 2)
        print(f"\nLoading {name} ({size_mb} MB)...")
        mlmodel = ct.models.MLModel(str(path), compute_units=COMPUTE_UNITS[args.compute_units])
        run_coreml_clip(mlmodel, wavs[0], step_samples)  # warmup

        scores = []
        times = []
        for wav in wavs:
            p, ts = run_coreml_clip(mlmodel, wav, step_samples)
            scores.append(p)
            times.extend(ts)
        scores_arr = np.array(scores, dtype=np.float64)
        diffs = np.abs(scores_arr - ref_scores)

        row = {
            "name": name,
            "step_ms": step_ms,
            "size_mb": size_mb,
            "max_abs_diff": float(np.max(diffs)),
            "mean_abs_diff": float(np.mean(diffs)),
            "p95_abs_diff": float(np.percentile(diffs, 95)),
            "p99_abs_diff": float(np.percentile(diffs, 99)),
            "apple_silicon_step_ms_p50": round(float(np.percentile(times, 50)), 2),
            "apple_silicon_step_ms_p90": round(float(np.percentile(times, 90)), 2),
            "all_320": {
                "auc": round(compute_auc(labels, scores_arr), 4),
                "t0.5": at_threshold(labels, scores_arr, 0.5),
                "t0.7": at_threshold(labels, scores_arr, 0.7),
                "t0.85": at_threshold(labels, scores_arr, 0.85),
            },
            "synth_120": {
                "auc": round(compute_auc(labels[is_synth], scores_arr[is_synth]), 4),
                "t0.5": at_threshold(labels[is_synth], scores_arr[is_synth], 0.5),
                "t0.7": at_threshold(labels[is_synth], scores_arr[is_synth], 0.7),
                "t0.85": at_threshold(labels[is_synth], scores_arr[is_synth], 0.85),
            }
            if is_synth.any()
            else None,
        }
        results.append(row)
        print(
            f"  max_diff={row['max_abs_diff']:.4f} | mean_diff={row['mean_abs_diff']:.4f} | "
            f"p50={row['apple_silicon_step_ms_p50']} ms / p90={row['apple_silicon_step_ms_p90']} ms per {step_ms}ms step"
        )
        for split_key in ("all_320", "synth_120"):
            sp = row[split_key]
            if not sp:
                continue
            print(
                f"  [{split_key}] AUC={sp['auc']:.4f} | "
                f"@0.5 {sp['t0.5']['caught_pct']}%/{sp['t0.5']['cutoff_pct']}% | "
                f"@0.7 {sp['t0.7']['caught_pct']}%/{sp['t0.7']['cutoff_pct']}% | "
                f"@0.85 {sp['t0.85']['caught_pct']}%/{sp['t0.85']['cutoff_pct']}%"
            )

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps({"hardware": chip, "compute_units": args.compute_units, "clips": len(wavs), "variants": results}, indent=2)
        + "\n"
    )
    print(f"\nSaved {args.out}")


if __name__ == "__main__":
    main()
