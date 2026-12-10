"""Run the end-of-turn model bake-off across all 320 clips on single-thread CPU.

Models evaluated:
  1. smart_turn_v3.2      (pipecat-ai/smart-turn-v3, 8.7 MB int8 ONNX, BSD-2-Clause)
  2. scicom_whisper_base  (Scicom-intl/semantic-vad-eot-whisper-base, 23.8 MB int8 ONNX, Apache-2.0)
  3. haku_machiwake       (ShahirHF/haku-machiwake, 408.5 MB fp32 ONNX / 94 MB Core ML int8, Apache-2.0)
  4. p99lab_turn_1_mini   (p99lab/turn-1-mini, 7.0 MB int8dyn ONNX, Apache-2.0)
  5. inworld_sava         (inworld/sava, 51.1 MB safetensors PyTorch, Apache-2.0)
  6. parakeet_eou_120m    (nvidia/parakeet_realtime_eou_120m-v1 via ONNX int8, 194.0 MB, NVIDIA Open Model License)

Vogent-Turn-80M is gated on Hugging Face and uses a modified Apache-2.0 licence
that forbids horizontal voice-agent platforms from making it the default detector;
LiveKit's turn detector is excluded because its licence forbids standalone use.
"""
from __future__ import annotations

import json
import re
import sys
import time
from pathlib import Path

import numpy as np
import onnxruntime as ort
import soundfile as sf
import torch
from huggingface_hub import hf_hub_download
from inworld import sava
from transformers import WhisperFeatureExtractor

BASE_DIR = Path(__file__).parent
DATA_DIR = BASE_DIR / ".data"
MODELS_DIR = BASE_DIR / ".models"
RESULTS_DIR = BASE_DIR / "results"
SR = 16000

sys.path.insert(0, str((MODELS_DIR / "haku").resolve()))
import eot_preprocess  # noqa: E402

# Morse's exact OpenEnd word list from Packages/MorseKit/Sources/MorseWake/OpenEnd.swift
OPEN_END_WORDS = {
    "um", "uh", "er", "erm", "hmm", "mm",
    "and", "or", "but", "so", "because", "cause", "if", "then", "than", "whether", "while",
    "the", "a", "an", "my", "your", "our", "their", "his", "its", "some", "every",
    "to", "of", "into", "onto", "between",
    "can", "could", "would", "should", "will",
    "how", "which", "why", "whose",
    "ask", "i", "we", "you're", "i'm", "it's", "there's", "what's",
}


def is_open_end(text: str) -> bool:
    words = re.findall(r"[a-z0-9'’]+", text.lower())
    if not words:
        return True
    return words[-1].replace("’", "'") in OPEN_END_WORDS


def load_ort(path: Path) -> ort.InferenceSession:
    so = ort.SessionOptions()
    so.intra_op_num_threads = 1
    so.inter_op_num_threads = 1
    return ort.InferenceSession(str(path), so, providers=["CPUExecutionProvider"])


def ensure_models() -> dict[str, Path]:
    MODELS_DIR.mkdir(exist_ok=True)
    specs = [
        ("smart_turn", "pipecat-ai/smart-turn-v3", "smart-turn-v3.2-cpu.onnx", "smart_turn"),
        ("parakeet_eou", "imbcmdth/parakeet-realtime-eou-120m-onnx", "parakeet_realtime_eou_120m.int8.onnx", "parakeet_eou"),
        ("parakeet_vocab", "imbcmdth/parakeet-realtime-eou-120m-onnx", "vocab.txt", "parakeet_eou"),
        ("p99lab", "p99lab/turn-1-mini", "onnx/turn-1-mini.step.int8dyn.onnx", "p99lab"),
        ("scicom", "Scicom-intl/semantic-vad-eot-whisper-base", "onnx/model.int8.onnx", "scicom"),
        ("haku", "ShahirHF/haku-machiwake", "onnx/eot_model.onnx", "haku"),
        ("haku_mel", "ShahirHF/haku-machiwake", "mel.npz", "haku"),
    ]
    paths: dict[str, Path] = {}
    for key, repo, fname, sub in specs:
        p = hf_hub_download(repo, fname, local_dir=str(MODELS_DIR / sub))
        paths[key] = Path(p)
    paths["sava"] = Path(hf_hub_download("inworld/sava", "sava.safetensors"))
    return paths


