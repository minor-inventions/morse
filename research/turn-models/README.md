# End-of-Turn Model Bake-Off

A Python CPU bake-off of open on-device end-of-turn (EOT) models to find the best replacement or partner for Pipecat's Smart Turn v3.2, which Morse ships today (`docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md`).

## Recommendation

**Swap Smart Turn for Inworld SAVA (Apache-2.0, 51.1 MB) and keep Morse's `OpenEnd` word guard.** Because Smart Turn v3.2, Inworld SAVA, and Haku Machiwake all trained on `pipecat-ai/smart-turn-data-v3.2-train` (the same distribution as our `human_public` split), the clean apples-to-apples headline is our zero-overlap `synth_questions` split (120 noisy multi-accent questions generated fresh here). On `synth_questions` alone, Inworld SAVA is still the clear #1 winner: **0.8906 AUC** (vs Smart Turn's **0.7801**), cutting false mid-thought cut-offs by 4× at Morse's 0.7 threshold (**11.7%** vs **46.7%**) and catching **65.0%** of finished questions under a strict ≤ 5% cut-off budget (nearly 3× Smart Turn's **23.3%**; **0.907 AUC** with `OpenEnd`), while also tying for #1 on `human_public` (0.9898 AUC). Haku Machiwake drops from #2 on `human_public` to #4 on `synth_questions` (0.8042 AUC, 25.0% at ≤ 5% cut-offs), showing its 0.990 on `human_public` was heavily lifted by `smart-turn-data` distribution match, while Scicom Whisper-Base (Apache-2.0, 23.8 MB, never trained on `smart-turn-data`) is the surprise #2 on `synth_questions` (0.8656 AUC, 43.3% at ≤ 5% cut-offs) if you want an int8 ONNX drop-in without exporting SAVA from PyTorch. Combining two audio models does not beat SAVA + `OpenEnd` on the zero-overlap split, so a single swap to SAVA (exported to Core ML/ONNX and verified on Apple Silicon + Savi's voice) is the strongest backup plan.

## Benchmark Dataset (320 Clips, Zero Personal Recordings)

