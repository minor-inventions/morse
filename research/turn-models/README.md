# End-of-Turn Model Bake-Off

A Python CPU bake-off of open on-device end-of-turn (EOT) models to find the best replacement or partner for Pipecat's Smart Turn v3.2, which Morse ships today (`docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md`).

## Recommendation

**Swap Smart Turn for Inworld SAVA (Apache-2.0, 51 MB) — and keep Morse's `OpenEnd` word guard — or use Haku Machiwake's ready-made Core ML package (Apache-2.0, 94 MB) as the fastest drop-in before December 24.** Across 320 test clips (200 real human English clips plus 120 noisy multi-accent assistant questions), Inworld SAVA is the clear single-model winner: at Morse's 0.7 threshold it cuts mid-thought false cut-offs by more than 3× (6.2% vs Smart Turn's 21.2%) while still catching 85.6% of finished questions, and under a strict ≤ 5% false cut-off cap it catches **81.9%** of finished questions versus Smart Turn's **45.6%** — running in 17.3 ms per 160 ms streaming chunk on one CPU thread. Its only integration work is exporting its PyTorch weights to Core ML/ONNX for Swift; if you want zero conversion work and Smart Turn's exact 8-second pause-window contract before December 24, Haku Machiwake already ships an official int8 Core ML package for Apple Silicon (~16 ms on M1) and catches **73.1%** at ≤ 5% false cut-offs when paired with `OpenEnd` (and **96.0%** on real human speech). Combining SAVA + Haku pushes the overall score slightly higher still (85.6% caught at ≤ 5% cut-offs, 0.971 AUC), making a two-model backup viable if any single model still misses on Savi's voice, whereas p99lab `turn-1-mini`, Scicom Whisper-Base, and NVIDIA Parakeet EOU 120M all trail Smart Turn on real human speech and aren't worth swapping to.

## Benchmark Dataset (320 Clips, Zero Personal Recordings)

