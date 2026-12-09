# Open-weight speech models for Morse on Apple silicon (researched 2026-12-08)

This updates and extends three earlier notes:
- `Morse model providers at launch/stt_local.md` (2026-11-25)
- `research/assistant/notes/speech-out.md` §1 (2026-12-08)
- the measured rows in `docs/research/speech-providers.md` and `docs/research/cohere-transcribe.md`

Facts already settled there aren't repeated unless they changed. Nothing was installed or run. The only
calls were read-only HTTP and API requests (PyPI JSON, the HF model API, the Open ASR leaderboard's
public Gradio config, the TTS Arena's public JSON, `gh api`).

How to read this:
- **(unverified)** means the fact isn't confirmed on a primary page (model card, repo, licence file).
- **"Morse-measured"** means the number comes from Morse's own docs, measured on Savi's M4 Pro Mac mini.
- Every other number is a vendor or third-party claim and carries its source.

Context: Morse pins FluidAudio `from: "0.18.4"` and `Neywa-Labs/mlx-audio-swift` at exact `0.2.2`
(`Packages/MorseKit/Package.swift`). The mlx-audio-swift README now lists `Neywa-Labs/mlx-audio-swift`
as its SPM URL; the GitHub page fetched was `Blaizzy/mlx-audio-swift`.

---

## 0. What changed since 2026-11-25

- **FluidAudio 0.18.6 shipped today (2026-12-08).** It adds Cohere Transcribe 2.0 and 2.0 Nano. It
  makes Phonon-2.5 run on the Neural Engine by default. It adds a beta Kokoro v3 generator that runs
  entirely on the Neural Engine, and makes "Supertonic-3 int6" the default.
  - 0.18.5 (Nov 29) added Spanish and French Kokoro v3 voices.
  - 0.18.4 (Nov 19) added a Nemotron streaming v2 encoder for M2/M3 Neural Engines and Paradee-8M v1.3.
  - 0.18.2 made Pocket TTS `english_2026-10` the default.
  - 0.18.1 added LFM3-Audio-2B.
  - Source: [FluidAudio releases](https://github.com/FluidInference/FluidAudio/releases); release date
    from `gh api repos/FluidInference/FluidAudio/releases/latest` (v0.18.6, 2026-12-08T06:11Z).
- **The Open ASR Leaderboard was rescored on a new default set** (v1.18.1, "Last updated on 7 December
  2026").
  - The new default is 9 sets: AMI-Cleaned, Earnings22-Cleaned, Gigaspeech-Cleaned, SPGISpeech,
    URGENT24, Voice Arena Monsoon, Voxpopuli-AA-Cleaned, plus 2 private sets.
  - LibriSpeech is no longer in the default average, so **numbers are not comparable to the 5.3-6.2%
    figures in the Nov-25 note** (those came from a third-party blog on the old set).
  - Source: the leaderboard Space's `init.py` (`VERSIONS["07-12-2026"]`) and its rendered config,
    [Space](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard),
    [config JSON](https://hf-audio-open-asr-leaderboard.hf.space/config). The raw results dataset
    `hf-audio/open-asr-leaderboard-results` is not publicly downloadable (401).
- **mlx-audio is now Python 0.6.10 (2026-12-07)** ([PyPI](https://pypi.org/pypi/mlx-audio/json)).
  - The Swift port lists about 34 STT and 38 TTS entries
    ([mlx-audio-swift README](https://github.com/Blaizzy/mlx-audio-swift)).
  - New STT entries: Parakeet Ultra, Redux, Phonon-2/2.5, three Nemotron streaming/unified 0.6B models,
    Granite Speech 5.0 (2B and 470M TurboCTC), Qwen3-ASR plus the forced aligner, Cohere Transcribe 2,
    VibeVoice-ASR-Streaming-1.5B, Canary-1B-v2, Moonshine.
  - **Kokoro is not in mlx-audio-swift's TTS list.** It is in Python mlx-audio. Pocket TTS, Phonon,
    Qwen3-TTS, Soprano and Orpheus are in the Swift list.
- **Chatterbox is retired.** The repo says that as of August 2026 it is "retired research and is no
  longer maintained" ([resemble-ai/chatterbox](https://github.com/resemble-ai/chatterbox)). This
  confirms the "(UNVERIFIED)" note in speech-out.md.

---

## 1. STT table

Leaderboard columns:
- **OASR**: the leaderboard's default 9-set average WER (lower is better), with its rank out of 79
  entries, API models included.
- **RTFx**: the leaderboard's server-GPU throughput, not Mac speed.
- **VCB**: VoiceCodeBench entity match (higher is better). It is the closest public proxy for Morse's
  code words.

All leaderboard values come from the [Open ASR Leaderboard v1.18.1, 7 Dec 2026](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard).

| Model | Licence (weights / code) | Size | Mac runtime: FluidAudio (Core ML) / mlx-audio-swift / other | M-series speed (source) | Quality: OASR, VCB | Streaming | Timestamps | pip, no account |
|---|---|---|---|---|---|---|---|---|
| **Parakeet `bark-3.0`** (today) | CC-BY-4.0 | 427 MB | **FA yes** (in use) | Morse-measured: 61 ms p50 release→text, boosted | not on board. Morse: 26/65 code-word prompts | via FA sliding window | yes (TDT) | n/a |
| Parakeet TDT 0.6B v3 | **CC-BY-4.0**, "ready for commercial use" ([card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)) | 0.6B | FA yes; MLX yes (`mlx-community/parakeet-tdt-0.6b-v3`); parakeet-mlx | 155.6x RTFx M4 Pro, test-clean ([FA Benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md)) | 7.04 (#49), VCB 78.8 | NeMo chunked; parakeet-mlx `transcribe_stream` | word + segment ([card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)) | yes: `parakeet-mlx` 0.8.0 |
| Parakeet TDT 0.6B v2 | CC-BY-4.0 (Nov note) | 0.6B | FA yes | 145.8x M4 Pro (FA Benchmarks) | 6.93 (#44), VCB 85.7 | as v3 | yes | yes |
| **Parakeet Ultra** (Moondream post-train of v3) | **CC-BY-4.0** ([card](https://huggingface.co/moondream/parakeet-ultra)) | 0.6B, 627 M params | **FA yes** (`FluidInference/parakeet-ultra-coreml` @ `95eaa59`); **mlx-audio-swift yes** | 151x test-clean, M5 Pro ANE; 457x on 1 h Earnings-22 (FA Benchmarks) | **6.56 (#31)**, VCB 84.4. Card: 7-set 6.26→5.80 vs v3 | not stated | TDT, presumably yes (unverified) | weights ungated |
| **Fluid Speech Pro** (FluidVoice, on Ultra) | **CC-BY-4.0**, credit "Fluid Speech Pro by FluidVoice" ([card](https://huggingface.co/FluidVoice-Labs/fluid-speech-pro)) | 0.63B | card claims Core ML via FluidAudio, MLX via parakeet-mlx, ONNX. **Not in the FA README list** (unverified) | GPU 3,690x (board); no Mac number | **6.06 (#25)**, VCB 83.9. Best open model under 1B on the board | not stated | not stated | ungated (`46027a3`) |
| **Phonon-2.5 / 2.5-English** (Fermion, from v3) | **CC-BY-4.0**; CLI Apache-2.0 ([card](https://huggingface.co/FermionResearch/Phonon-2.5)) | **156 MB** download | **FA yes**, ANE by default since 0.18.6 (`ferdinandl007/phonon-2.5-ane-coreml`, ~358 MB); mlx-audio-swift yes | none published for 2.5; Phonon-2: 159x M5 Pro ANE (FA Benchmarks) | 7.05 (English, #51) / 7.16; VCB 82-83. Card: 7-set **4.82** (English) | mlx-audio: chunk streaming | **word-level** via `--json` (card) | ungated (`da20035`) |
| Parakeet Redux | CC-BY-4.0 (unverified on card) | ~178-220 MB | FA yes (macOS 15+); mlx-audio-swift yes | n/a | n/a | n/a | n/a | n/a |
| Parakeet Unified 0.6B / Nemotron Unified | NVIDIA "other" = OpenMDW (unverified) | 0.6B | FA yes; mlx-audio-swift `mlx-community/nemotron-labs-unified-asr-0.6b-8bit` | batch 123x, streaming 29x, M5 Pro (FA Benchmarks) | n/a | **yes** | n/a | ungated |
| **Nemotron Speech Streaming en 0.6B** | NVIDIA licence "other" | 0.6B | FA yes (+ v2 encoder for M2/M3 ANE in 0.18.4); mlx-audio-swift yes | 40-93x by chunk size (560-2240 ms), M5 Pro, test-clean 2.6-2.7% (FA Benchmarks) | 7.47 (#58), VCB 75.6 | **yes, cache-aware** | not stated | ungated (`ebe59e5`) |
| Nemotron 3.5 ASR Streaming 0.6B (40 locales) | **OpenMDW-1.1** ([card](https://huggingface.co/nvidia/nemotron-3.5-asr-streaming-0.6b)) | 0.6B | FA "Nemotron 3.5 Multilingual"; mlx-audio-swift yes | 76-147x M5 Pro (FA Benchmarks) | **11.09 (#77)**, VCB 59.8 | yes, 80-1120 ms chunks | not stated | `transformers>=5.13`; ungated |
| Nemotron 3.5 Transcribe 30B-A4B | OpenMDW-1.1 | 30B / 4B active | mlx-audio-swift lists a 4-bit build; FA has only a community "Lite" encoder port | Lite, Morse-measured: 163 ms, 69% word acc | 6.13 (#28) | no | n/a | too big |
| **Cohere Transcribe 2.0** | Apache-2.0, ungated | 2B | **FA 0.18.6**; mlx-audio-swift (`nativ-community/cohere-transcribe-2.0-8bit`) | Morse-measured: Core ML 602 ms, MLX-Python 183 ms p50 | **4.97 (#3, #1 open)**, VCB 87.8 | no | no | yes |
| **Cohere Transcribe 2.0 Nano** (shipped as 2nd model, ADR 0030) | Apache-2.0 (`5c711e6`, ungated) | 456 M params | FA 0.18.6; mlx-audio-swift (in Morse) | Morse-measured: MLX-Python 39 ms, Core ML 131 ms p50 | **5.77 (#16)**, VCB 86.6 | no | no | yes |
| **Qwen3-ASR 0.6B** | Apache-2.0 ([card](https://huggingface.co/Qwen/Qwen3-ASR-0.6B)) | 0.9B actual | mlx-audio-swift (Qwen3-ASR + ForcedAligner); `mlx-qwen3-asr` (Py) | **M4 Pro: 0.10 s (8-bit) / 0.17 s (fp16) on 2.5 s clip; 0.23/0.30 s on 10 s** ([mlx-qwen3-asr](https://pypi.org/project/mlx-qwen3-asr/)) | 7.07 (#52), VCB 80.8 | official: vLLM only; mlx-qwen3-asr does windowed re-decode | via Qwen3-ForcedAligner-0.6B | yes: `qwen-asr` 0.0.6, `mlx-qwen3-asr` 0.4.4 |
| Qwen3-ASR 1.7B | Apache-2.0 | 1.7B | same | M4 Pro: 0.36 s on 2.5 s, 0.73 s on 10 s fp16 (same source). Morse-measured PyTorch: 356 ms, **29/65 code words** (best) | 6.15 (#29), VCB 86.6 | as above | as above | yes |
| Granite Speech 5.0 2B | Apache-2.0 ([card](https://huggingface.co/ibm-granite/granite-speech-5.0-2b)) | 2.3B | mlx-audio + mlx-audio-swift; GGUF / llama.cpp | none found | 6.68 (#35), **VCB 72.9** | no (≤2 min segments) | no | `transformers>=4.52.1`, ungated |
| Granite Speech 5.0 470M **TurboCTC** | Apache-2.0 ([card](https://huggingface.co/ibm-granite/granite-speech-5.0-470m-turboctc)) | 473 M params | mlx-audio (Py) + mlx-audio-swift; transcribe.cpp GGUF | none on Mac; GPU 21,434x (board) | 7.41 (#56), **VCB 58.0** | not stated | word, audio.cpp only | `transformers>=5.16`, ungated |
| Canary-Qwen 2.5B | CC-BY-4.0, commercial OK ([card](https://huggingface.co/nvidia/canary-qwen-2.5b)) | 2.5-3B | **none on Mac** (NeMo, Linux/Windows) | n/a | 6.92 (#43) | no | no | NeMo from git, heavy |
| Canary-1B-v2 | CC-BY-4.0 ([card](https://huggingface.co/nvidia/canary-1b-v2)) | 978M | mlx-audio-swift (`Mediform/canary-1b-v2-mlx-q8`, community) | n/a | 8.43 (#63) | no | word + segment | NeMo |
| Whisper large-v3-turbo | MIT ([card](https://huggingface.co/openai/whisper-large-v3-turbo)) | 809M, 1.5 GB | WhisperKit (Core ML), whisper.cpp v1.9.6 (MIT), mlx-audio, FA no | Morse-measured WhisperKit 444 ms | 8.75 (#66); TheStage turbo fine-tune 5.65 | WhisperKit `--stream` | word | yes: `mlx-whisper`, `mlx-audio` |
| Whisper large-v3 | MIT | 1.55B | same | slower than turbo | 8.24 (#61) | | word | yes |
| Distil-large-v3.5 | MIT ([card](https://huggingface.co/distil-whisper/distil-large-v3.5)) | 756M, English | whisper.cpp, faster-whisper; mlx-audio (`distil-large-v3` listed) | 1.46x turbo on long-form (card, GPU) | card short-form 7.10 vs turbo 7.25; not on board | no | yes | yes |
| Moonshine (v2 streaming: tiny/small/medium) | **MIT, every language and size**; legacy non-English non-streaming models are non-commercial ([repo](https://github.com/moonshine-ai/moonshine)) | medium 245M, 263 MB | official `moonshine-swift` (ONNX, CPU); mlx-audio-swift (tiny) | Morse-measured medium streaming: 72 ms final, 845 ms first words | not on board; docs: medium 6.65% old-set (Nov note) | **yes** | n/a | yes: `moonshine-voice` 0.1.6 |
| Kyutai STT 1B en/fr; 2.6B en | CC-BY-4.0 weights; MIT/Apache code ([repo](https://github.com/kyutai-labs/delayed-streams-modeling)) | 1B / 2.6B | `moshi-mlx` (Py), `kyutai/stt-1b-en_fr-mlx` @ `2b99572`; moshi-swift for iOS; not in FA or mlx-audio-swift | no Mac number published | not on board | **yes**, 0.5 s / 2.5 s delay | **word** | yes: `moshi-mlx` 0.3.0 |
| Voxtral Mini 3B (2507) | Apache-2.0 (Nov note) | 3B | mlx-audio + mlx-audio-swift | n/a | 8.32 (#62) | no | n/a | yes |
| Voxtral Small 24B | Apache-2.0 | 24B | MLX | n/a | 7.44 (#57) | no | | too big |
| Voxtral Mini 4B Realtime | Apache-2.0 | 4B, 8.9 GB | mlx-audio + mlx-audio-swift | Morse-measured PyTorch: 960 ms streaming finish | 9.72 (#72) | yes | n/a | yes |
| VibeVoice-ASR (8B) / ASR-Streaming-1.5B | **MIT** ([card](https://huggingface.co/microsoft/VibeVoice-ASR-HF)) | 8B / 2.8 GB | mlx-audio-swift (Streaming-1.5B), mlx-audio | n/a | 9.54 (#71) | 1.5B: yes (by name) | yes, with diarization; **hotwords** | ungated |
| Phi-4-multimodal | MIT ([card](https://huggingface.co/microsoft/Phi-4-multimodal-instruct)) | 5.6B | not in FA or mlx-audio-swift | n/a | card claims 6.14% (old set, Mar 2025); not on current board | no | no | yes, heavy |
| Kroko-ASR-XL-EN-Offline | **Kroko Community License 2.1**: commercial use only under US$1M group revenue, no fine-tuning, attribution required ([card](https://huggingface.co/Banafo/Kroko-ASR-XL-EN-Offline)) | 148M Zipformer | sherpa-onnx; MLX encoder | **M5 Max: 30 s in 152 ms CPU (197x), 1,220x with MLX encoder** (card) | 6.59 (#33) | no | commercial option only | **gated** (form) |
| SpeedASR-v1-65M | Apache-2.0 ([card](https://huggingface.co/SpeedAudio261119/SpeedASR-v1-65M)) | 65M Zipformer | ONNX export, parity unchecked; no Mac | n/a | 7.38 (#55) | no | n/a | Linux/CUDA pinned |
| LFM3-Audio-2B | **LFM Open License v1.0**: commercial use limited above **$10M annual revenue** ([LICENSE](https://huggingface.co/LiquidAI/LFM3-Audio-2B/raw/main/LICENSE)) | 2B | **FA 0.18.1** (ASR, live ASR, TTS); MLX-VLM, GGUF | none on Mac | card: 6.23 (ESB, old set) | live ASR ~0.96 s chunks | n/a | ungated |

Not listed above: many mlx-audio-swift entries that are big or too new to judge (MiMo-V2.5-ASR, SOV-Transcribe-1,
Higgs-Audio v3 STT, Ming-3.0 ASR Tiny, GLM-ASR-Nano, Fun-ASR-Nano, FireRedASR2, Orukeet). SOV-Transcribe-1
scores 5.96 (#21) and orukqwen-asr-1.7b 5.97 (#23) on the board. Neither has a Mac speed number (unverified fit).

### STT notes

- **Top of the board (v1.18.1, 7 Dec 2026).** The open-weight leaders by default 9-set WER:
  - Cohere Transcribe 2.0: 4.97, RTFx 8,718
  - ishiki-asr-1.0: 5.02 (RTFx 281)
  - KrokoMusci: 5.49
  - oruk-fourier-2b: 5.52
  - TheStage whisper-large-v3-turbo: 5.65 (RTFx 1,211)
  - Musci-ASR-qwen: 5.70
  - Cohere Nano: 5.77 (RTFx 20,472)

  The best sub-1B models:
  - Fluid Speech Pro: 6.06
  - Parakeet Ultra: 6.56
  - Kroko XL: 6.59 (gated licence)
  - ARK-ASR-0.6B: 6.75

  Ranks 1-2 are closed APIs (yoob 4.47, Zoom 4.87). The "Avg scripted / conversational" view also puts
  Cohere 2.0 first (6.99).
- **Code-word proxy (VCB).** Among open models, Fluid Speech Pro, Ultra, Cohere, Qwen3-ASR 1.7B and
  Voxtral sit at 84-90. Granite 5.0 (73, and 58 for TurboCTC) and Nemotron 3.5 streaming (60) are
  clearly worse at named entities. That matches Morse's own finding that Nemotron Lite was weak (69% word accuracy).
- **Parakeet derivatives are the cheap win.** Ultra, Fluid Speech Pro and Phonon-2.5 have the same
  architecture as Parakeet v3, are CC-BY-4.0 and ungated, and two of them already ship in FluidAudio.
  FA's own benchmark has Ultra at the same speed as v3 with lower WER (2.13 vs 2.27 on test-clean,
  13.5 vs 16.5 on Earnings-22).
  - **Unknown:** whether FluidAudio's CTC vocabulary boosting (Morse's word checker) works with them.
    The boost uses a separate CTC 110M model, so it probably does (unverified).
  - **Unknown:** whether any of them beats `bark-3.0`, a different English-only Parakeet that isn't on
    the board, on Morse's code words.
- **Timestamps.** Parakeet-family models give word timestamps (TDT), as do Whisper, Kyutai and
  Canary-1B-v2. Qwen3-ASR needs its forced aligner, which mlx-audio-swift includes. Cohere has none.
- **Streaming.** These are the open choices with a Mac path:
  - Nemotron Speech Streaming en 0.6B (FA, mlx-audio-swift)
  - Parakeet Unified (FA)
  - Moonshine v2 (Swift)
  - Kyutai STT (Python MLX only)
  - Voxtral Realtime (too slow here)
  - LFM3 live ASR (FA)

  Nemotron Speech Streaming en has the best published WER of these that runs in FA.

---

## 2. TTS table

Ranks:
- **TTS Arena V2**: [public JSON](https://tts-agi-tts-arena-v2.hf.space/api/leaderboard?type=tts),
  fetched 2026-12-08. It has 47 ranked models. Its `open` flag is unreliable: Chatterbox shows
  `open:false`.
- **AA**: Artificial Analysis speech arena,
  [open-weights filter](https://artificialanalysis.ai/text-to-speech/leaderboard?open_weights=true),
  undated, 20 open models listed.

| Model | Licence (weights / code) | Size | Mac runtime: FluidAudio / mlx-audio-swift / other | M-series speed (source) | Quality rank | Streaming | Word timestamps | pip, no account |
|---|---|---|---|---|---|---|---|---|
| **Kokoro-82M v1.0** (Morse's assistant voice) | Apache-2.0 ([card](https://huggingface.co/hexgrad/Kokoro-82M)); Python `kokoro` uses misaki + espeak-ng | 82M, ~330 MB | **FA yes** (Kokoro ANE v3; all-ANE beta in 0.18.6); **mlx-audio-swift: not listed**; mlx-audio Py yes; ONNX | FA: 36-54 ms median for ~3-3.7 s audio, M5 Pro; Core ML 23.2x / MLX 23.8x RTFx, M4 Pro (FA Benchmarks) | **Arena #29, Elo 1476±20, top open-flagged**; AA #72 (1058) | sentence-chunked | Py English only | yes: `kokoro` 0.9.4 (needs espeak-ng); `mlx-audio` |
| **Phonon 31m** (Gradium) | **Apache-2.0**, commercial OK ([card](https://huggingface.co/gradium/phonon-31m-en)) | 31M (41M with tokenizer); q8 GGUF 64.5 MB; FA ~171 MB | **FA yes** (macOS 15+); **mlx-audio-swift yes** (31m, 40m); Core ML Swift guide; `ptts` | ~20x real time on ANE (FA README) | **AA #50, Elo 1103, above Kokoro (1058)**; not on TTS Arena | **yes** | not stated | yes: `ptts` 0.8.2 (2026-12-08, "No PyTorch"), ungated `0a16041` |
| **Pocket TTS** (Kyutai) | code MIT; weights CC-BY-4.0; per-voice licences vary ([repo](https://github.com/kyutai-labs/pocket-tts)) | ~100M; new 2026-10 English variants 18.2M / 6.9M / 1.9M | **FA yes** (default pack `english_2026-10`); mlx-audio-swift yes (`mlx-community/pocket-tts`) | ~6x real time on MacBook Air M4 CPU, ~200 ms to first chunk (repo) | not ranked | yes | community fork only | `pocket-tts` 4.0.1. **`kyutai/pocket-tts` is gated (auto)**; `kyutai/pocket-tts-without-voice-cloning` is ungated |
| **Kitten TTS 2 nano** | Apache-2.0, including voices and G2P ([card](https://huggingface.co/KittenML/kitten-tts-2-nano)). Non-nano `kitten-tts-2` is licence "other" | ~17M per language; 17.4 MB int8 / 8.8 MB int4 | ONNX CPU; mlx-audio (0.8 only); not in FA or mlx-audio-swift | none published | not ranked | not stated | no | yes: `kittenml` 0.9.9, ungated `0843ae6` |
| Kitten TTS 0.8 nano/micro/mini | Apache-2.0 | 15-80M | ONNX; mlx-audio | n/a | n/a | no | no | yes |
| Paradee 8M (Kokoro distill) | not stated (unverified) | 11 MB int8 | FA only (beta) | ~100x real time on CPU (FA README) | n/a | n/a | n/a | n/a |
| Supertonic-3 | **OpenRAIL-M** (use-based restrictions; commercial terms not stated on card) ([card](https://huggingface.co/Supertone/supertonic-3)) | ~99M, 31 languages | ONNX; FA 0.18.6 sets an "int6 default" (release note; not in README list) | vendor M4 Pro numbers are for v2 (speech-out.md) | not ranked | not stated | no | yes: `supertonic` 1.3.1 |
| Qwen3-TTS 0.6B / 1.7B | Apache-2.0 ([card](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-Base)) | 0.9B actual | mlx-audio-swift + mlx-audio; Argmax TTSKit | none on Mac; 97 ms first packet on GPU (card) | not ranked | yes | no | yes: `qwen-tts` 0.1.1; MLX `mlx-community/Qwen3-TTS-12Hz-0.6B-Base-8bit` @ `50f45ef` |
| Soprano 1.1 80M | Apache-2.0 ([card](https://huggingface.co/ekwek/Soprano-1.1-80M)) | 80M, English | mlx-audio-swift + mlx-audio; MPS | card: 20x real time on CPU, <250 ms streaming on CPU | not ranked | yes | no | `soprano-tts` 0.2.0, but the **wheel is CUDA-only** (card) |
| Chatterbox / Turbo 350M / Nano 110M / Multilingual V3 | code MIT; weights MIT on HF (`ResembleAI/chatterbox-turbo`); Perth watermark on every output | 110-500M | FA beta (Multilingual 520M, Nano 110M); mlx-audio Py | Nano ~3x real time on 8 CPU cores (repo) | **Arena #26, Elo 1489** (higher than Kokoro); AA #90 | no | no | `chatterbox-tts` 0.1.7. **Retired Aug 2026** |
| Kyutai TTS 1.6B en/fr | CC-BY-4.0 ([card](https://huggingface.co/kyutai/tts-1.6b-en_fr)) | 1.8B actual | `moshi-mlx` script (`tts_mlx.py --quantize 8/4`) | none on Mac; audio lags text 1.28 s by design | not ranked | streams text in | DSM capability (speech-out.md) | `moshi-mlx` 0.3.0 |
| MeloTTS English | MIT (HF tag, `myshell-ai/MeloTTS-English`) | small (unverified) | mlx-audio + mlx-audio-swift (`mlx-community/MeloTTS-English-MLX`) | n/a | n/a | mlx-audio: yes | no | `melotts` 0.1.1 is from 2024 and stale |
| NeuTTS Air | Apache-2.0 tag ([card](https://huggingface.co/neuphonic/neutts-air)); Perth watermark; espeak-ng required | 0.7B | GGUF / llama.cpp, ONNX decoder | "real time on mid-range devices" (card); RTF 0.34-0.39 M4 Pro Q8 (Supertone table, speech-out.md) | NeuTTS Max (not Air) Arena #35 | not stated | no | `neutts` 1.4.1, but **repo gated (auto)** |
| VibeVoice-Realtime 0.5B | MIT, but **"research and development purposes only"** ([card](https://huggingface.co/microsoft/VibeVoice-Realtime-0.5B)) | 0.5B (1B in metadata) | mlx-audio-swift (`mlx-community/VibeVoice-Realtime-0.5B-8bit`) | ~300 ms first audio (card, hardware unspecified) | VibeVoice 1.5B AA #95 | yes | no | ungated |
| Voxtral TTS 4B (2603) | **CC BY-NC 4.0** ([card](https://huggingface.co/mistralai/Voxtral-4B-TTS-2603)) | 4B | mlx-audio + mlx-audio-swift | none on Mac; 70 ms on H200 | AA #53 (1096) | yes | no | **non-commercial, skip** |
| Fish OpenAudio S1-mini | **CC-BY-NC-SA-4.0**, gated (HF API `fishaudio/s1-mini`) | 0.5B | mlx-audio (Fish S1 DAC) | n/a | AA #80 | n/a | no | **skip** |
| Fish Audio S2 Pro / Drama 3 | S2 Pro: **Fish Audio Research License, non-commercial** ([card](https://huggingface.co/fishaudio/s2-pro)) | ~5B | mlx-audio-swift (S2 Pro 8-bit); mlx-audio (Drama 3 4-bit) | n/a | **Drama 3 AA #9 (1279), top open**; S2 Pro AA #49 | yes | no | **skip** (Drama 3 licence not checked) |
| F5-TTS v1 | code MIT; **weights CC-BY-NC** ([repo](https://github.com/SWivid/F5-TTS)) | 335M (unverified) | `f5-tts-mlx` (community) | n/a | n/a | no | no | **skip** |
| Orpheus 3B | Apache-2.0 tag, on a Llama-3.2-3B base ([card](https://huggingface.co/canopylabs/orpheus-3b-0.1-ft)); **gated** | 3-4B | mlx-audio-swift (`mlx-community/orpheus-3b-0.1-ft-bf16`) | ~200 ms on GPU (card) | n/a | yes | no | gated |
| Sesame CSM-1B | Apache-2.0, **gated**, Llama backbone ([card](https://huggingface.co/sesame/csm-1b)) | 1-2B | mlx-audio (`mlx-community/csm-1b`) | n/a | n/a | no | no | gated |
| Dia 1.6B / Dia2 1B-2B | Apache-2.0, but Dia2 is **"research and educational use"** ([card](https://huggingface.co/nari-labs/Dia2-2B)) | 1.6-2B | mlx-audio + mlx-audio-swift (Dia 1.6B) | n/a | n/a | Dia2 yes | no | skip for an assistant voice |
| Piper (piper1-gpl) | **GPL-3.0** code, embeds espeak-ng ([repo](https://github.com/OHF-Voice/piper1-gpl)) | 15-60M | ONNX | real time on a Raspberry Pi (speech-out.md) | n/a | third-party | no | `piper-tts` 1.9.0. **GPL rules it out of the app** |
| LFM3-Audio-2B (TTS head) | LFM Open License v1.0 (commercial cap at $10M revenue) | 2B | **FA 0.18.1** | codec 87x real time on 1 M4 Max CPU thread (card) | card: UTMOSv2 3.83 | yes | no | ungated |

Other open entries on the arenas:
- **TTS Arena** (open-flagged): Veena #38, Tontaube V1 #40, CosyVoice 2.0 #42, Fluxions Vui #43.
- **AA open-weights**: Breeze TTS 2 #16, Ming-3.0-tts #29, Step Audio EditX #52, Magpie-Multilingual 357M
  #70, Maya1 #76, Higgs Audio V3 #85.
- Breeze TTS 2, Ming-3.0 and Maya are in mlx-audio-swift. None of their licences or Mac speeds were
  checked (unverified).

### TTS notes

- **No open model is near the top of either arena.**
  - TTS Arena: proprietary models hold #1-#25. Chatterbox (#26, 1489) and Kokoro (#29, 1476) are the
    best open entries, both about 200 Elo below #1.
  - AA open-weights: led by Fish Drama 3 (non-commercial-family licence) and Breeze TTS 2.
  - Among commercially usable small models on AA, **Phonon 31M (1103) ranks above Kokoro (1058)**.
    That's one arena, and Phonon isn't on TTS Arena, so it's a weak signal.
- **Licences that rule a model out for an MIT app** (non-commercial, research-only, GPL or gated):
  Voxtral TTS, Fish S1-mini and S2 Pro, F5-TTS, VibeVoice-Realtime, Dia2, Piper, Kroko (STT). Orpheus,
  CSM, NeuTTS and Pocket TTS's cloning repo are gated behind a HF click.
- **Word timestamps**: no local TTS in FluidAudio or mlx-audio-swift documents them. This is unchanged
  from speech-out.md.

---

## 3. Recommendation for Morse

**STT: worth adding (cheap, in dependencies Morse already has)**
1. **Parakeet Ultra in FluidAudio** (`FluidInference/parakeet-ultra-coreml` @ `95eaa59`, CC-BY-4.0).
   - It's the same engine class as today, at the same speed (151x vs 149-152x on M5 Pro, FA Benchmarks),
     with ~0.5 points better WER on the board than v3/v2.
   - Next step: add it to `Tools/speech-bench` (FluidAudio already loads it) and run `just eval` against
     `bark-3.0` plus the word checker. Only switch if code words don't get worse.
   - Also try **Phonon-2.5-English** (FA, 156 MB, word timestamps) in the same run.
2. **Fluid Speech Pro** (`FluidVoice-Labs/fluid-speech-pro` @ `46027a3`, CC-BY-4.0 plus a credit line)
   is the best sub-1B open model on the board (6.06). Its card claims a FluidAudio Core ML build, but
   FluidAudio's README doesn't list it (unverified). Bench it via parakeet-mlx or mlx-audio first.
3. **Qwen3-ASR 0.6B via mlx-audio-swift**, only if code words remain the gap.
   - It's Apache-2.0, 0.10-0.17 s on a 2.5 s clip on M4 Pro (mlx-qwen3-asr).
   - It's the only small model with a context prompt for biasing.
   - The 1.7B got Morse's best code-word count (29/65) but costs 9 GB through PyTorch.
4. **Streaming partials (later):** Nemotron Speech Streaming en 0.6B in FluidAudio, which has an
   M2/M3 encoder since 0.18.4.

Don't add: Canary-Qwen (no Mac path), Granite 5.0 (weak entities), Nemotron 3.5 streaming (11% WER),
Voxtral, VibeVoice-ASR and Phi-4 (big), Kroko (gated, revenue cap), Kyutai STT (Python only, 0.5-2.5 s delay).

**TTS: worth adding**
1. **Keep Kokoro (FluidAudio) as the default.** It's the best-ranked open model on TTS Arena that's
   still maintained, and fast on the ANE.
2. **Phonon 31m** (`gradium/phonon-31m-en` @ `0a16041`, Apache-2.0).
   - It's in both FluidAudio and mlx-audio-swift, streams, and is about 65-171 MB.
   - It beats Kokoro on AA. It's the best candidate for "audio starts immediately".
   - A blind listening test against Kokoro is the deciding step.
3. **Pocket TTS** (already in FluidAudio). Use the non-cloning voices only, which avoids the gated
   repo and per-voice licence questions.
4. **Kitten TTS 2 nano** (Apache-2.0, 9-17 MB per language) only as a tiny fallback; there's no Swift
   runtime besides ONNX, which Morse already links (`onnxruntime-swift-package-manager`).

Don't add: Chatterbox (retired, watermark), Qwen3-TTS (good but 0.9B and no Mac numbers; revisit for
multilingual), and everything with an NC, research-only or GPL licence above.

### Easy to benchmark locally (pip, no account, ungated)

| What | Install | Model id @ revision |
|---|---|---|
| Parakeet v3 / Ultra / Fluid Speech Pro, MLX | `pip install parakeet-mlx==0.8.0` | `mlx-community/parakeet-tdt-0.6b-v3` @ `ed2b7e8`. Ultra `moondream/parakeet-ultra` @ `73175eb` and `FluidVoice-Labs/fluid-speech-pro` @ `46027a3`: parakeet-mlx loading of these is unverified (FSP card says it works) |
| Many STT and TTS, MLX | `pip install mlx-audio==0.6.10` | e.g. `ibm-granite/granite-speech-5.0-470m-turboctc` @ `b8e0718`, `mlx-community/nemotron-labs-unified-asr-0.6b-8bit` @ `b7108f1`, `mlx-community/Kokoro-82M-bf16` @ `a71e4d3`, `mlx-community/Qwen3-TTS-12Hz-0.6B-Base-8bit` @ `50f45ef` |
| Qwen3-ASR with timestamps and streaming, MLX | `pip install mlx-qwen3-asr==0.4.4` | `Qwen/Qwen3-ASR-0.6B` @ `5eb1441` (+ `Qwen/Qwen3-ForcedAligner-0.6B`) |
| Moonshine v2 | `pip install moonshine-voice==0.1.6` | Moonshine's own server (as already measured) |
| Kyutai STT | `pip install moshi-mlx==0.3.0` | `kyutai/stt-1b-en_fr-mlx` @ `2b99572` |
| Phonon TTS | `pip install ptts==0.8.2` | `gradium/phonon-31m-en` @ `0a16041` |
| Pocket TTS | `pip install pocket-tts==4.0.1` | `kyutai/pocket-tts-without-voice-cloning` @ `0fc1853`. Whether the package's default download hits the gated `kyutai/pocket-tts` is unverified: check before a headless run |
| Kitten TTS 2 | `pip install kittenml==0.9.9` | `KittenML/kitten-tts-2-nano` @ `0843ae6` |
| Supertonic-3 | `pip install supertonic==1.3.1` | `Supertone/supertonic-3` @ `3cadd1e` |

The FluidAudio models (Ultra, Phonon-2.5, Nemotron streaming, Pocket, Phonon TTS, Kokoro) are easiest
to bench in Swift through `Tools/speech-bench`, which already links FluidAudio 0.18.6. No pip needed.

## Gaps

- No independent Mac latency numbers were found for Granite 5.0, Nemotron 3.5 streaming, Fluid
  Speech Pro, Kyutai STT/TTS, Qwen3-TTS, Supertonic-3, Kitten 2 or Soprano.
- Whether FluidAudio's vocabulary boosting works with Ultra, Phonon-2.5 or Fluid Speech Pro wasn't checked.
- Licences not opened: Parakeet Redux, Paradee, Fish Drama 3, Breeze TTS 2, and Granite's `-nc` variant
  (on the board, with no card checked).
- The meaning of OpenMDW-1.1 (Nemotron) was not read.
- The Artificial Analysis snapshot is undated.
- The Open ASR raw CSV is not public. Numbers come from the Space's rendered config at v1.18.1.
