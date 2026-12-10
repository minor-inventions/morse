# Exporting Inworld SAVA for Morse (Core ML + ONNX)

Prepares **Inworld SAVA** (`inworld/sava`, Apache-2.0) — the end-of-turn model that won the bake-off in PR #141 — to run natively inside Morse's Swift app on Apple Silicon.

No model weights or audio files are committed; run the scripts below to generate `.mlpackage` and `.onnx` files locally under `artifacts/` (gitignored).

## Exported Artifacts & Model Sizes

| Format | Step | Size | Precision & Notes |
|---|---:|---:|---|
| PyTorch checkpoint *(upstream ref)* | 160 ms | 51.1 MB | `sava.safetensors` (bf16 weights, PyTorch CPU) |
| **Core ML fp16** (`sava_160ms_fp16.mlpackage`) | 160 ms (4 frames) | **51.8 MB** | macOS 15+ MLProgram; fp16 weights + activations |
| **Core ML int8** (`sava_160ms_int8.mlpackage`) | 160 ms (4 frames) | **26.4 MB** | Weight-only per-channel symmetric int8 on Linear layers (`>= 200k` params); DFT/mel bases & readouts stay fp16 |
| Core ML fp16 (`sava_40ms_fp16.mlpackage`) | 40 ms (1 frame) | 51.6 MB | Single native frame variant |
| Core ML int8 (`sava_40ms_int8.mlpackage`) | 40 ms (1 frame) | 26.2 MB | Single native frame variant |
| **ONNX fp32** (`sava_160ms_fp32.onnx`) | 160 ms (4 frames) | 103.0 MB | Exact fp32 (`max |diff| = 2.86e-6`, 7.01 ms/step on 1 Xeon thread) |
| **ONNX int8 weight-only** (`sava_160ms_int8.onnx`) | 160 ms (4 frames) | **26.7 MB** | Same per-channel symmetric weight-only int8 (`DequantizeLinear` -> fp32 `MatMul`) |
| ONNX fp32 (`sava_40ms_fp32.onnx`) | 40 ms (1 frame) | 102.9 MB | Exact fp32 (`max |diff| = 2.38e-6`, 4.35 ms/frame on 1 Xeon thread) |
| ONNX int8 weight-only (`sava_40ms_int8.onnx`) | 40 ms (1 frame) | 26.6 MB | Weight-only int8 (`2.33 ms/frame` on 1 Xeon thread) |

**Why weight-only int8 (and not dynamic activation int8):** Naive `onnxruntime.quantization.quantize_dynamic` (which quantizes both weights and activations to int8 at runtime) collapsed SAVA to random (~0.50 AUC) because Mamba-2 and SwiGLU activations have sharp outliers. Keeping activations, DFT/mel bases, attention, SSM, and small readout heads in fp16/fp32 while quantizing only the 27 large Linear weight matrices (`>= 200k` params) cuts size in half (**51.8 MB → 26.4 MB**) with **0.0044 mean score diff** and **zero loss at Morse's 0.7 threshold**.

## Verification Against PyTorch (All 320 Bake-Off Clips)

Evaluated on the exact 320 clips from `research/turn-models/` (`200 human_public` + `120 synth_questions`). CPU timings below are single-thread Intel Xeon; run `verify_coreml_macos.py` on Apple Silicon to fill in the Core ML rows and real M-series timings.

### All 320 Clips

| Variant | Max \|Diff\| | Mean \|Diff\| | p95 \|Diff\| | AUC | @0.5 (Caught / Cut-Off) | @0.7 (Caught / Cut-Off) | @0.85 (Caught / Cut-Off) | Xeon CPU p50 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **PyTorch bf16** *(ref)* | 0 | 0 | 0 | **0.9658** | 91.2% / 11.2% | 85.6% / 6.2% | 74.4% / 1.2% | 17.2 ms / 160 ms |
| **ONNX fp32 (160 ms)** | **2.86e-6** | **1.75e-7** | 7.16e-7 | **0.9658** | 91.2% / 11.2% | **85.6% / 6.2%** | 74.4% / 1.2% | **7.01 ms** / 160 ms |
| **ONNX fp32 (40 ms)** | **2.38e-6** | **1.82e-7** | 7.78e-7 | **0.9658** | 91.2% / 11.2% | **85.6% / 6.2%** | 74.4% / 1.2% | 4.35 ms / 40 ms |
| **ONNX int8 WOQ (160 ms)** | 0.0433 | **0.0044** | 0.0232 | **0.9657** | 91.9% / 11.2% | **85.6% / 6.2%** | 73.1% / 1.2% | 21.3 ms / 160 ms |
| **ONNX int8 WOQ (40 ms)** | 0.0471 | **0.0044** | 0.0213 | **0.9657** | 91.9% / 11.2% | **85.6% / 6.2%** | 73.1% / 1.2% | 2.33 ms / 40 ms |
| **Core ML fp16 / int8** | *Run on Mac* | *Run on Mac* | — | — | — | — | — | *Apple Silicon (`verify_coreml_macos.py`)* |