Every clip is 16 kHz mono WAV ending **0.25 s into the pause** (matching Morse's `DictationEnd` scoring point at ≥ 0.2 s of silence):

1. **`synth_questions` — Zero-Overlap Headline Split (120 clips: 60 finished, 60 mid-thought pauses):** Short Morse-style spoken assistant questions across **6 English accents** (US, UK, Indian, Australian, Irish, Canadian; OpenAI `gpt-4o-mini-tts`), all mixed with ~22 dB SNR room hum. Half of the incomplete clips are synthesized as full sentences and sliced mid-thought at an energy valley (preserving genuinely unfinished prosody); half are synthesized with natural trailing hesitations ("So if I, um…"). No model has ever seen these clips or their distribution.
2. **`human_public` (200 clips: 100 finished, 100 incomplete):** Real human English conversational speech sampled deterministically from `pipecat-ai/smart-turn-data-v3.2-test` (CC-BY-4.0, `synthetic=False`), half clean and half mixed with ~22 dB SNR room hum. **Distribution-overlap caveat:** see the training-data audit below — Smart Turn v3.2, Inworld SAVA, and Haku Machiwake all trained on `smart-turn-data-v3.2-train`, so their `human_public` scores benefit from same-distribution training relative to models that never saw `smart-turn-data`.

## Hardware Caveat

All CPU decision times measured here were collected on a **single Intel Xeon CPU thread** (Linux VM). **Morse runs on Apple Silicon** (M-series CPU + Neural Engine), where absolute latencies and relative rankings (especially for Core ML / Neural Engine builds vs fp32 ONNX) will differ significantly. Any Apple Silicon timings noted in parentheses below (such as Haku Machiwake's ~16 ms Core ML M1 figure or SAVA's ~3.8 ms M3 Max figure) are the **model authors' own claims from their model cards, unmeasured here**.

## Training-Data Overlap Audit (`smart-turn-data`)

Checked each model's Hugging Face model card, repository `NOTICE`, and dataset metadata:

| Model | Trained on `smart-turn-data`? | Documented Training Data |
|---|---|---|
| **Inworld SAVA** (`inworld/sava`) | **Yes (`v3.2-train`)** *(evaluates on `v3.2-test`)* | `inworld-ai/sava` `NOTICE`: `pipecat-ai/smart-turn-data-v3.2-train`, VoxConverse dev, VocalSound, synthetic speech (Tatoeba, FineWeb-2, C4), plus Inworld first-party/vendor data (~5,000 h total). |
| **Haku Machiwake** (`ShahirHF/haku-machiwake`) | **Yes (`v3.2-train`)** | HF card metadata: `pipecat-ai/smart-turn-data-v3.2-train`, plus real two-party dialogue (phone calls and meetings). |
| **Smart Turn v3.2** (`pipecat-ai/smart-turn-v3`) | **Yes (`v3.2-train`)** *(holds out `v3.2-test`)* | `pipecat-ai/smart-turn-data-v3.2-train` (human + synthetic, 23 languages). |
| **Scicom Whisper-Base** (`Scicom-intl/semantic-vad-eot-whisper-base`) | **No** | `Scicom-intl/semantic-vad-eot` (`AAdonis/multilingual_audio_alignments` read speech + telephony simulation + conversational dialogue). |
| **p99lab `turn-1-mini`** (`p99lab/turn-1-mini`) | **No** | AMI Meeting Corpus, ICSI Meeting Corpus, otoSpeech (161 h); explicitly excludes benchmark sets and `smart-turn-data`. |
| **NVIDIA Parakeet EOU 120M** (`nvidia/parakeet_realtime_eou_120m-v1`) | **No** | AMI, DialogStudio, Granary, Google Speech Commands, LibriTTS, NeMo ASR Set 3.0 (LibriSpeech, Fisher, NSC, VCTK, Europarl, MLS, Common Voice v7). |
| **Vogent-Turn-80M** (`vogent/Vogent-Turn-80M`) | **Not disclosed** *(gated on HF)* | Card describes fine-tuning SmolLM2-135M + Whisper encoder; exact training datasets are not publicly listed. |

## Headline Results: Zero-Overlap `synth_questions` Alone (120 Noisy 6-Accent Clips)

Ranked by AUC on `synth_questions` alone (zero training-data overlap for every model). CPU times are single-thread Intel Xeon:

- **Finished Caught %** = share of finished questions detected at the first 0.25 s pause (higher is better).
- **Wrong Cut-Off %** = share of mid-thought pauses wrongly cut off (lower is better).
- **Caught @ ≤ 5% / ≤ 10% Cut-Offs** = best finished-question recall achievable within that false cut-off cap (apples-to-apples across different score calibrations).

| Rank | Model | Size | Xeon CPU p50 / p90 | Licence | AUC | @0.5 (Caught / Cut-Off) | @0.7 (Caught / Cut-Off) | Caught @ ≤ 5% Cut-Offs | Caught @ ≤ 10% Cut-Offs |
|---:|---|---:|---:|---|---:|---:|---:|---:|---:|
| **1** | **Inworld SAVA** (`inworld/sava`, PyTorch CPU) | 51.1 MB | 17.3 / 18.6 ms *(160 ms step; author claims ~3.8 ms/40 ms on M3 Max, unmeasured)* | Apache-2.0 | **0.8906** | 81.7% / 20.0% | **75.0% / 11.7%** | **65.0%** *(t=0.78)* | **70.0%** *(t=0.74)* |
| **2** | **Scicom Whisper-Base** (`int8` ONNX) | 23.8 MB | 114.5 / 121.0 ms *(8 s window)* | Apache-2.0 | **0.8656** | 95.0% / 40.0% | 86.7% / 30.0% | **43.3%** *(t=0.86)* | **63.3%** *(t=0.81)* |
| **3** | **NVIDIA Parakeet EOU 120M** (`int8` ONNX) | 194.0 MB | 20.2 / 22.8 ms *(160 ms step)* | NVIDIA Open Model License | 0.8083 | 80.0% / 18.3% *(binary `<EOU>`)* | 80.0% / 18.3% | N/A *(no threshold)* | N/A |
| **4** | **Haku Machiwake** (`ShahirHF/haku-machiwake`) | 94 MB Core ML int8 *(408.5 MB fp32 ONNX)* | 424.4 / 451.3 ms *(fp32 ONNX; author claims ~16 ms Core ML on M1, unmeasured)* | Apache-2.0 | 0.8042 | 81.7% / 36.7% | 76.7% / 31.7% | 25.0% *(t=0.98)* | 41.7% *(t=0.96)* |
| **5** | **p99lab `turn-1-mini`** (`int8dyn` ONNX) | **7.0 MB** | **1.4 / 1.5 ms** *(160 ms step)* | Apache-2.0 | 0.7967 | 11.7% / 1.7% | 0.0% / 0.0% | 38.3% *(t=0.32)* | 40.0% *(t=0.28)* |
| **6** | **Smart Turn v3.2** *(Morse today, CPU int8)* | 8.7 MB | 60.6 / 65.5 ms *(8 s window; ~34 ms on Apple Silicon per ADR 0035)* | BSD-2-Clause | 0.7801 | 93.3% / 56.7% | 88.3% / 46.7% | 23.3% *(t=0.99)* | 38.3% *(t=0.98)* |
| — | **Vogent-Turn-80M** (`vogent/Vogent-Turn-80M`) | ~80M params | *Not run (gated on HF)* | Modified Apache-2.0 *(bars default use)* | — | — | — | — | — |

*LiveKit's turn detector was excluded because the LiveKit Model License forbids standalone use outside LiveKit Agents.*

### Combined Results: All 320 Clips (`human_public` + `synth_questions`)

*Note: `human_public` (200 clips) comes from `pipecat-ai/smart-turn-data-v3.2-test`, whose `train` split was used to train Smart Turn v3.2, Inworld SAVA, and Haku Machiwake. Treat `synth_questions` above as the clean cross-model ranking.*

| Model | `human_public` AUC (200 clips) | `human_public` @ ≤ 5% Cut-Offs | All 320 AUC | All 320 @0.5 (Caught / Cut-Off) | All 320 @0.7 (Caught / Cut-Off) | All 320 @ ≤ 5% Cut-Offs |
|---|---:|---:|---:|---:|---:|---:|
| **Inworld SAVA** *(trained on `v3.2-train`)* | **0.9898** | **96.0%** | **0.9658** | 91.2% / 11.2% | **85.6% / 6.2%** | **81.9%** *(t=0.77)* |
| **Haku Machiwake** *(trained on `v3.2-train`)* | **0.9898** | 93.0% | 0.9419 | 90.6% / 17.5% | 85.6% / 15.0% | 65.6% *(t=0.96)* |
| **Smart Turn v3.2** *(trained on `v3.2-train`)* | 0.9754 | 87.0% | 0.9094 | 95.0% / 26.9% | 90.6% / 21.2% | 45.6% *(t=0.98)* |
| **p99lab `turn-1-mini`** *(no `smart-turn-data`)* | 0.7496 | 28.0% | 0.7561 | 26.9% / 8.1% | 9.4% / 1.2% | 18.8% *(t=0.59)* |
| **Scicom Whisper-Base** *(no `smart-turn-data`)* | 0.6012 | 16.0% | 0.6776 | 71.9% / 45.0% | 63.7% / 33.8% | 21.2% *(t=0.90)* |
| **Parakeet EOU 120M** *(no `smart-turn-data`)* | 0.5800 *(76% / 60%)* | — | 0.6656 | 77.5% / 44.4% | 77.5% / 44.4% | N/A |

### Licence Notes

- **Vogent-Turn-80M (`vogent/Vogent-Turn-80M`):** Gated on Hugging Face (`gated=auto`, no HF token available) and released under a **modified Apache-2.0 licence** that forbids horizontal voice-agent platforms from selecting it as the default turn-detection model and requires end-users to explicitly choose "Vogent Turn Detector". It cannot ship as Morse's default.
- **NVIDIA Parakeet Realtime EOU 120M:** Released under the **NVIDIA Open Model License** (commercial and non-commercial use allowed, separate from MIT). It also outputs lowercase text without punctuation and would replace Morse's existing Parakeet TDT speech engine rather than sit beside it.
- **Smart Turn v3.2 (BSD-2-Clause), Inworld SAVA (Apache-2.0), Haku Machiwake (Apache-2.0), p99lab `turn-1-mini` (Apache-2.0), and Scicom Whisper-Base (Apache-2.0)** all have permissive licences compatible with shipping in an MIT-licensed app.

### Threshold Trade-Offs (`synth_questions` / All 320 Clips)

`synth_questions` (zero-overlap, 120 clips):

| Model | @ 0.30 (Caught / Cut-Off) | @ 0.50 (Caught / Cut-Off) | @ 0.70 (Caught / Cut-Off) | @ 0.85 (Caught / Cut-Off) |
|---|---:|---:|---:|---:|
| **Inworld SAVA** | 88.3% / 31.7% | 81.7% / 20.0% | **75.0% / 11.7%** | 48.3% / 0.0% |
| **Scicom Whisper-Base** | 98.3% / 65.0% | 95.0% / 40.0% | 86.7% / 30.0% | 46.7% / 6.7% |
| **Haku Machiwake** | 88.3% / 40.0% | 81.7% / 36.7% | 76.7% / 31.7% | 66.7% / 21.7% |
| **p99lab `turn-1-mini`** | 40.0% / 6.7% | 11.7% / 1.7% | 0.0% / 0.0% | 0.0% / 0.0% |
| **Smart Turn v3.2** | 93.3% / 61.7% | 93.3% / 56.7% | 88.3% / 46.7% | 81.7% / 40.0% |

All 320 clips:

| Model | @ 0.30 (Caught / Cut-Off) | @ 0.50 (Caught / Cut-Off) | @ 0.70 (Caught / Cut-Off) | @ 0.85 (Caught / Cut-Off) |
|---|---:|---:|---:|---:|
| **Inworld SAVA** | 95.0% / 16.9% | 91.2% / 11.2% | **85.6% / 6.2%** | 74.4% / 1.2% |
| **Haku Machiwake** | 95.0% / 20.6% | 90.6% / 17.5% | 85.6% / 15.0% | 79.4% / 9.4% |
| **Smart Turn v3.2** | 95.0% / 31.2% | 95.0% / 26.9% | 90.6% / 21.2% | 85.0% / 18.8% |
| **p99lab `turn-1-mini`** | 53.8% / 20.0% | 26.9% / 8.1% | 9.4% / 1.2% | 1.9% / 0.0% |
| **Scicom Whisper-Base** | 75.0% / 59.4% | 71.9% / 45.0% | 63.7% / 33.8% | 40.0% / 11.2% |

### Per-Accent AUC (`synth_questions`, 20 clips per accent with 22 dB room hum)

| Accent | Inworld SAVA | Scicom Whisper-Base | Haku Machiwake | p99lab `turn-1-mini` | Smart Turn v3.2 | Parakeet EOU |
|---|---:|---:|---:|---:|---:|---:|
| US (`us`) | **0.980** | 0.920 | 0.960 | 0.970 | 0.915 | 0.950 |
| UK (`uk`) | 0.920 | 0.870 | **0.950** | 0.920 | **0.950** | 0.750 |
| Canadian (`ca`) | 0.970 | 0.800 | 0.730 | **0.990** | 0.770 | 0.750 |
| Australian (`au`) | **0.940** | 0.880 | 0.930 | 0.820 | 0.770 | 0.700 |
| Indian (`in`) | 0.810 | **0.900** | 0.620 | 0.580 | 0.745 | **0.900** |
| Irish (`ie`) | 0.690 | 0.770 | 0.620 | 0.600 | 0.600 | **0.800** |

### Combining Two Models (and Morse's `OpenEnd` Guard)

`OpenEnd` uses Morse's exact open-word list (`Packages/MorseKit/Sources/MorseWake/OpenEnd.swift`) on the live Parakeet transcript:

| Combination | `synth_questions` AUC | `synth_questions` @ ≤ 5% / ≤ 10% Cut-Offs | All 320 AUC | All 320 @ ≤ 5% / ≤ 10% Cut-Offs |
|---|---:|---:|---:|---:|
| **`Inworld SAVA + OpenEnd`** | **0.907** | **65.0% / 70.0%** | 0.962 | 81.2% / 90.6% |
| `Scicom + OpenEnd` | 0.891 | 43.3% / 68.3% | 0.771 | 24.4% / 45.6% |
| `avg(Haku Machiwake, Inworld SAVA)` | 0.884 | 60.0% / 68.3% | **0.971** | **85.6% / 90.6%** |
| `avg(Scicom, p99lab) + OpenEnd` | 0.893 | 48.3% / 61.7% | 0.820 | 20.0% / 42.5% |
| `avg(Smart Turn, Scicom)` | 0.863 | 46.7% / 61.7% | 0.877 | 46.2% / 56.9% |
| `Haku Machiwake + OpenEnd` | 0.835 | 28.3% / 45.0% | 0.942 | 73.1% / 84.4% |
| `Smart Turn + OpenEnd` *(Morse today)* | 0.825 | 35.0% / 38.3% | 0.919 | 50.6% / 71.2% |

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