def compute_roc_auc(labels: np.ndarray, scores: np.ndarray) -> float:
    pos = scores[labels == 1]
    neg = scores[labels == 0]
    if len(pos) == 0 or len(neg) == 0:
        return 0.0
    # Mann-Whitney U
    wins = (pos[:, None] > neg[None, :]).sum()
    ties = (pos[:, None] == neg[None, :]).sum()
    return float((wins + 0.5 * ties) / (len(pos) * len(neg)))


def metrics_at_threshold(labels: np.ndarray, scores: np.ndarray, thresh: float) -> dict:
    preds = scores >= thresh
    tp = int(((preds == 1) & (labels == 1)).sum())
    fn = int(((preds == 0) & (labels == 1)).sum())
    fp = int(((preds == 1) & (labels == 0)).sum())
    tn = int(((preds == 0) & (labels == 0)).sum())
    tpr = tp / max(tp + fn, 1)
    fpr = fp / max(fp + tn, 1)
    prec = tp / max(tp + fp, 1)
    f1 = 2 * prec * tpr / max(prec + tpr, 1e-9)
    return {
        "threshold": thresh,
        "caught_pct": round(tpr * 100, 1),
        "cutoff_pct": round(fpr * 100, 1),
        "f1": round(f1, 3),
        "tp": tp,
        "fp": fp,
    }


def best_tpr_under_fpr(labels: np.ndarray, scores: np.ndarray, max_fpr: float) -> dict:
    candidates = sorted(set(np.round(scores, 4).tolist() + [0.0, 1.0001]))
    best = {"threshold": 1.0, "caught_pct": 0.0, "cutoff_pct": 0.0}
    for th in candidates:
        m = metrics_at_threshold(labels, scores, th)
        if m["cutoff_pct"] / 100.0 <= max_fpr + 1e-9:
            if m["caught_pct"] > best["caught_pct"]:
                best = {"threshold": round(th, 3), "caught_pct": m["caught_pct"], "cutoff_pct": m["cutoff_pct"]}
    return best


