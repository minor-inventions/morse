# Pick providers by API shape first

Research date: 2026-11-25. Every web page cited here was read on that date unless another date is given. Prices and model names in this market change monthly. Anything not confirmed against a fetched page is marked **(unverified)**.

## Summary

If the user picks a provider per job, most of the work comes down to how few "shapes" of API Morse has to speak. **Language models are mostly solved already.** The two adapters Morse has today (OpenAI-style chat and Anthropic Messages) reach nearly every cloud provider and every local runner. **Speech to text and text to speech are different.** Batch audio has one common shape (OpenAI's `/audio/transcriptions` and `/audio/speech`). Streaming, which is what makes cloud speech fast enough, has no common shape: each vendor needs its own small adapter. Local options send nothing and need no key, so they fit Morse's privacy promise best. The cloud options mostly keep your data up to 30 days, and zero retention is usually sold only to big customers.

### What we're doing (decided 2026-11-25)

Savi asked for the best product and left the calls to the CTO. These are the calls. The tables below still show every option, so any of this can be revisited with the evidence in front of you.

| Capability | At launch | Next, once measured | Not doing |
|---|---|---|---|
| Speech to text | Local only: the Parakeet family through FluidAudio | Parakeet Ultra and Nemotron Streaming through `just eval`; one streaming cloud vendor (Deepgram or AssemblyAI) only if it beats Parakeet on code words | Batch cloud STT, Apple SpeechAnalyzer as an engine |
| Text to speech | Nothing yet: Morse doesn't speak until the assistant stage | Local Kokoro or PocketTTS through FluidAudio first; then ElevenLabs over WebSocket and one OpenAI-style `/audio/speech` adapter | Cartesia, Inworld and others until a user asks |
| Language models | Anthropic, plus OpenAI-compatible presets for OpenAI, OpenRouter, Gemini, Groq, Ollama and LM Studio | Apple Foundation Models for cleanup, if it passes `just eval --set evals/prose.json` and the latency trace | A Responses adapter until the assistant needs it |

Out of the box, nothing in the cloud is picked: no cloud provider gets your words until you choose one and add a key. That stays, for privacy reasons, not as a hedge.

### The calls, and why

1. **No cloud speech to text at launch.** Parakeet turns a 10-second clip into text in about 65 ms on the Mac. Any cloud provider adds a network round trip, a bill and your voice leaving the Mac. Cloud only wins on accuracy and languages, and nobody has measured it on technical words. So it has to earn its place in `just eval` first.
2. **If cloud STT comes, it's streaming, not batch.** Batch uploads the whole clip after release. That can't beat a local model that's already done. Streaming sends audio while the key is held, so only "finish" crosses the network on release.
3. **Deepgram and AssemblyAI are the first two to test.** Deepgram has a per-request flag that keeps your audio out of training. AssemblyAI keeps nothing from streaming once the account opts out, and takes 100 keyterms included in the price. ElevenLabs and OpenAI are next if neither wins.
4. **Privacy flags are on in code, for everyone.** Deepgram's `mip_opt_out=true` on every request, and OpenRouter's `provider.zdr: true` on every request. If a model isn't served under zero retention, Morse says so instead of quietly dropping the flag.
5. **Gemini goes in, with one honest line.** It's an OpenAI-compatible preset, so it costs almost nothing to add. The line under it says free-tier keys are used by Google to improve its products, and paid keys aren't.
6. **Voices start local.** Kokoro and PocketTTS run through FluidAudio, which Morse already ships, and send nothing. ElevenLabs is the cloud pick for quality and speed. Three TTS companies shut down in 16 months, so the `TextToSpeech` protocol keeps any vendor one file away from removal.
7. **Apple's on-device model is the cleanup experiment to run next.** It's the only cleanup that needs no key and no install. It ships only if it passes the prose evals and stays under a second. Apple changes it with each macOS update, so the evals rerun on every release.
8. **One ADR per capability, not per vendor.** "Audio to a cloud STT" is one decision whether it's Deepgram or AssemblyAI. A new vendor inside an approved capability needs a line in that ADR, not a new one.
9. **PLAN.md's "Local default" column becomes "Local (no key)".** Changed in this PR.

Before more cleanup presets ship: check that Claude Haiku 5.5 accepts the `thinking: disabled` that Morse sends (`just test-cleanup`). The research couldn't confirm it.

---

## Speech to text: local is fast, cloud is for accuracy and languages

Morse already transcribes on the Mac with Parakeet through FluidAudio. On an M4 Pro that runs at about 145–155× real time ([FluidAudio benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md)). So the speech model is not what makes Morse slow. A cloud provider can only beat that if Morse streams audio while the key is held, so that on release only a "finish now" message and the final text cross the network. Uploading the whole clip after release adds upload time on top of the vendor's processing.

On accuracy, cloud leads. On Artificial Analysis's word error benchmark, the best public cloud model (ElevenLabs Scribe v3) gets 1.95% of words wrong. Parakeet v3, close to what Morse runs, gets 4.55% ([Artificial Analysis STT](https://artificialanalysis.ai/speech-to-text)). That benchmark uses general speech (meetings, earnings calls), not code words.

**Update, 2027-01-01.** [VoiceCodeBench](https://huggingface.co/datasets/besimple-ai/voice-code-bench) publishes recordings with written reference values. [The public evaluation](../development.md#public-evaluations) now checks commands, flags, paths, environment variables and code symbols.

### Cloud speech to text

Figures read 2026-11-25. WER = share of words wrong on Artificial Analysis's batch test (lower is better). Streaming WER is not published in a form I could read.

| Provider / model | Streaming / time to final | Accuracy (AA WER, batch) | Custom vocabulary | Price per hour | Data handling | Swift shape | Languages | Notes |
|---|---|---|---|---|---|---|---|---|
| **Deepgram** Nova-3, Flux | WebSocket. "Sub-300 ms" claimed (unverified) | Nova-3 5.18%, but fastest at 637× | Keyterms, +$0.08/hr; limit unknown | Nova-3 $0.29 streaming (promo), $0.26 batch | Uses audio for training unless each request says `mip_opt_out=true`. Morse can set this in code | Plain WebSocket, `Authorization: Token` (unverified) | Nova-3 broad; Flux English; Flux Multilingual 11 | $200 free credit, no card |
| **AssemblyAI** STT-3.7-Realtime | WebSocket, force-finalize message | STT-3.7 2.51% | 100 terms, included, changeable mid-stream | $0.30 (billed on session time) | Streaming keeps nothing if you opt out of training. How you opt out is unclear (unverified) | Plain WebSocket | 32 | $50 free credit. Pricing page dated 2026-11-10 |
| **ElevenLabs** Scribe v3 Live | WebSocket. Latency claims conflict: 150 ms vs 780 ms (both unverified) | Scribe v3 1.95% (best) | Keyterms, +$0.05/hr; limit unknown | $0.22 streaming, $0.20 batch | Zero retention listed only for the medical tier; likely enterprise only (unverified) | Plain WebSocket, `xi-api-key` (unverified) | Broad (not checked) | Same key works for its TTS |
| **OpenAI** `gpt-live-transcribe` / `gpt-transcribe` | Live: realtime WebSocket only, latency "tunable", no figures | GPT Transcribe 3.31% | "Keyword hints" and free-text context | $1.02 streaming (highest); batch $0.27 (unverified) | No training by default. Realtime kept 30 days; batch transcription not kept for abuse checks. Zero retention needs OpenAI's approval | Live: WebSocket JSON events. Batch: multipart POST | Broad (not checked) | Most developers already have a key (inference) |
| **Groq** Whisper large-v3-turbo | Batch only | 4.62% (about the same as local Parakeet) | 224-token prompt | $0.04 batch; 10 s minimum | Not checked | OpenAI-style multipart POST | ~99 (Whisper) | Fast and cheap. Adds little over local in English |
| **Mistral** Voxtral Mini Realtime 3 | WebSocket, delay set from 80 to 2,400 ms | Mini Transcribe 3 2.22% (batch model) | Context biasing; limit not listed | $0.48 streaming, $0.21 batch | Not checked | WebSocket; batch shape not confirmed | 35+ | Public preview since 2026-10-20 |
| **Microsoft** MAI-Transcribe-2-Streaming | ~0.13 s to final, vendor figure via secondary sources (unverified) | MAI-Transcribe-2 2.04% | Not checked | $0.54 streaming intro price to 2026-12-31 (unverified) | Not checked | Azure / Foundry auth | 60 | Preview since 2026-10-01 |
| **Soniox** v6 | Real-time and async | v5 async 3.81% | "Custom context" | $0.12 streaming (lowest), $0.10 batch | Not checked | WebSocket (not checked) | 60+ | Cheapest streaming |
| Google Chirp 3, AWS Transcribe, Azure Speech | Streaming via gRPC / signed requests / SDK (unverified) | 4.32% / 4.12% / 2.83% | Phrase sets / vocabularies (unverified limits) | ~$0.96 / $0.36 / $0.36 batch | Not checked | Heavy: gRPC or AWS signing or SDK | Broad | Poor fit for a key-paste desktop app |

Sources: [AA STT](https://artificialanalysis.ai/speech-to-text), [Deepgram pricing](https://deepgram.com/pricing), [Deepgram MIP](https://developers.deepgram.com/docs/the-deepgram-model-improvement-partnership-program), [AssemblyAI pricing](https://www.assemblyai.com/pricing), [AssemblyAI retention](https://www.assemblyai.com/docs/faq/what-is-your-data-retention-policy), [ElevenLabs API pricing](https://elevenlabs.io/pricing/api), [OpenAI gpt-live-transcribe](https://developers.openai.com/api/docs/models/gpt-live-transcribe.md), [OpenAI your data](https://developers.openai.com/api/docs/guides/your-data), [Groq STT](https://console.groq.com/docs/speech-to-text), [Mistral Voxtral 3](https://mistral.ai/news/voxtral-3/), [Soniox pricing](https://soniox.com/pricing).

**What the trade-offs mean.**
- Price doesn't matter. An hour of dictation a month costs cents to about a dollar anywhere.
- Speed claims are all vendor numbers. Artificial Analysis measures "time to final transcript after speech ends", which matches Morse's key release. But the per-model numbers sit in charts I couldn't extract ([AA streaming](https://artificialanalysis.ai/speech-to-text/streaming)).
- Morse knows exactly when speech ends: the key release. So it should tell the provider "finish now" rather than wait for the provider to detect silence. Deepgram, AssemblyAI and OpenAI each have a message for this.
- AssemblyAI bills for the time the connection is open. Open it at key-down, close it at release.
- For code words, the useful feature is a keyterm list Morse can fill from its word lists and project names. AssemblyAI lets Morse change the list mid-stream, which fits project names arriving while you talk.

**Launch candidates** (the research shortlist; what we decided is in the summary)
- Deepgram streaming: cheapest of the fast ones, has a privacy switch Morse can set in code, keyterms.
- AssemblyAI streaming: 100 keyterms changeable mid-stream; keeps nothing if training is opted out.
- ElevenLabs Scribe v3 Live: most accurate on the public benchmark; same key as its TTS.
- OpenAI (`gpt-live-transcribe` streaming, `gpt-transcribe` batch): the key most developers already hold; costs the most to stream.
- One batch adapter for OpenAI-style `/audio/transcriptions`, with Groq as a second preset: cheap, simple, and the same adapter later serves local servers.

**Later**
- Mistral Voxtral Realtime 3: accurate, but in preview since October.
- Microsoft MAI-Transcribe-2-Streaming: accurate, in preview, needs Azure-style setup.
- Soniox: cheapest streaming, 60+ languages; accuracy middling.
- Gemini 3.5 Transcribe, xAI (SpaceXAI) Grok STT, Speechmatics, Gladia, Cartesia Ink: watch, not researched in depth.

**Skip**
- Google Cloud Speech (Chirp 3): gRPC streaming, most expensive, mid accuracy.
- AWS Transcribe: request signing is awkward without the AWS SDK.
- Azure Speech classic: expects its SDK.
- Rev AI: least accurate on the benchmark (5.92%).
- Smallest.ai, Inworld STT: only vendor latency claims so far.
- AssemblyAI Universal-Streaming and Speechmatics Enhanced/Standard: being replaced or retired.

### Local speech to text

| Engine | Streaming | Accuracy | Custom vocabulary | Price | Data | Swift shape | Languages | Notes |
|---|---|---|---|---|---|---|---|---|
| **Parakeet TDT v2/v3** (FluidAudio, in use) | Batch; ~145–155× real time on M4 Pro | v2 2.1%, v3 2.5% on a clean read-speech test | CTC keyword boost (already used) | Free | Nothing leaves the Mac | Swift package, Neural Engine | v2 English; v3 25 European | License sources conflict: CC-BY-4.0 vs NVIDIA license |
| **Parakeet Ultra** (FluidAudio) | Batch, same speed as v3 | 2.13% on the same test (M5 Pro) | Unknown whether the boost works with it | Free | Local | Same package | 25 European | 632 MB. Candidate drop-in upgrade |
| **Nemotron streaming 0.6B, Parakeet Unified** (FluidAudio) | Yes, partial text while you talk; slower (Unified 29× streaming vs 123× batch) | 2.2–2.7% | Unknown | Free | Local | Same package | Nemotron Multilingual 100+ | Option if Morse wants live partial text |
| **Apple SpeechAnalyzer** (macOS 26) | Yes | No solid public numbers; one informal test was mid-pack | Only via `DictationTranscriber`, not `SpeechTranscriber` | Free | On the Mac. The older `SFSpeechRecognizer` is not fully on-device | System framework, no download | Per OS language pack | Speed ~70× (Argmax, June 2025) |
| **WhisperKit** (Argmax, MIT) | Yes | Slower than Parakeet at equal size | Prompt only; custom vocabulary is a paid feature | Free | Local | Swift package | ~99 | For languages Parakeet lacks |
| Cohere Transcribe, Qwen3-ASR, Voxtral 4B, Kyutai | Some | Better leaderboard averages (5.4–5.8% on a harder mixed test) | Some via prompt | Free | Local | Python, C or experimental CoreML ports | Varies | Too big or no Swift path |

Sources: [FluidAudio](https://github.com/FluidInference/FluidAudio), [FluidAudio benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md) (rows undated), [argmax-oss-swift](https://github.com/argmaxinc/WhisperKit), [Argmax blog, June 2025](https://www.argmaxinc.com/blog/apple-and-argmax), [Apple AnalysisContext](https://developer.apple.com/tutorials/data/documentation/speech/analysiscontext.md), [Apple forums 811083](https://developer.apple.com/forums/thread/811083), [Spokenly model comparison](https://spokenly.app/docs/model-comparison), [Apidog Open ASR summary, 2026-11-17](https://apidog.com/blog/best-open-source-speech-to-text-models/).

**Launch candidates** (the research shortlist; what we decided is in the summary)
- Parakeet family via FluidAudio: already shipped, fastest, has the vocabulary boost. Adding Ultra is a new data entry, after `just eval`.
- Apple SpeechAnalyzer (`DictationTranscriber`): nothing to download, works in more languages; accuracy on code words unknown.

**Later**
- Nemotron streaming / Parakeet Unified: only if Morse wants live partial text on screen.
- WhisperKit: for languages Parakeet and Apple don't cover.
- Local OpenAI-style servers (mlx-audio, LocalAI, Speaches): free via the batch adapter, for tinkerers.

**Skip**
- Cohere Transcribe on the Mac: experimental port, ~10 GB of memory.
- Qwen3-ASR, Voxtral 4B, Kyutai STT: Python or C only.
- Nemotron 3.5 Transcribe (34B): needs a data-center GPU.
- Moonshine v2: Swift package exists, but less accurate (6.65%) than Parakeet.
- whisper.cpp: C bridge and slower than Parakeet (unverified for 2026).

---

## Text to speech: three vendors died, so keep voices swappable

Morse doesn't speak yet. TTS arrives with the assistant stage (`MorseVoice` in PLAN.md). Three providers on the original list are gone: PlayHT shut down after Meta bought it, LMNT shut down, and Hume ended Octave on 2026-11-13 ([Stork.ai roundup citing archives](https://www.stork.ai/blog/playht-alternatives-2026); unverified against the vendors). Cloned voices did not move with users. That argues for keeping TTS behind a protocol and not building features on any one vendor's voices.

The 300 ms target is tight for cloud TTS. Independent tests that include the network put the fast providers at 80–340 ms to first sound ([Coval via Stork.ai, 30 days to 2026-10-28](https://www.stork.ai/blog/playht-alternatives-2026); [Vapi Humanness Index](https://humannessindex.vapi.ai/)). The whole loop (finish transcript, model's first sentence, first sound) will more likely feel like 0.5–0.9 s (inference). Local TTS removes the network leg.

### Cloud text to speech

| Provider / model | Time to first audio | Quality (AA arena Elo, Nov 2026) | Price per 1M characters | Data handling | Swift shape | Languages | Notes |
|---|---|---|---|---|---|---|---|
| **ElevenLabs** v4 Turbo | 194 ms measured (Coval) | 1342 (1st) | $40 | Zero retention: enterprise only | WebSocket: text in as it arrives, audio out; `xi-api-key` (unverified) | 90+ | Released 2026-09-28. Same key as Scribe STT |
| **Cartesia** Sonic 3.6 | 292 ms (Coval); Sonic 3.5 128 ms (Vapi) | 1296 | $49 (credit units conflict) | Zero retention: enterprise only | WebSocket with cancel and word timings | 44 | Cancel helps when the user talks over it |
| **OpenAI** `gpt-4o-mini-tts`, `tts-1` | Not published | Not in top 20 | tts-1 $15; mini-tts billed in tokens | No training by default; kept 30 days unless approved for zero retention | Plain HTTP, streams raw PCM; no text streaming in | Broad (not checked) | Simplest to build. Same shape as Groq, OpenRouter, local servers |
| **Inworld** TTS-2 Flash | 81 ms (Coval, fastest) | 1214 (TTS-2: 1269) | ~$10–15 | Not checked | WebSocket | 200+ (per a roundup) | Fast and cheap; smaller vendor |
| **Deepgram** Aura-2 | 300 ms (Coval) | Not in top 20 | $30 | Not checked for TTS | WebSocket, raw PCM | 7 | Same key as Deepgram STT |
| **Google** Gemini 3.x Flash TTS | Not measured | 3.8 Flash 1284 | ~$11–16 (token-billed) | Free tier used for training | Gemini API | Not checked | One preview retired 2026-11-17: model churn |
| **Mistral** Voxtral TTS 3 | ~90 ms claimed | 1212 | $13 | Not checked | Server-sent audio; needs full text first | Not checked | |
| Speechify Simba, StepFun, MiniMax, Fish, Rime | 120–430 ms (mixed sources) | 1275–1310 for several | $6.58–60 | Not checked | Not checked | Varies | Not researched in depth |

Sources: [AA TTS leaderboard](https://artificialanalysis.ai/text-to-speech/leaderboard), [ElevenLabs v4](https://elevenlabs.io/blog/eleven-v4), [ElevenLabs zero retention](https://elevenlabs.io/docs/eleven-api/resources/zero-retention-mode), [Cartesia zero retention](https://docs.cartesia.ai/enterprise/zero-data-retention), [OpenAI TTS guide](https://developers.openai.com/api/docs/guides/text-to-speech), [OpenAI tts-1](https://developers.openai.com/api/docs/models/tts-1), [Deepgram pricing](https://www.deepgram.com/pricing), [omidsaffari latency roundup, 2026-10-21](https://omidsaffari.com/blog/best-low-latency-text-to-speech-apis-for-voice-agents-2026).

**What the trade-offs mean.**
- Cost is small. A heavy user hearing 30 minutes of answers a day spends about $7–35 a month.
- The bigger choice is whether the provider can take text while the language model is still writing. ElevenLabs, Cartesia, Inworld and Deepgram can. OpenAI and Mistral need each sentence complete, so Morse would split answers by sentence.

**Launch candidates** (the research shortlist; what we decided is in the summary)
- OpenAI-style `/audio/speech`: simplest; one adapter also covers Groq (Orpheus), OpenRouter and local speech servers.
- ElevenLabs v4 Turbo: best-rated voice, fast, takes text as it streams.
- Cartesia Sonic 3.6: near the top, fast, can be cut off cleanly.

**Later**
- Inworld TTS-2 Flash: fastest measured and cheap. A strong option if you're comfortable with a smaller vendor.
- Deepgram Aura-2: only if Deepgram is already the user's STT; same key.
- Gemini TTS: wait until the model names settle.
- Mistral Voxtral TTS, Speechify, Fish, StepFun: check API shape first.

**Skip**
- PlayHT, LMNT, Hume Octave: shut down.
- Amazon Polly, Azure TTS: signed requests or SDK (unverified), and below the top 20.
- MiniMax, Rime: nothing they do that the launch set doesn't, and pricier.

### Local text to speech

| Engine | Time to first audio | Quality | Price | Data | Swift shape | Languages | Notes |
|---|---|---|---|---|---|---|---|
| **Kokoro 82M** (FluidAudio) | ~36–54 ms for ~3 s of audio on M5 Pro | Elo rank 68 of 106 | Free | Local | Same Swift package Morse uses | Up to 9 (README conflicts: "American English only") | Not streaming; speak sentence by sentence |
| **PocketTTS** (FluidAudio, from Kyutai) | Streams in 80 ms frames | Not ranked | Free | Local | Same package | 6 European | Can clone voices; terms ban impersonation |
| **Phonon 31m** (FluidAudio) | ~20× real time | Not ranked | Free | Local | Same package, macOS 15 | English | Apache 2.0 |
| **Apple system voices** (`AVSpeechSynthesizer`) | Near instant (unverified) | Below neural voices (unverified) | Free | Local | System framework | Many | Not researched this round |

Sources: [FluidAudio](https://github.com/FluidInference/FluidAudio), [FluidAudio Kokoro CoreML card](https://huggingface.co/FluidInference/kokoro-82m-coreml), [Kyutai Pocket TTS](https://huggingface.co/kyutai/pocket-tts), [AA TTS leaderboard](https://artificialanalysis.ai/text-to-speech/leaderboard).

**Launch candidates** (the research shortlist; what we decided is in the summary)
- Kokoro and PocketTTS via FluidAudio: no network, no key, already a dependency.
- Apple system voices: zero download; check quality first (unverified).

**Later**
- Phonon, Chatterbox (beta in FluidAudio): once out of beta and listened to.
- Local OpenAI-style speech servers (mlx-audio, Kokoro-FastAPI): free via the same adapter.

**Skip**
- Orpheus 3B, Sesame CSM, Dia, Higgs: likely too slow on base Macs, no Swift path (unbenchmarked).
- F5-TTS: weights not licensed for commercial use.
- VibeVoice: repo pulled in 2025.
- Piper: its phonemizer is GPL.

---

## Language models: two adapters already reach almost everyone

Cleanup is short text in, short text out. For that, every cloud model costs well under a tenth of a cent per dictation ([Anthropic models](https://platform.claude.com/docs/en/about-claude/models/overview), [OpenAI models](https://developers.openai.com/api/docs/models)). Speed decides. The models' own defaults are too slow: Claude Haiku 5.5 thinks by default at medium effort, and one gateway measured its median time to first token at 1.76 s in mid-November ([Haiku 5.5](https://platform.claude.com/docs/en/models/haiku-5-5/overview), [Requesty weekly](https://www.requesty.ai/data/weekly/2026-w46/speed-up)). Morse already sends low effort and "thinking off". Speed-focused hosts (Groq, Cerebras) produce 100 words in 30–200 ms, so the network round trip dominates there.

For the assistant stage the needs grow: tools, images, computer use, longer answers. There OpenAI is moving everything to its newer Responses API, and xAI already keeps some features only there.

### Cloud language models

| Provider | Speed (cleanup) | Quality / fit | Price per 1M tokens (in/out) | Data handling | Swift shape | Notes |
|---|---|---|---|---|---|---|
| **Anthropic** (Haiku, Sonnet, Opus 5.5) | Haiku: ~1.8 s median first token in mixed traffic; needs low effort | Full assistant set: tools, vision, computer use | Haiku $0.10/$0.50 | No training. Kept 30 days. Zero retention via sales only; some top "covered" models always keep 30 days | Anthropic Messages (exists) | Unconfirmed whether Haiku 5.5 accepts thinking off |
| **OpenAI** (GPT-6 Luna, Terra) | Luna supports effort `none`; no 2026 timing found | Full assistant set | Luna $0.10/$0.50 | No training. Kept 30 days. Zero retention needs approval | Chat Completions (exists); Responses later | Assistant features land in Responses first |
| **Google Gemini** | Thinking can't be turned off on Gemini 3; Flash-Lite 4.72 s on AA (setting unknown) | Good; free tier | 3.5 Flash-Lite $0.30/$2.50; prices rise 2026-12-01 and 2027-01-01 | **Free-tier keys: used to improve Google's products.** Paid: not | OpenAI-compatible endpoint; users report tool bugs | `gemini-2.5-*` names silently reroute from 2026-12-01 |
| **OpenRouter** | Adds one hop | Hundreds of models, one key | Pass-through | **Zero retention per request** with `provider.zdr: true`, self-serve | OpenAI-compatible (exists); also Anthropic-style | The only self-serve zero retention found |
| **Groq** | gpt-oss-20b ~1,000 tok/s | Open models only; cleanup-grade | $0.075/$0.30 | Not checked | OpenAI-compatible | Same key does Whisper STT and Orpheus TTS |
| **Cerebras** | gpt-oss-120b ~3,000 tok/s | Open models only | Not retrieved | Not checked | OpenAI-compatible (unverified URL) | $5 trial credit |
| xAI (Grok 4.x) | Grok 4.7 (low) 10 s to first answer token on AA | Vision, search | $1.25–2/$2.50–6 | Not checked | OpenAI-style (unverified); some features Responses-only | Listed as "SpaceXAI" in 2026 |
| Mistral, DeepSeek, Together, Fireworks, Kimi, GLM | Not measured | Varies | DeepSeek prices changed several times in 2026 | Not checked; DeepSeek processes in China (unverified) | OpenAI-compatible; DeepSeek, Kimi, GLM also Anthropic-style | Presets, not adapters |
| Amazon Bedrock, Azure OpenAI | Same models | Same models | Same-ish | Regional options | Signed requests / per-deployment URLs | Enterprise paths |

Sources: [Anthropic models](https://platform.claude.com/docs/en/about-claude/models/overview), [Anthropic data retention](https://platform.claude.com/docs/en/build-with-claude/api-and-data-retention), [Claude support on covered models](https://support.claude.com/articles/15425996-data-retention-practices-for-mythos-class-models), [OpenAI models](https://developers.openai.com/api/docs/models), [OpenAI your data](https://developers.openai.com/api/docs/guides/your-data), [Gemini pricing](https://aistudio.google.com/docs/pricing), [Gemini OpenAI compatibility](https://ai.google.dev/gemini-api/docs/openai), [OpenRouter ZDR](https://openrouter.ai/docs/features/zdr), [Groq models](https://console.groq.com/docs/models), [Cerebras models](https://inference-docs.cerebras.ai/models/overview), [xAI models](https://docs.x.ai/docs/models), [DeepSeek Anthropic API](https://api-docs.deepseek.com/guides/anthropic_api), [AA leaderboards](https://artificialanalysis.ai/leaderboards/models).

**Launch candidates** (the research shortlist; what we decided is in the summary)
- Anthropic: already built; native adapter; full assistant features.
- OpenAI: already built; most common key.
- Google Gemini: the biggest group of key-holders not yet served, as a preset on the OpenAI-style adapter. Needs the free-tier warning, and has a latency risk because thinking stays on.
- OpenRouter: already reachable; one key for many models; self-serve zero retention.
- Groq and Cerebras: presets for the fastest cleanup, on the OpenAI-style adapter.

**Later**
- xAI, Mistral, DeepSeek, Together, Fireworks, Kimi, GLM: one preset each when someone asks.
- An OpenAI Responses adapter: when the assistant needs tools and computer use.
- Gemini native API: if Gemini tools or vision matter, given the reported bugs on its compatible endpoint.

**Skip**
- Amazon Bedrock, Azure OpenAI: request signing or per-deployment setup; enterprise users.
- Perplexity: search answers, not text cleanup.
- Cohere: no OpenAI-style chat confirmed.

### Local language models

| Runner / model | Speed | Fit | Price | Data | Swift shape | Notes |
|---|---|---|---|---|---|---|
| **Ollama** (`localhost:11434`) | Depends on model; MLX backend preview (Mar 2026) roughly doubled speed on M5 | Cleanup and assistant | Free | Local | OpenAI-style (exists) and Anthropic-style `/v1/messages` | Anthropic side lacks `tool_choice` and token counting |
| **LM Studio** (`localhost:1234`) | Same | Same | Free; app is closed source (unverified) | Local | OpenAI-style and Anthropic-style | No audio endpoints |
| **llama.cpp server** (`localhost:8080`) | Same | Same | Free, MIT (unverified) | Local | OpenAI-style and Anthropic-style (since 2026-01-19) | |
| **Apple Foundation Models** (macOS 26+) | ~1 s for simple jobs in developer reports; no Mac timing | Cleanup yes; 4K context is tight for an assistant | Free | Local, in-process. Apple's larger Private Cloud Compute model would be a network call | Swift framework; needs its own `Cleanup` | No way to pin a model version; re-run `just eval` each macOS release |
| **mlx-swift-lm** (in-process) | Not measured | Avoids a separate install | Free | Local | Large Swift dependency plus model downloads | Bigger product decision |
| Suggested small models (data entries, not defaults): Qwen3.5 0.8B/2B/4B, Gemma 4 E2B/E4B, LFM2.5 1.2B | ≤2B for M1/M2, ≤4B for M3+ to stay near 1 s (inference) | Apache 2.0 (LFM: check each model) | Free | Local | Through any runner above | No cleanup-quality comparison exists |

Sources: [Ollama Anthropic compatibility](https://docs.ollama.com/api/anthropic-compatibility), [Ollama MLX news, Mar 2026](https://ai-beat.github.io/news/2026/03/ollama-mlx-apple-silicon/), [LM Studio Anthropic compat](https://lmstudio.ai/docs/developer/anthropic-compat), [llama.cpp Messages API, 2026-01-19](https://huggingface.co/blog/ggml-org/anthropic-messages-api-in-llamacpp), [Apple Foundation Models 2025](https://machinelearning.apple.com/research/apple-foundation-models-2025-updates), [Apple forums 833642](https://developer.apple.com/forums/thread/833642), [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/), [Qwen3.5 small](https://huggingface.co/Qwen/Qwen3.5-2B), [Gemma 4](https://blog.google/innovation-and-ai/technology/developers-tools/gemma-4/).

**Launch candidates** (the research shortlist; what we decided is in the summary)
- Ollama, LM Studio, llama.cpp server: three base-URL presets on the adapter Morse already has.
- Apple Foundation Models: nothing to install, no key; needs its own small adapter and an eval run.

**Later**
- mlx-swift-lm in-process: only if "install Ollama first" turns out to be too much to ask.
- vllm-mlx, Jan, LocalAI: same adapter, for tinkerers.

**Skip**
- Bundling a model inside Morse: hundreds of MB to GB, and ADR 0003 already calls it a separate decision.

---

## Integration shape: eight adapters cover the launch list

### Which adapters, and what each covers

| Adapter | Covers at launch | Covers later, as data only | Exists today |
|---|---|---|---|
| OpenAI-style chat (`/chat/completions`) | OpenAI, OpenRouter, Gemini, Groq, Cerebras, Ollama, LM Studio, llama.cpp | xAI, Mistral, DeepSeek, Together, Fireworks, vllm-mlx | Yes |
| Anthropic Messages (`/v1/messages`) | Anthropic | DeepSeek, Kimi, GLM, OpenRouter, local runners | Yes |
| Apple Foundation Models (in-process) | Apple on-device model | — | No |
| OpenAI Responses | — | OpenAI and xAI assistant features | No (assistant stage) |
| OpenAI-style batch transcription (`/audio/transcriptions`, multipart) | OpenAI `gpt-transcribe`, Groq | Together, OpenRouter, mlx-audio, LocalAI, Speaches; maybe Mistral, Fireworks (unconfirmed) | No |
| Streaming STT over WebSocket | One codec each: Deepgram, AssemblyAI, ElevenLabs, OpenAI realtime | Mistral, Soniox, others: a new codec each | No |
| OpenAI-style speech (`/audio/speech`) | OpenAI | Groq Orpheus, OpenRouter, mlx-audio, Kokoro-FastAPI | No |
| Streaming TTS over WebSocket | One codec each: ElevenLabs, Cartesia | Inworld, Deepgram | No |

Plus the in-process engines: FluidAudio (Parakeet today, Kokoro/PocketTTS later) and Apple's Speech and voice frameworks.

**Why streaming needs one codec per vendor.** The transport is the same: a `URLSessionWebSocketTask` with an auth header. What differs is small but real (unverified detail per vendor):
- how audio goes in (raw binary frames for Deepgram; base64 inside JSON for OpenAI realtime);
- the "finish now" message (Deepgram `Finalize`, AssemblyAI `ForceEndpoint`, OpenAI `input_audio_buffer.commit`);
- the event JSON for partial and final text;
- how keyterms are passed (query string, a setup message, or mid-stream updates).

So: one shared WebSocket transport, plus a codec of roughly a page of code per vendor. A config-only "generic WebSocket" format would be fragile, because each vendor's events change on their own schedule.

### Sketch: streaming STT next to the batch protocol

The existing `SpeechToText` stays as it is for Parakeet and batch cloud. Streaming engines get a second protocol. Audio goes out while the key is held, so on release only "finish" and the final text cross the network.

```swift
/// A speech engine that listens while the key is held.
public protocol StreamingSpeechToText: Sendable {
    var name: String { get }
    /// Called on key-down. Opens the connection and sends `words` as keyterms.
    func start(words: WordList) async throws -> any SpeechSession
}

public protocol SpeechSession: Sendable {
    /// 16 kHz mono chunks, as MorseAudio delivers them.
    func send(_ samples: [Float]) async throws
    /// Key released: ask the provider to finalize now, wait for the final text.
    func finish() async throws -> String
    /// Recording discarded: close without waiting. Audio already sent stays sent.
    func cancel() async
    /// Optional live text for the pill. Engines without partials never yield.
    var partials: AsyncStream<String> { get }
}
```

Two rules carry over. **Silence never reaches a model**: Morse can't check `Audio.loudness` for the whole clip before sending, so it should not open the socket until the first loud chunk arrives (a decision on how strict to be). And the latency trace gets a `finalize` span (release → final text) in place of `transcribe`.

### Sketch: text to speech

```swift
public protocol TextToSpeech: Sendable {
    var name: String { get }
    var sampleRate: Double { get }
    /// Text arrives as the language model writes it; PCM comes back as it's made.
    /// Cancelling the consuming task stops synthesis (the user started talking).
    func speak(_ text: AsyncStream<String>) -> AsyncThrowingStream<[Float], any Error>
}
```

Adapters that need complete sentences (OpenAI `/audio/speech`, Kokoro) split the incoming text at sentence ends. WebSocket adapters forward it as it comes.

### Sketch: from `Cleanup` to a general language model client

```swift
public struct ChatRequest: Sendable {
    public var system: String
    public var messages: [ChatMessage]
    public var tools: [ToolSpec] = []      // empty for cleanup
    public var effort: Effort = .lowest    // mapped per model entry
    public var maxTokens: Int
}

public enum ChatEvent: Sendable {
    case text(String)
    case toolCall(id: String, name: String, arguments: Data)
    case done
}

public protocol LanguageModel: Sendable {
    var name: String { get }
    func respond(_ request: ChatRequest) -> AsyncThrowingStream<ChatEvent, any Error>
}

/// Cleanup keeps its protocol; it becomes a thin user of LanguageModel.
struct ModelCleanup: Cleanup {
    let model: any LanguageModel
    var name: String { model.name }
    func clean(_ text: String) async throws -> String {
        var out = ""
        for try await case .text(let t) in model.respond(.cleanup(text)) { out += t }
        return out
    }
}
```

Streaming answers need an `HTTP` method that returns bytes as they arrive (server-sent events) next to today's `send`. Tests keep using a stand-in. A `WebSocket` protocol with the same role lets streaming STT and TTS be tested without a network. `CleanupError` already has the right cases. Renaming it to something like `ProviderError` and adding `audioRejected` would let all three capabilities share it. `postJSON`'s 5-second timeout fits cleanup only, so the assistant needs its own limit.

### Adding a provider later: one data entry

When a provider fits an existing adapter, adding it is a new entry, like `CleanupModel` today and the `registry/models.json` idea in PLAN.md:

```swift
public struct ProviderEntry: Sendable, Codable {
    public let id: String              // "groq"
    public let name: String            // "Groq"
    public let capability: Capability  // .speechToText, .textToSpeech, .language
    public let adapter: AdapterKind    // .openAIChat, .anthropicMessages,
                                       // .openAITranscription, .openAISpeech,
                                       // .deepgramStream, .elevenLabsStream, ...
    public let baseURL: URL            // https://api.groq.com/openai/v1
    public let auth: AuthStyle         // .bearer, .header("x-api-key"), .token, .none
    public let models: [ModelEntry]    // id, name, purpose, knobs (effort, voice, ...)
    public let privacy: String         // one line shown under the picker
    public let adr: String             // the ADR that allows this kind of call
}
```

```json
{ "id": "groq", "name": "Groq", "capability": "speechToText",
  "adapter": "openAITranscription", "baseURL": "https://api.groq.com/openai/v1",
  "auth": "bearer", "adr": "0008",
  "models": [{ "id": "whisper-large-v3-turbo", "name": "Whisper Turbo",
               "purpose": "Fast and cheap. English about as good as on-Mac." }] }
```

- Keys stay as today: one Keychain item per provider, and one per server address for OpenAI-style servers, so a key never goes to another server.
- A user-typed base URL keeps ADR 0003's rule: https, or plain http only to this Mac.
- `models` lists suggestions, none pre-selected, same as `CleanupModel.suggested(for:)` today.
- A provider that doesn't fit an adapter (a new streaming vendor) needs code: one codec plus an entry.

---

## Privacy and ADRs: audio leaving the Mac is the big change

Today the only thing Morse sends is the transcript text, and only with cleanup switched on (ADR 0003). Each new group changes that promise differently.

| Provider group | What leaves the Mac | Who keeps it (default, individual key) | Zero retention for an individual? |
|---|---|---|---|
| Local STT, TTS, LLM (FluidAudio, Apple, Ollama etc.) | Nothing | Nobody | Not needed |
| Local servers over `http://localhost` | Audio or text, to a process on the same Mac | That process | Not needed, but Morse can't see what it does next |
| Apple Foundation Models on-device | Nothing | — | — |
| Apple Private Cloud Compute model | Text, to Apple | Apple (policy not checked) | Not checked |
| Cloud LLM (Anthropic, OpenAI) | Transcript text; later context for the assistant | Up to 30 days for abuse checks; no training | No; sales only |
| Gemini | Text | Free tier: used to improve Google products. Paid: not | No |
| OpenRouter | Text (and audio if its audio APIs are used), relayed to a vendor | Depends on the endpoint | **Yes**, per request with `provider.zdr: true` |
| Cloud STT | **Your voice** | OpenAI realtime 30 days, batch none; Deepgram nothing with `mip_opt_out=true`; AssemblyAI streaming nothing if opted out of training | Deepgram: yes, by flag. Others: mostly enterprise |
| Cloud TTS | Assistant answer text | OpenAI 30 days; ElevenLabs and Cartesia not stated for individuals | No; enterprise only |

Sources: [OpenAI your data](https://developers.openai.com/api/docs/guides/your-data), [Anthropic data retention](https://platform.claude.com/docs/en/build-with-claude/api-and-data-retention), [Gemini pricing](https://aistudio.google.com/docs/pricing), [OpenRouter ZDR](https://openrouter.ai/docs/features/zdr), [Deepgram MIP](https://developers.deepgram.com/docs/the-deepgram-model-improvement-partnership-program), [AssemblyAI retention](https://www.assemblyai.com/docs/faq/what-is-your-data-retention-policy), [ElevenLabs ZRM](https://elevenlabs.io/docs/eleven-api/resources/zero-retention-mode), [Cartesia ZDR](https://docs.cartesia.ai/enterprise/zero-data-retention).

**The honest line for Settings:** "What you say goes to the provider you picked. Most keep it up to 30 days to check for abuse and don't train on it." Morse can't promise more than the provider's own policy. It can choose request flags that make things better where they exist.

### Calls that need a new ADR (per ADR 0003's own rule)

1. **Audio to a cloud STT, after release.** New: today no audio leaves the Mac. The ADR should say what is sent (one recording, nothing else), when (after release), to whom (the provider picked), and which privacy flags Morse sets.
2. **Audio streamed while the key is held.** A further step: audio leaves before you've decided to keep it. If you then discard the recording, the provider already has what was sent. Silence gating (don't open the socket until speech starts) belongs here too.
3. **Assistant answers to a cloud TTS.** The text is Morse's answer, not your words, but it often repeats them or what's on your screen.
4. **Local speech servers over `http://localhost`.** ADR 0003 allows localhost for Ollama text. Extending that to audio is small, but it is a new kind of call. An amendment to 0003 might do.
5. **Anything sent besides the transcript.** Front app, selection, project names, screenshots and chat history for the assistant. ADR 0003 names this case directly.
6. **OpenRouter as a relay for audio.** OpenRouter is already allowed for text in ADR 0003. Sending audio through it falls under (1) and adds a third party.
7. **Apple's Private Cloud Compute model,** if Morse ever uses it instead of the on-device one.

On-device Apple Foundation Models, Apple SpeechAnalyzer and FluidAudio models need no ADR: they make no network call beyond the model downloads already allowed.

---

## Gaps and things to measure

### Unverified or missing

- **All cloud streaming STT latencies** are vendor claims. Artificial Analysis has measured numbers, but I couldn't extract them from its charts.
- Keyterm limits for Deepgram, ElevenLabs, OpenAI and Soniox.
- How AssemblyAI's training opt-out works (account setting or request).
- Retention and training policies for Groq, Mistral, Soniox, Cerebras, xAI, Inworld and most TTS vendors.
- Auth header styles for Deepgram, AssemblyAI and ElevenLabs (from general knowledge only).
- Whether **Claude Haiku 5.5 accepts `thinking: disabled`**. `CleanupModel.claudeHaiku` already sends it. Anthropic's Models API reports this per model, so a quick check settles it.
- No 2026 timing for GPT-6 Luna at effort `none`, or for any small model on a Mac.
- Parakeet's license (CC-BY-4.0 or NVIDIA's own) needs settling from the model card before launch.
- Whether FluidAudio's vocabulary boost works with Parakeet Ultra, Nemotron streaming or Unified.
- Kokoro's license and whether its FluidAudio build is truly free of GPL code.
- Apple system voices, and Apple SpeechAnalyzer accuracy: no solid numbers.
- OpenRouter's Anthropic-style base URL (two sources disagree).
- Whether Morse can tell a Gemini free key from a paid one. Probably not.

### What Morse should measure itself

| Question | How |
|---|---|
| Do cloud STT models get code words right? | `just eval` on the 30-word set and `evals/holdout.json`, against Parakeet + boost, with keyterms on and off |
| Do they mangle everyday sentences? | `just eval --set evals/prose.json` |
| How fast is streaming STT, really? | Latency trace: a new `finalize` span (release → final text), median and worst, from Savi's network |
| Is batch cloud STT acceptable? | Same trace, `transcribe` span for 5 s and 10 s clips via Groq and OpenAI |
| Cleanup first token with thinking off | `just test-cleanup` per model: Haiku 5.5 low effort, GPT-6 Luna `none`, Gemini Flash-Lite lowest, Groq gpt-oss-20b, Cerebras gpt-oss-120b |
| Do small local models clean up well enough? | `just eval --set evals/prose.json` with Qwen3.5 2B/4B, Gemma 4 E2B via Ollama, and Apple Foundation Models; repeat each macOS release |
| Local vs cloud TTS feel | Time to first audio in the trace, plus a listening check |
| Does streaming waste money? | AssemblyAI bills open-socket time: log session length vs speech length |

---

## Sources

All read 2026-11-25 unless noted.

**Speech to text**
- [Artificial Analysis STT leaderboard](https://artificialanalysis.ai/speech-to-text) and [streaming](https://artificialanalysis.ai/speech-to-text/streaming)
- [LiveKit STT models](https://docs.livekit.io/agents/models/stt/)
- [Deepgram pricing](https://deepgram.com/pricing) (promo prices, no end date) · [Deepgram Model Improvement Program](https://developers.deepgram.com/docs/the-deepgram-model-improvement-partnership-program)
- [AssemblyAI pricing](https://www.assemblyai.com/pricing) (dated 2026-11-10) · [AssemblyAI retention FAQ](https://www.assemblyai.com/docs/faq/what-is-your-data-retention-policy)
- [ElevenLabs API pricing](https://elevenlabs.io/pricing/api) (undated)
- [OpenAI gpt-live-transcribe](https://developers.openai.com/api/docs/models/gpt-live-transcribe.md) · [OpenAI your data](https://developers.openai.com/api/docs/guides/your-data)
- [Groq speech to text](https://console.groq.com/docs/speech-to-text)
- [Mistral Voxtral 3](https://mistral.ai/news/voxtral-3/) (preview 2026-10-20) · [Voxtral realtime doc](https://docs.mistral.ai/models/voxtral-mini-transcribe-realtime-3-0.md)
- [Soniox pricing](https://soniox.com/pricing)
- MAI-Transcribe-2 via secondary sources: [windowsreport](https://windowsreport.com/?p=1511080), [eweek](https://www.eweek.com/news/microsoft-10-cent-ai-transcription-mai-transcribe-2/)
- [FluidAudio](https://github.com/FluidInference/FluidAudio) · [FluidAudio benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md) (rows undated)
- [argmax-oss-swift / WhisperKit](https://github.com/argmaxinc/WhisperKit) · [Argmax and Apple](https://www.argmaxinc.com/blog/apple-and-argmax) (June 2025)
- [Apple AnalysisContext](https://developer.apple.com/tutorials/data/documentation/speech/analysiscontext.md) · [Apple forums 811083](https://developer.apple.com/forums/thread/811083) · [9to5Mac test](https://9to5mac.com/2025/07/03/how-accurate-is-apples-new-transcription-ai-we-tested-it-against-whisper-and-parakeet/) (July 2025)
- [Spokenly model comparison](https://spokenly.app/docs/model-comparison) (undated, references Nov 2026)
- [Apidog Open ASR summary](https://apidog.com/blog/best-open-source-speech-to-text-models/) (2026-11-17, leaderboard data 2026-10-29)

**Text to speech**
- [Artificial Analysis TTS leaderboard](https://artificialanalysis.ai/text-to-speech/leaderboard)
- [Vapi Humanness Index](https://humannessindex.vapi.ai/)
- [Stork.ai PlayHT alternatives](https://www.stork.ai/blog/playht-alternatives-2026) (affiliate site, read 2026-11-11; cites Coval data to 2026-10-28)
- [omidsaffari low-latency TTS roundup](https://omidsaffari.com/blog/best-low-latency-text-to-speech-apis-for-voice-agents-2026) (checked 2026-10-21)
- [ElevenLabs v4](https://elevenlabs.io/blog/eleven-v4) (2026-09-28) · [ElevenLabs zero retention](https://elevenlabs.io/docs/eleven-api/resources/zero-retention-mode)
- [Cartesia zero data retention](https://docs.cartesia.ai/enterprise/zero-data-retention)
- [OpenAI TTS guide](https://developers.openai.com/api/docs/guides/text-to-speech) · [tts-1](https://developers.openai.com/api/docs/models/tts-1) · [gpt-4o-mini-tts](https://developers.openai.com/api/docs/models/gpt-4o-mini-tts)
- [Deepgram pricing](https://www.deepgram.com/pricing) · [Google Cloud TTS pricing](https://cloud.google.com/text-to-speech/pricing)
- [Groq PlayAI shutdown thread](https://community.groq.com/t/playai-service-ending-what-happens-to-the-dialog-tts-model-and-gorq/664)
- [Kyutai Pocket TTS](https://huggingface.co/kyutai/pocket-tts) · [FluidAudio Kokoro CoreML](https://huggingface.co/FluidInference/kokoro-82m-coreml)

**Language models**
- [Anthropic models overview](https://platform.claude.com/docs/en/about-claude/models/overview) · [Haiku 5.5](https://platform.claude.com/docs/en/models/haiku-5-5/overview) · [API data retention](https://platform.claude.com/docs/en/build-with-claude/api-and-data-retention) · [Covered-model retention](https://support.claude.com/articles/15425996-data-retention-practices-for-mythos-class-models)
- [OpenAI models](https://developers.openai.com/api/docs/models)
- [Gemini pricing](https://aistudio.google.com/docs/pricing) (undated; lists changes from 2026-12-01) · [Gemini OpenAI compatibility](https://ai.google.dev/gemini-api/docs/openai)
- [OpenRouter ZDR](https://openrouter.ai/docs/features/zdr)
- [Groq models](https://console.groq.com/docs/models) · [Cerebras models](https://inference-docs.cerebras.ai/models/overview) · [xAI models](https://docs.x.ai/docs/models)
- [DeepSeek pricing](https://api-docs.deepseek.com/quick_start/pricing) · [DeepSeek Anthropic API](https://api-docs.deepseek.com/guides/anthropic_api)
- [Requesty weekly speed data](https://www.requesty.ai/data/weekly/2026-w46/speed-up) (week of 2026-11-09)
- [Artificial Analysis leaderboards](https://artificialanalysis.ai/leaderboards/models)
- [LiveKit LLM integrations](https://docs.livekit.io/agents/integrations/llm/)
- [Ollama Anthropic compatibility](https://docs.ollama.com/api/anthropic-compatibility) · [Ollama MLX backend](https://ai-beat.github.io/news/2026/03/ollama-mlx-apple-silicon/) (Mar 2026)
- [LM Studio Anthropic compat](https://lmstudio.ai/docs/developer/anthropic-compat)
- [llama.cpp Messages API](https://huggingface.co/blog/ggml-org/anthropic-messages-api-in-llamacpp) (2026-01-19)
- [Apple Foundation Models 2025](https://machinelearning.apple.com/research/apple-foundation-models-2025-updates) · [Apple forums 833642](https://developer.apple.com/forums/thread/833642) (June 2026) · [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/)
- [Qwen3.5-2B](https://huggingface.co/Qwen/Qwen3.5-2B) (2026-03-02) · [Gemma 4](https://blog.google/innovation-and-ai/technology/developers-tools/gemma-4/) (2026-04-02)
- [mlx-audio](https://github.com/Blaizzy/mlx-audio) · [Together audio transcriptions](https://docs.together.ai/reference/audio-transcriptions) · [OpenRouter audio APIs](https://openrouter.ai/blog/announcements/announcing-audio-apis)