### Zero-Overlap `synth_questions` Alone (120 Noisy 6-Accent Clips)

| Variant | AUC | @0.5 (Caught / Cut-Off) | @0.7 (Caught / Cut-Off) | @0.85 (Caught / Cut-Off) |
|---|---:|---:|---:|---:|
| **PyTorch bf16** *(ref)* | **0.8906** | 81.7% / 20.0% | **75.0% / 11.7%** | 48.3% / 0.0% |
| **ONNX fp32 (160 ms & 40 ms)** | **0.8906** | 81.7% / 20.0% | **75.0% / 11.7%** | 48.3% / 0.0% |
| **ONNX int8 WOQ (160 ms)** | **0.8925** | 83.3% / 20.0% | **75.0% / 11.7%** | 45.0% / 0.0% |
| **ONNX int8 WOQ (40 ms)** | **0.8911** | 83.3% / 20.0% | **75.0% / 11.7%** | 45.0% / 0.0% |

Full raw numbers are in `results/onnx_verification.json`.

---

## How to Call SAVA from Swift (Streaming Contract)

### 1. Audio Format & Step Cadence

- **Sample rate & format:** `16,000 Hz`, mono, `Float32` PCM in `[-1.0, 1.0]` (matches `MorseAudio` directly — no resampling).
- **Native frame size:** **40 ms = 640 samples** (four 10 ms mel hops of 160 samples, 25 ms / 400-sample Hann window, causal). The log-mel front end is baked into the exported model, so Swift passes raw PCM directly — no `vDSP`/FFT code needed.
- **Recommended step (`160 ms = 4 frames = 2,560 samples`):**
  - Buffer incoming 16 kHz mic samples in a ring/FIFO until 2,560 samples are ready, then run one `MLModel.prediction` call.
  - Compared to stepping 1 frame (40 ms) at a time, a 4-frame (160 ms) step cuts Core ML dispatch + state-transfer overhead by 4× and runs 2.5× faster on CPU (7.01 ms vs 4 × 4.35 ms = 17.4 ms in ONNX fp32) because the Linear layers become `[1, 4, C]` matmuls instead of matvecs.
  - If you ever want 40 ms resolution (e.g., to score right at 200 ms of silence without waiting up to 160 ms for the next chunk), use the `40ms` export (640 samples/call) or pad a partial trailing chunk of `k` whole 40 ms frames (`1 <= k <= 3`) with zeros to 2,560 samples and read `turn_prob[0, k - 1, 0]` (then discard the padded step's state if speech resumes).

### 2. State Carried Between Steps (3.20 MB Total, Constant Forever)

Every call takes `pcm` plus **16 fixed-shape state tensors** and returns `speech_prob`, `turn_prob`, plus `next_<name>` for all 16 tensors. Initialize all 16 to **zeros** at the start of each woken turn; after each step, swap `next_<name>` into `<name>`.

| Input / Output Name | Shape | Dtype | Size | What It Holds |
|---|---|---|---:|---|
| `pcm` *(input)* | `[1, 2560]` *(or `[1, 640]`)* | `float32` | 10 KB | Next 160 ms (or 40 ms) of 16 kHz mono PCM |
| `frontend` / `next_frontend` | `[1, 240]` | `float32` | 1.0 KB | Last 240 PCM samples (`400 - 160`) for causal STFT overlap |
| `mixer_tail` / `next_mixer_tail` | `[1, 1, 513]` | `float32` | 2.1 KB | Previous 40 ms frame's 512 mel bins + 1 log-RMS energy |
| `mamba{0,1,2}_conv` / `next_…` | `[1, 3, 1280]` × 3 | `float32` | 46 KB | Causal depthwise conv tails (`kernel - 1 = 3`) for trunk layers 0–2 |
| `mamba{0,1,2}_ssm` / `next_…` | `[1, 16, 64, 128]` × 3 | `float32` | 1.57 MB | Mamba-2 recurrent SSM states for trunk layers 0–2 |
| `attn_k`, `attn_v` / `next_…` | `[1, 512, 2, 64]` × 2 | `float32` | 524 KB | Trunk layer 3 sliding-window GQA KV cache (512 frames = 20.48 s) |
| `vad_k`, `vad_v` / `next_…` | `[1, 512, 2, 64]` × 2 | `float32` | 524 KB | VAD branch sliding-window KV cache (20.48 s) |
| `turn_k`, `turn_v` / `next_…` | `[1, 512, 2, 64]` × 2 | `float32` | 524 KB | Turn branch sliding-window KV cache (20.48 s) |
| `prev_speech` / `next_prev_speech` | `[1]` | `float32` | 4 B | Previous frame's on-time `sigmoid(speech)` (conditions turn head) |
| `frame_offset` / `next_frame_offset` | `[1]` | `int32` | 4 B | Total frames stepped so far (incremented by 4 or 1 each call) |

**Outputs:**
- `speech_prob`: `[1, 4]` (or `[1, 1]`) `float32` — lookahead-lagged `P(speech)`.
- `turn_prob`: `[1, 4, 4]` (or `[1, 1, 4]`) `float32` — `P(turn ended)` at 4 horizons `(0, 5, 10, 20)` frames = `(0 ms, 200 ms, 400 ms, 800 ms)`. **Column `0` (`turn_prob[0, t, 0]`) is "has the turn ended by now".**

### 3. Warm-Up & Lookahead

- **Launch warm-up:** Compile the `.mlpackage` once (or bundle `.mlmodelc`) and run **one dummy call** with zeroed `pcm` + zeroed state on a background queue at app startup. This pays the Core ML / ANE plan compilation cost (~100–300 ms once) before the user ever speaks. Discard the dummy output and zero the state before the first real turn.
- **No turn-head lag:** `speech_prob` has `lookahead_frames = 3` (120 ms lag; the first 3 frames of a stream output `sigmoid(-30) ≈ 9e-14`), **but `turn_prob` is on-time (0 lag)** because it conditions on the previous frame's on-time speech probability.

### 4. Getting One "Finished?" Score at a Pause in Morse

Unlike Smart Turn (which re-runs over the last 8 s window from scratch at each pause), **SAVA is stateful and streaming**:

1. **On wake word (or hotkey start):** Zero all 16 state tensors (`frame_offset = 0`).
2. **While listening:** Every 160 ms (2,560 samples from `MorseAudio`), run one step and store the returned `next_*` states. Keep stepping through both speech and silence — SAVA needs the speech context in its Mamba/KV state to judge the pause.
3. **At a pause (`>= 0.2 s` silence, matching ADR 0035):** Read the latest frame's horizon-0 score:
   ```swift
   let finishedProb = turnProb[[0, numFrames - 1, 0] as [NSNumber]].floatValue
   let canEnd = finishedProb >= threshold && !OpenEnd.open(liveTranscript)
   ```
   - At Morse's current `threshold = 0.7`, SAVA catches **75.0%** of finished questions with **11.7%** false cut-offs on `synth_questions` (vs Smart Turn's 46.7% cut-offs). Raising to `0.78` drops false cut-offs to **≤ 5%** while still catching **65.0%**.
   - Keep Morse's existing `OpenEnd` word guard on the live transcript — `SAVA + OpenEnd` reached **0.907 AUC** on `synth_questions`.