def main() -> None:
    torch.set_num_threads(1)
    RESULTS_DIR.mkdir(exist_ok=True)
    paths = ensure_models()
    manifest = json.loads((DATA_DIR / "manifest.json").read_text())
    print(f"Loaded manifest: {len(manifest)} clips")

    # Preload all audio clips into RAM so timing measures model + preprocessing only (not disk I/O)
    clips: list[np.ndarray] = []
    for item in manifest:
        wav, sr = sf.read(DATA_DIR / item["wav"], dtype="float32")
        assert sr == SR
        clips.append(wav)

    # Load models
    print("Loading 6 models on single-thread CPU...")
    st_sess = load_ort(paths["smart_turn"])
    st_fe = WhisperFeatureExtractor(chunk_length=8)

    sc_sess = load_ort(paths["scicom"])
    sc_fe = WhisperFeatureExtractor(chunk_length=8, do_normalize=False)

    hk_sess = load_ort(paths["haku"])
    mel_npz = np.load(paths["haku_mel"])
    hk_win, hk_filt = mel_npz["mel_window"], mel_npz["mel_filters"]

    p99_sess = load_ort(paths["p99lab"])
    p99_states = ["audio", "conv1", "conv2", "k", "v", "k_valid", "h6"]
    p99_outs = ["probs"] + [f"new_state_{s}" for s in p99_states]

    sava_model = sava.load("inworld/sava", device="cpu")

    pk_sess = load_ort(paths["parakeet_eou"])
    pk_vocab = [line.rstrip("\n") for line in paths["parakeet_vocab"].read_text(encoding="utf-8").splitlines()]

    # Helper functions
    WINDOW = 8 * SR

    def run_smart_turn(wav: np.ndarray) -> tuple[float, float]:
        t0 = time.perf_counter()
        w = wav[-WINDOW:] if len(wav) >= WINDOW else np.pad(wav, (WINDOW - len(wav), 0))
        feats = st_fe(
            w, sampling_rate=SR, return_tensors="np",
            padding="max_length", max_length=WINDOW, truncation=True, do_normalize=True,
        )["input_features"].astype(np.float32)
        p = float(st_sess.run(None, {"input_features": feats})[0].reshape(-1)[0])
        return p, (time.perf_counter() - t0) * 1000.0

    def run_scicom(wav: np.ndarray) -> tuple[float, float]:
        t0 = time.perf_counter()
        w = wav[-WINDOW:] if len(wav) >= WINDOW else np.pad(wav, (WINDOW - len(wav), 0))
        feats = sc_fe(
            [w], sampling_rate=SR, return_tensors="np",
            padding="max_length", max_length=WINDOW, truncation=True, do_normalize=False,
        )["input_features"].astype(np.float32)
        p = float(sc_sess.run(None, {"input_features": feats})[0].reshape(-1)[0])
        return p, (time.perf_counter() - t0) * 1000.0

    def run_haku(wav: np.ndarray) -> tuple[float, float]:
        t0 = time.perf_counter()
        hk_in = eot_preprocess.preprocess(wav, hk_win, hk_filt)
        p = float(hk_sess.run(["prob"], hk_in)[0].reshape(-1)[0])
        return p, (time.perf_counter() - t0) * 1000.0

    def run_p99(wav: np.ndarray) -> tuple[float, float, list[float]]:
        state = {i.name: np.zeros(i.shape, np.float32) for i in p99_sess.get_inputs() if i.name != "audio"}
        padded = np.pad(wav, (0, (-len(wav)) % 2560))
        step_times: list[float] = []
        last_probs = np.zeros(8, dtype=np.float32)
        t_all0 = time.perf_counter()
        for pos in range(0, len(padded), 2560):
            ts = time.perf_counter()
            chunk = padded[pos : pos + 2560].reshape(1, 2560)
            probs, *new = p99_sess.run(p99_outs, {"audio": chunk, **state})
            state = {f"state_{s}": v for s, v in zip(p99_states, new)}
            step_times.append((time.perf_counter() - ts) * 1000.0)
            last_probs = probs
        total_ms = (time.perf_counter() - t_all0) * 1000.0
        # Final 20 ms frame at the 250 ms pause point
        return float(last_probs[-1]), total_ms, step_times

    def run_sava(wav: np.ndarray) -> tuple[float, float, list[float]]:
        sess = sava.Session(sava_model)
        step_times: list[float] = []
        turn_vals: list[float] = []
        t_all0 = time.perf_counter()
        # Push 160 ms chunks (same cadence as p99lab / Parakeet streaming)
        for pos in range(0, len(wav), 2560):
            ts = time.perf_counter()
            frames = sess.push(wav[pos : pos + 2560])
            step_times.append((time.perf_counter() - ts) * 1000.0)
            if len(frames.turn):
                turn_vals.extend(frames.turn.tolist())
        total_ms = (time.perf_counter() - t_all0) * 1000.0
        # Final 40 ms frame at the 250 ms pause point
        p = float(turn_vals[-1]) if turn_vals else 0.0
        return p, total_ms, step_times

    LOG_MEL_ZERO = float(np.log(np.float32(2.0 ** -24)))

    def run_parakeet(wav: np.ndarray) -> tuple[float, str, float, list[float]]:
        pk_st = {
            "audio_cache": np.zeros([160], np.float32),
            "mel_cache": np.full([1, 128, 9], LOG_MEL_ZERO, np.float32),
            "cache_last_channel": np.zeros([1, 17, 70, 512], np.float32),
            "cache_last_time": np.zeros([1, 17, 512, 8], np.float32),
            "cache_last_channel_len": np.zeros([1], np.int64),
            "pred_h": np.zeros([1, 640], np.float32),
            "pred_c": np.zeros([1, 640], np.float32),
            "last_token": np.array([1026], np.int64),
        }
        padded = np.pad(wav, (0, (-len(wav)) % 2560))
        step_times: list[float] = []
        eou_fired = False
        pieces: list[str] = []
        t_all0 = time.perf_counter()
        for pos in range(0, len(padded), 2560):
            ts = time.perf_counter()
            feeds = dict(pk_st)
            feeds["audio"] = np.ascontiguousarray(padded[pos : pos + 2560], dtype=np.float32)
            out = dict(zip([o.name for o in pk_sess.get_outputs()], pk_sess.run(None, feeds)))
            for k in pk_st:
                pk_st[k] = out[k + "_out"]
            step_times.append((time.perf_counter() - ts) * 1000.0)
            n = int(out["num_tokens"][0])
            toks = out["tokens"][:n].tolist()
            if bool(out["reset"][0]) or 1024 in toks:
                eou_fired = True
            for tok in toks:
                if tok < len(pk_vocab) and tok not in (1024, 1025, 1026):
                    piece = pk_vocab[tok]
                    pieces.append(" " + piece[1:] if piece.startswith("▁") else piece)
        total_ms = (time.perf_counter() - t_all0) * 1000.0
        return (1.0 if eou_fired else 0.0), "".join(pieces).strip(), total_ms, step_times

    # Warmup every model on clip 0
    print("Warming up models...")
    run_smart_turn(clips[0])
    run_scicom(clips[0])
    run_haku(clips[0])
    run_p99(clips[0])
    run_sava(clips[0])
    run_parakeet(clips[0])

    # Run all 320 clips
    per_clip: list[dict] = []
    timings: dict[str, list[float]] = {
        "smart_turn": [],
        "scicom": [],
        "haku": [],
        "p99lab_step": [],
        "p99lab_total": [],
        "sava_step": [],
        "sava_total": [],
        "parakeet_step": [],
        "parakeet_total": [],
    }

    t_bench0 = time.perf_counter()
    for idx, (item, wav) in enumerate(zip(manifest, clips)):
        st_p, st_ms = run_smart_turn(wav)
        sc_p, sc_ms = run_scicom(wav)
        hk_p, hk_ms = run_haku(wav)
        p99_p, p99_tot, p99_steps = run_p99(wav)
        sv_p, sv_tot, sv_steps = run_sava(wav)
        pk_p, pk_txt, pk_tot, pk_steps = run_parakeet(wav)

        timings["smart_turn"].append(st_ms)
        timings["scicom"].append(sc_ms)
        timings["haku"].append(hk_ms)
        timings["p99lab_step"].extend(p99_steps)
        timings["p99lab_total"].append(p99_tot)
        timings["sava_step"].extend(sv_steps)
        timings["sava_total"].append(sv_tot)
        timings["parakeet_step"].extend(pk_steps)
        timings["parakeet_total"].append(pk_tot)

        per_clip.append(
            {
                "id": item["id"],
                "split": item["split"],
                "label": item["label"],
                "accent": item.get("accent"),
                "noisy": item.get("noisy", False),
                "duration_s": item["duration_s"],
                "ref_text": item.get("text"),
                "parakeet_text": pk_txt,
                "open_end": is_open_end(pk_txt),
                "scores": {
                    "smart_turn": round(st_p, 5),
                    "scicom": round(sc_p, 5),
                    "haku": round(hk_p, 5),
                    "p99lab": round(p99_p, 5),
                    "sava": round(sv_p, 5),
                    "parakeet_eou": pk_p,
                },
            }
        )
        if (idx + 1) % 40 == 0 or idx + 1 == len(manifest):
            elapsed = time.perf_counter() - t_bench0
            print(f"  Scored {idx + 1}/{len(manifest)} clips ({elapsed:.1f}s)")

    # Summarize results
    model_meta = {
        "smart_turn": {
            "name": "Smart Turn v3.2 (CPU int8)",
            "repo": "pipecat-ai/smart-turn-v3",
            "size_mb": round(paths["smart_turn"].stat().st_size / 1e6, 1),
            "license": "BSD-2-Clause",
            "mode": "window (8 s)",
            "decision_ms_p50": round(float(np.percentile(timings["smart_turn"], 50)), 1),
            "decision_ms_p90": round(float(np.percentile(timings["smart_turn"], 90)), 1),
        },
        "scicom": {
            "name": "Scicom Semantic-VAD Whisper-Base (int8)",
            "repo": "Scicom-intl/semantic-vad-eot-whisper-base",
            "size_mb": round(paths["scicom"].stat().st_size / 1e6, 1),
            "license": "Apache-2.0",
            "mode": "window (8 s)",
            "decision_ms_p50": round(float(np.percentile(timings["scicom"], 50)), 1),
            "decision_ms_p90": round(float(np.percentile(timings["scicom"], 90)), 1),
        },
        "haku": {
            "name": "Haku Machiwake (ONNX fp32 / Core ML int8)",
            "repo": "ShahirHF/haku-machiwake",
            "size_mb": round(paths["haku"].stat().st_size / 1e6, 1),
            "size_note": "408.5 MB fp32 ONNX; 94 MB Core ML int8 (51 MB zipped) for Apple Silicon",
            "license": "Apache-2.0",
            "mode": "window (8 s)",
            "decision_ms_p50": round(float(np.percentile(timings["haku"], 50)), 1),
            "decision_ms_p90": round(float(np.percentile(timings["haku"], 90)), 1),
        },
        "p99lab": {
            "name": "p99lab turn-1-mini (int8dyn ONNX)",
            "repo": "p99lab/turn-1-mini",
            "size_mb": round(paths["p99lab"].stat().st_size / 1e6, 1),
            "license": "Apache-2.0",
            "mode": "streaming (160 ms step)",
            "decision_ms_p50": round(float(np.percentile(timings["p99lab_step"], 50)), 2),
            "decision_ms_p90": round(float(np.percentile(timings["p99lab_step"], 90)), 2),
            "full_clip_ms_p50": round(float(np.percentile(timings["p99lab_total"], 50)), 1),
        },
        "sava": {
            "name": "Inworld SAVA (PyTorch CPU)",
            "repo": "inworld/sava",
            "size_mb": round(paths["sava"].stat().st_size / 1e6, 1),
            "license": "Apache-2.0",
            "mode": "streaming (160 ms push / 40 ms frame)",
            "decision_ms_p50": round(float(np.percentile(timings["sava_step"], 50)), 2),
            "decision_ms_p90": round(float(np.percentile(timings["sava_step"], 90)), 2),
            "full_clip_ms_p50": round(float(np.percentile(timings["sava_total"], 50)), 1),
        },
        "parakeet_eou": {
            "name": "NVIDIA Parakeet Realtime EOU 120M (int8 ONNX)",
            "repo": "nvidia/parakeet_realtime_eou_120m-v1",
            "size_mb": round(paths["parakeet_eou"].stat().st_size / 1e6, 1),
            "license": "NVIDIA Open Model License",
            "mode": "streaming ASR + <EOU> (160 ms step)",
            "decision_ms_p50": round(float(np.percentile(timings["parakeet_step"], 50)), 1),
            "decision_ms_p90": round(float(np.percentile(timings["parakeet_step"], 90)), 1),
            "full_clip_ms_p50": round(float(np.percentile(timings["parakeet_total"], 50)), 1),
        },
    }

    def eval_subset(subset: list[dict], score_fn) -> dict:
        labels = np.array([c["label"] for c in subset])
        scores = np.array([score_fn(c) for c in subset], dtype=np.float64)
        return {
            "n": len(subset),
            "auc": round(compute_roc_auc(labels, scores), 4),
            "thresholds": [metrics_at_threshold(labels, scores, th) for th in (0.3, 0.5, 0.7, 0.85)],
            "at_5pct_cutoff": best_tpr_under_fpr(labels, scores, 0.05),
            "at_10pct_cutoff": best_tpr_under_fpr(labels, scores, 0.10),
        }

    human_sub = [c for c in per_clip if c["split"] == "human_public"]
    synth_sub = [c for c in per_clip if c["split"] == "synth_questions"]

    summary: dict[str, dict] = {}
    for key, meta in model_meta.items():
        summary[key] = {
            **meta,
            "all": eval_subset(per_clip, lambda c, k=key: c["scores"][k]),
            "human_public": eval_subset(human_sub, lambda c, k=key: c["scores"][k]),
            "synth_questions": eval_subset(synth_sub, lambda c, k=key: c["scores"][k]),
        }

    # Evaluate 2-model combinations + OpenEnd guard
    combos: dict[str, dict] = {}
    combo_defs = {
        "smart_turn + OpenEnd (Morse today)": lambda c: 0.0 if c["open_end"] else c["scores"]["smart_turn"],
        "haku + OpenEnd": lambda c: 0.0 if c["open_end"] else c["scores"]["haku"],
        "scicom + OpenEnd": lambda c: 0.0 if c["open_end"] else c["scores"]["scicom"],
        "sava + OpenEnd": lambda c: 0.0 if c["open_end"] else c["scores"]["sava"],
        "p99lab + OpenEnd": lambda c: 0.0 if c["open_end"] else c["scores"]["p99lab"],
        "avg(smart_turn, p99lab)": lambda c: 0.5 * (c["scores"]["smart_turn"] + c["scores"]["p99lab"]),
        "avg(smart_turn, scicom)": lambda c: 0.5 * (c["scores"]["smart_turn"] + c["scores"]["scicom"]),
        "avg(smart_turn, haku)": lambda c: 0.5 * (c["scores"]["smart_turn"] + c["scores"]["haku"]),
        "avg(haku, p99lab)": lambda c: 0.5 * (c["scores"]["haku"] + c["scores"]["p99lab"]),
        "avg(haku, sava)": lambda c: 0.5 * (c["scores"]["haku"] + c["scores"]["sava"]),
        "avg(scicom, p99lab)": lambda c: 0.5 * (c["scores"]["scicom"] + c["scores"]["p99lab"]),
        "avg(scicom, haku)": lambda c: 0.5 * (c["scores"]["scicom"] + c["scores"]["haku"]),
        "avg(haku, p99lab) + OpenEnd": lambda c: 0.0 if c["open_end"] else 0.5 * (c["scores"]["haku"] + c["scores"]["p99lab"]),
        "avg(scicom, p99lab) + OpenEnd": lambda c: 0.0 if c["open_end"] else 0.5 * (c["scores"]["scicom"] + c["scores"]["p99lab"]),
        "avg(smart_turn, p99lab) + OpenEnd": lambda c: 0.0 if c["open_end"] else 0.5 * (c["scores"]["smart_turn"] + c["scores"]["p99lab"]),
    }
    for cname, fn in combo_defs.items():
        combos[cname] = {
            "all": eval_subset(per_clip, fn),
            "human_public": eval_subset(human_sub, fn),
            "synth_questions": eval_subset(synth_sub, fn),
        }

    # Per-accent breakdown on synth_questions (at each model's <=10% overall cutoff threshold or 0.5)
    accents = sorted({c["accent"] for c in synth_sub if c["accent"]})
    accent_breakdown: dict[str, dict] = {}
    for acc in accents:
        sub = [c for c in synth_sub if c["accent"] == acc]
        accent_breakdown[acc] = {
            k: round(compute_roc_auc(np.array([c["label"] for c in sub]), np.array([c["scores"][k] for c in sub])), 3)
            for k in model_meta
        }

    out = {
        "dataset": {
            "total": len(per_clip),
            "human_public": len(human_sub),
            "synth_questions": len(synth_sub),
        },
        "models": summary,
        "combinations": combos,
        "accent_auc": accent_breakdown,
    }
    (RESULTS_DIR / "summary.json").write_text(json.dumps(out, indent=2) + "\n")
    (RESULTS_DIR / "per_clip.json").write_text(json.dumps(per_clip, indent=2) + "\n")
    print(f"\nSaved results to {RESULTS_DIR}/summary.json and per_clip.json")

    # Print readable console summary
    print("\n=== ALL 320 CLIPS (200 human + 120 noisy multi-accent synthetic) ===")
    print(f"{'Model':38s} | {'Size':>6s} | {'CPU p50':>8s} | {'AUC':>6s} | {'@0.5 (C/X)':>12s} | {'@0.7 (C/X)':>12s} | {'@<=5%X':>10s} | {'@<=10%X':>10s}")
    for k, s in summary.items():
        m5 = s["all"]["thresholds"][1]
        m7 = s["all"]["thresholds"][2]
        c5 = s["all"]["at_5pct_cutoff"]
        c10 = s["all"]["at_10pct_cutoff"]
        print(
            f"{s['name'][:38]:38s} | {s['size_mb']:5.1f}M | {s['decision_ms_p50']:6.1f}ms | "
            f"{s['all']['auc']:6.4f} | {m5['caught_pct']:5.1f}/{m5['cutoff_pct']:4.1f}% | "
            f"{m7['caught_pct']:5.1f}/{m7['cutoff_pct']:4.1f}% | {c5['caught_pct']:5.1f}@{c5['threshold']:<4.2f} | "
            f"{c10['caught_pct']:5.1f}@{c10['threshold']:<4.2f}"
        )

    print("\n=== TOP COMBINATIONS (ALL 320 CLIPS) ===")
    for cname, cs in combos.items():
        c5 = cs["all"]["at_5pct_cutoff"]
        c10 = cs["all"]["at_10pct_cutoff"]
        m7 = cs["all"]["thresholds"][2]
        print(
            f"{cname:38s} | AUC={cs['all']['auc']:.4f} | @0.7={m7['caught_pct']:5.1f}%/{m7['cutoff_pct']:4.1f}% | "
            f"@<=5%X={c5['caught_pct']:5.1f}% | @<=10%X={c10['caught_pct']:5.1f}%"
        )


if __name__ == "__main__":
    main()