Every clip is 16 kHz mono WAV ending **0.25 s into the pause** (matching Morse's `DictationEnd` scoring point at ≥ 0.2 s of silence):

1. **`human_public` (200 clips: 100 finished, 100 incomplete):** Real human English conversational speech sampled deterministically from `pipecat-ai/smart-turn-data-v3.2-test` (CC-BY-4.0, `synthetic=False`), half clean and half mixed with deterministic HVAC/room hum (~22 dB SNR).
2. **`synth_questions` (120 clips: 60 finished, 60 mid-thought pauses):** Short Morse-style spoken assistant questions across **6 English accents** (US, UK, Indian, Australian, Irish, Canadian; OpenAI `gpt-4o-mini-tts`), all mixed with ~22 dB SNR room hum. Half of the incomplete clips are synthesized as full sentences and sliced mid-thought at an energy valley (preserving genuinely unfinished prosody); half are synthesized with natural trailing hesitations ("So if I, um…").

## Results: All 320 Clips (Single-Thread Intel Xeon CPU)

- **Finished Caught %** = share of finished questions detected at the first 0.25 s pause (higher is better).
- **Wrong Cut-Off %** = share of mid-thought pauses wrongly cut off (lower is better).
- **Caught @ ≤ 5% Cut-Offs** = best finished-question recall achievable without exceeding 5% false cut-offs (apples-to-apples comparison across models with different score calibrations).

| Model | Size | CPU Time (p50 / p90) | Licence | MIT-App Ready? | AUC | @0.5 (Caught / Cut-Off) | @0.7 (Caught / Cut-Off) | Caught @ ≤ 5% Cut-Offs | Caught @ ≤ 10% Cut-Offs |
|---|---:|---:|---|---|---:|---:|---:|---:|---:|
| **Inworld SAVA** (`inworld/sava`, PyTorch CPU) | 51.1 MB | 17.3 / 18.6 ms *(160 ms step)* | Apache-2.0 | Yes *(needs ONNX/Core ML export)* | **0.9658** | 91.2% / 11.2% | **85.6% / 6.2%** | **81.9%** *(t=0.77)* | **91.2%** *(t=0.52)* |
| **Haku Machiwake** (`ShahirHF/haku-machiwake`) | 94 MB Core ML int8 *(408.5 MB ONNX fp32)* | 424.4 / 451.3 ms *(fp32 ONNX; ~16 ms Core ML M1)* | Apache-2.0 | Yes *(ships Core ML ANE package)* | **0.9419** | 90.6% / 17.5% | 85.6% / 15.0% | **65.6%** *(t=0.96)* | **82.5%** *(t=0.83)* |
| **Smart Turn v3.2** *(Morse today, CPU int8)* | 8.7 MB | 60.6 / 65.5 ms *(8 s window)* | BSD-2-Clause | Yes *(shipped today)* | 0.9094 | 95.0% / 26.9% | 90.6% / 21.2% | 45.6% *(t=0.98)* | 63.7% *(t=0.97)* |
| **p99lab `turn-1-mini`** (`int8dyn` ONNX) | **7.0 MB** | **1.4 / 1.5 ms** *(160 ms step)* | Apache-2.0 | Yes | 0.7561 | 26.9% / 8.1% | 9.4% / 1.2% | 18.8% *(t=0.59)* | 30.0% *(t=0.46)* |
| **Scicom Whisper-Base** (`int8` ONNX) | 23.8 MB | 114.5 / 121.0 ms *(8 s window)* | Apache-2.0 | Yes | 0.6776 | 71.9% / 45.0% | 63.7% / 33.8% | 21.2% *(t=0.90)* | 36.2% *(t=0.86)* |
| **NVIDIA Parakeet EOU 120M** (`int8` ONNX) | 194.0 MB | 20.2 / 22.8 ms *(160 ms step)* | NVIDIA Open Model License | Commercial OK, not MIT; replaces ASR | 0.6656 | 77.5% / 44.4% *(binary `<EOU>`)* | 77.5% / 44.4% | N/A *(no threshold)* | N/A |
| **Vogent-Turn-80M** (`vogent/Vogent-Turn-80M`) | ~80M params | *Not run (gated on HF)* | Modified Apache-2.0 | **No as default** *(see licence note below)* | — | — | — | — | — |

*LiveKit's turn detector was excluded because the LiveKit Model License forbids standalone use outside LiveKit Agents.*

### Licence Notes

- **Vogent-Turn-80M (`vogent/Vogent-Turn-80M`):** Gated on Hugging Face (`gated=auto`, no HF token available) and released under a **modified Apache-2.0 licence** that forbids horizontal voice-agent platforms from selecting it as the default turn-detection model and requires end-users to explicitly choose "Vogent Turn Detector". It cannot ship as Morse's default.
- **NVIDIA Parakeet Realtime EOU 120M:** Released under the **NVIDIA Open Model License** (commercial and non-commercial use allowed, separate from MIT). It also outputs lowercase text without punctuation and would replace Morse's existing Parakeet TDT speech engine rather than sit beside it.
- **Smart Turn v3.2 (BSD-2-Clause), Inworld SAVA (Apache-2.0), Haku Machiwake (Apache-2.0), p99lab `turn-1-mini` (Apache-2.0), and Scicom Whisper-Base (Apache-2.0)** all have permissive licences compatible with shipping in an MIT-licensed app.

### Threshold Trade-Offs (All 320 Clips)

| Model | @ 0.30 (Caught / Cut-Off) | @ 0.50 (Caught / Cut-Off) | @ 0.70 (Caught / Cut-Off) | @ 0.85 (Caught / Cut-Off) |
|---|---:|---:|---:|---:|
| **Inworld SAVA** | 95.0% / 16.9% | 91.2% / 11.2% | **85.6% / 6.2%** | 74.4% / 1.2% |
| **Haku Machiwake** | 95.0% / 20.6% | 90.6% / 17.5% | 85.6% / 15.0% | 79.4% / 9.4% |
| **Smart Turn v3.2** | 95.0% / 31.2% | 95.0% / 26.9% | 90.6% / 21.2% | 85.0% / 18.8% |
| **p99lab `turn-1-mini`** | 53.8% / 20.0% | 26.9% / 8.1% | 9.4% / 1.2% | 1.9% / 0.0% |
| **Scicom Whisper-Base** | 75.0% / 59.4% | 71.9% / 45.0% | 63.7% / 33.8% | 40.0% / 11.2% |

### Split Breakdown: Real Human Speech vs Noisy Multi-Accent Questions

| Model | `human_public` AUC (200 clips) | `human_public` @ ≤ 5% Cut-Offs | `synth_questions` AUC (120 clips) | `synth_questions` @ ≤ 5% Cut-Offs |
|---|---:|---:|---:|---:|
| **Inworld SAVA** | **0.9898** | **96.0%** | **0.8906** | **65.0%** |
| **Haku Machiwake** | **0.9898** | 93.0% | 0.8042 | 25.0% |
| **Smart Turn v3.2** | 0.9754 | 87.0% | 0.7801 | 23.3% |
| **Scicom Whisper-Base** | 0.6012 | 16.0% | 0.8656 | 43.3% |
| **p99lab `turn-1-mini`** | 0.7496 | 28.0% | 0.7967 | 38.3% |
| **Parakeet EOU 120M** | 0.5800 *(76% / 60%)* | — | 0.8083 *(80% / 18.3%)* | — |

### Per-Accent AUC (`synth_questions`, 20 clips per accent with 22 dB room hum)

| Accent | Inworld SAVA | Haku Machiwake | Smart Turn v3.2 | Scicom Whisper-Base | p99lab `turn-1-mini` | Parakeet EOU |
|---|---:|---:|---:|---:|---:|---:|
| US (`us`) | **0.980** | 0.960 | 0.915 | 0.920 | 0.970 | 0.950 |
| UK (`uk`) | 0.920 | **0.950** | **0.950** | 0.870 | 0.920 | 0.750 |
| Canadian (`ca`) | 0.970 | 0.730 | 0.770 | 0.800 | **0.990** | 0.750 |
| Australian (`au`) | **0.940** | 0.930 | 0.770 | 0.880 | 0.820 | 0.700 |
| Indian (`in`) | 0.810 | 0.620 | 0.745 | **0.900** | 0.580 | **0.900** |
| Irish (`ie`) | 0.690 | 0.620 | 0.600 | 0.770 | 0.600 | **0.800** |

### Combining Two Models (and Morse's `OpenEnd` Guard)

`OpenEnd` uses Morse's exact open-word list (`Packages/MorseKit/Sources/MorseWake/OpenEnd.swift`) on the live Parakeet transcript:

| Combination | Overall AUC | @ 0.70 (Caught / Cut-Off) | Caught @ ≤ 5% Cut-Offs | Caught @ ≤ 10% Cut-Offs |
|---|---:|---:|---:|---:|
| **`avg(Haku Machiwake, Inworld SAVA)`** | **0.9712** | **86.9% / 6.2%** | **85.6%** | **90.6%** |
| `Inworld SAVA + OpenEnd` | 0.9616 | 85.0% / 6.2% | 81.2% | 90.6% |
| `Haku Machiwake + OpenEnd` | 0.9423 | 84.4% / 12.5% | 73.1% | 84.4% |
| `avg(Smart Turn, Haku Machiwake)` | 0.9406 | 88.8% / 12.5% | 61.3% | 83.1% |
| `Smart Turn + OpenEnd` *(Morse today)* | 0.9185 | 90.0% / 18.8% | 50.6% | 71.2% |
| `avg(Smart Turn, p99lab) + OpenEnd` | 0.9146 | 36.2% / 3.1% | 54.4% | 73.8% |

## Reproduce

Requires Python 3.12+ and `OPENAI_API_KEY` (only for generating the 120 synthetic clips; audio clips and model weights stay gitignored under `.data/` and `.models/`):

```bash
cd research/turn-models
uv sync
uv pip install torch --index-url https://download.pytorch.org/whl/cpu
uv pip install inworld-sava

# 1. Build the 320-clip dataset (200 public human + 120 multi-accent noisy synthetic)
.venv/bin/python dataset.py

# 2. Download models and run the single-thread CPU bake-off
.venv/bin/python benchmark.py
```

Raw per-clip scores and full summaries are saved in `results/summary.json` and `results/per_clip.json`.