4. **If the user keeps talking:** Do nothing — just keep feeding the next 160 ms chunks into the same state (up to 20.48 s sliding attention window + continuous Mamba state).
5. **When the turn ends or is cancelled:** Zero all 16 state tensors for the next turn.

---

## Licence & `NOTICE` Files That Must Ship with Morse

- **Licence:** **Apache License 2.0** (`inworld-ai/sava` `LICENSE`) — compatible with shipping inside an MIT-licensed macOS app.
- **Required attribution (Apache-2.0 §4(d)):** Morse **must** bundle both the Apache-2.0 `LICENSE` and Inworld's `NOTICE` file (e.g., in `Morse.app/Contents/Resources/ThirdPartyNotices/` and the repo's attribution notice). The exact `NOTICE` text from `inworld-sava==1.0.0` is:

```text
Inworld SAVA
Copyright 2026 Inworld AI

The model weights were trained on Inworld first-party data, including data
purchased from vendors under private terms, and on these third-party datasets:

- pipecat smart-turn data v3.2, train split: CC BY 4.0,
  https://huggingface.co/datasets/pipecat-ai/smart-turn-data-v3.2-train
- VoxConverse, dev split: CC BY 4.0, https://github.com/joonson/voxconverse
- VocalSound: CC BY-SA 4.0, https://github.com/YuanGongND/vocalsound
- Tatoeba (CC BY 2.0 FR, https://tatoeba.org), FineWeb-2 (ODC-BY 1.0,
  https://huggingface.co/datasets/HuggingFaceFW/fineweb-2) and C4 (ODC-BY 1.0,
  https://huggingface.co/datasets/allenai/c4), as text for synthetic speech
```

---

## Reproduce (Export + Verify)

```bash
cd research/turn-models/export
uv sync --python 3.12
uv pip install torch --index-url https://download.pytorch.org/whl/cpu
uv pip install inworld-sava

# 1. Export 160 ms (4-frame) and 40 ms (1-frame) ONNX + Core ML (.mlpackage)
.venv/bin/python export_sava.py --frames 4
.venv/bin/python export_sava.py --frames 1

# 2. Verify ONNX vs PyTorch on all 320 clips (Linux or macOS)
.venv/bin/python verify_onnx.py

# 3. Verify Core ML fp16 & int8 on Apple Silicon (macOS only)
#    (requires research/turn-models/.data/manifest.json from `dataset.py`)
.venv/bin/python verify_coreml_macos.py
```
