# Speech providers and models for Morse, December 2026: who to add, and in what order

Researched 2026-12-08. Web pages were read that day; local numbers were measured that day on
Savi's Mac mini (Apple M4 Pro, 24 GB, macOS 26.6), with other sessions sharing it. Nothing was
signed up for, no paid API was called, no key was read, no microphone was opened. Anything not
confirmed on an official or primary page is marked **(unverified)**. Proposed decision:
[ADR 0034](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0034-users-pick-speech-providers-with-their-own-keys.md).

This updates the speech and voice parts of [`model-providers.md`](model-providers.md)
(2026-11-25) for the new direction: users pick providers in both directions with their own keys,
and Savi picks which providers Morse offers. It builds on what's already measured here:
[`speech-providers.md`](speech-providers.md) (Deepgram, Whisper, Qwen3-ASR, Moonshine, Voxtral
against Parakeet), [`cohere-transcribe.md`](cohere-transcribe.md) (Cohere 2B and Nano),
[`assistant.md`](assistant.md) §5 (voices) and [`../quality/scoreboard.md`](../quality/scoreboard.md).

Full notes with a source link on every line, one file per group:
[`research/speech-landscape/notes/`](../../research/speech-landscape/notes/) (`stt-cloud.md`,
`tts-cloud.md`, `open-models.md`, `livekit.md`). The tables below summarise them.

## Summary

- **Measured today: no open speech-to-text model beats what Morse ships on Morse's own clips.**
  Parakeet Clean with its word checker gets 9 of 30 / 11 of 20 prompts with a code word wrong
  (names around). Parakeet Ultra and TDT v3 (FluidAudio, Core ML) mishear about half as many code
  words at the same speed (38 ms, no word checker) but write numbers as digits and weren't tuned
  for: they tie overall. Qwen3-ASR and Granite are slower with no gain. Details in §3.
- **Measured today: Phonon 31m is the open voice worth adding.** First audio in 13 ms on the CPU,
  every word right in the intelligibility check, under 300 MB, ranked above Kokoro on Artificial
  Analysis, and already in FluidAudio and mlx-audio-swift. The 0.5B+ open voices took 0.6–5 s to
  start. Details in §4.
- **No cloud speech-to-text is faster than Parakeet on this Mac, and none is going to be.** A cloud
  engine needs at least one round trip after you let go of the key; Parakeet needs none (64 ms
  p50, measured). The clouds win on accuracy, languages and, for some, names and code words. The
  fastest accurate ones on Artificial Analysis' streaming benchmark finish 80–130 ms after speech
  ends from their datacenter, which is roughly 140–190 ms at Savi's desk (inference: Deepgram was
  66 ms there and 121 ms here).
- **Cloud voices are where the gap to local is biggest.** The best open voice that's licensed for
  an MIT app (Kokoro, which Morse uses) sits about 200 Elo below the top of both public arenas. The
  top cloud voices are ElevenLabs v4 Turbo, Fish Audio S3 Pro (launched 2026-12-02) and a group
  around 1,270–1,300 Elo (Speechify, Cartesia, Inworld, Gemini).
- **Four voice providers on the brief are dead or dying:** Hume (shut 2026-11-13), PlayHT (Meta,
  2025), LMNT (2026), and **OpenAI's `/v1/audio/speech` models, which shut down 2027-01-06**.
  OpenAI's own speech-to-text models other than `gpt-transcribe` go on 2027-02-26. Provider and
  voice IDs have to be data that can change, not code.
- **One OpenAI-shaped adapter per direction covers a lot, cheaply.** `/v1/audio/transcriptions`
  reaches OpenAI `gpt-transcribe` (the best self-serve score on code-like entities, 90.0 on
  VoiceCodeBench), Groq's Whisper and Together; `/v1/audio/speech` reaches Fish's compatible route,
  AssemblyAI's voice and any local server (mlx-audio, LM Studio-style). Both are batch: fine for
  the assistant's sentences, probably too slow after release for dictation (unmeasured).
- **Streaming has no common shape.** Each fast provider (ElevenLabs, AssemblyAI, Deepgram, Soniox,
  Cartesia, Inworld) needs its own small WebSocket adapter. ElevenLabs is the one key that works
  in both directions with a top model in each.
- **LiveKit's list agrees with the shortlist.** Its Inference service (one LiveKit key, zero
  retention) resells AssemblyAI, Deepgram, Cartesia, Gemini, Inworld, Meta, OpenAI, Speechmatics
  and xAI for speech-to-text, and AssemblyAI, Cartesia, Deepgram, Fish Audio, Gemini, Gradium,
  Inworld, Rime and xAI for voices. ElevenLabs is a plugin only, not on Inference.

### The shortlist

Ranked for Morse: dictation (text must land about 200 ms after release; code words matter), the
assistant's ears, and the assistant's voice (one sentence at a time, word timings for marks).
Savi picks; this is the evidence and a recommendation.

| | Cloud speech-to-text | Cloud voice | Open models to add |
|---|---|---|---|
| 1 | **ElevenLabs Scribe v3 Live**: 2.86% WER at 81 ms (AA), commit on release, key terms mid-session; keeps data by default | **ElevenLabs** Flash v2.5 / v4 Turbo: #2–3 on the arena, ~195 ms measured, character timings; trains by default unless you opt out | **Phonon 31m** voice (Apache-2.0): 13 ms to first audio, in FluidAudio and mlx-audio-swift; next to Kokoro, picked by a blind listen |
| 2 | **AssemblyAI STT-3.7 Realtime**: 3.22% at 101 ms, force-endpoint, 100 key terms included; keeps nothing once the account opts out of training | **Fish Audio S3 Pro** (shipped, ADR 0033): #4, $15 per million bytes, an OpenAI-compatible route; vendor latency only | **Parakeet Ultra** (or TDT v3) in FluidAudio (CC-BY-4.0): half the misheard code words at 38 ms; needs Nano's number rule and the word checker, then `just eval` |
| 3 | **Deepgram Nova-3** (Flux for the assistant): measured here at 121 ms; the only per-request privacy flag; weakest accuracy of the fast group | **Inworld TTS-2 / Flash**: fastest measured (81–166 ms), cheapest, word + phoneme + viseme timings; mid-pack quality | **Pocket TTS** voice (CC-BY-4.0), already in FluidAudio: a second small streaming voice |
| 4 | **Soniox v6**: 80 ms, $0.12/hour, never trains, real-time audio never stored; middling accuracy | **Cartesia Sonic 3.6**: keeps prosody across streamed sentences, word timings; 292 ms measured | **Moonshine v2 streaming** (MIT), only if showing words while you talk becomes a feature (measured: first words 0.85 s in) |
| 5 | **OpenAI `gpt-transcribe`** through the OpenAI-compatible adapter: best code-entity score of any self-serve API, cheapest to build; batch, latency unmeasured | **Speechify Simba 3.5**: #6 at $10–15/M, speaks whole sentences with word marks; latency unmeasured | |

Watch, not ranked: Microsoft MAI-Transcribe-2-Streaming (best accuracy for its speed on AA, 2.51%
at 128 ms, but preview and needs an Azure resource), Gemini 3.8 Flash TTS (strong, keys are
common, but no word timings and its price doubles on 2027-01-01).

### Order to add them

Each step is cheap where it reuses a seam Morse has, and the cloud speech-to-text steps start with
a measurement on Savi's keys (§7), because nothing public scores the fast providers on code words.

| # | What | Direction | Why this place | Build cost |
|---|---|---|---|---|
| 0 | **Fish Audio** (shipped, ADR 0033) | Voice | First cloud voice; #4 on the arena at $15/M | Done |
| 1 | **ElevenLabs voice** (Flash v2.5; v4 Turbo on its dialogue socket) | Voice | Named by Savi, top-3 quality, character timings for marks; the same key later does speech-to-text. Its protocol may also carry Fish's ElevenLabs-compatible route | New WebSocket adapter in `MorseModels` |
| 2 | **Phonon 31m** local voice | Voice | Measured best open voice for streaming; no new dependency | FluidAudio model + pinned download (ADR 0014) |
| 3 | **OpenAI-shaped `/v1/audio/transcriptions`** (OpenAI `gpt-transcribe`, Groq, Together) | Speech in | Cheapest cloud adapter; best self-serve code-entity score; OpenAI keys already in the Keychain; good for the assistant's question first | One HTTP adapter; batch latency to measure before dictation |
| 4 | **Parakeet Ultra / v3 trial** with the word checker and a number rule | Speech in (local) | Half the misheard code words at Parakeet's speed; the cheapest possible accuracy gain | An `AsrModelVersion` case, a pin, a style rule; `just eval` decides |
| 5 | **ElevenLabs Scribe v3 Live** | Speech in | Most accurate fast streamer on AA; same key as step 1 | WebSocket adapter; `speech-bench` run first |
| 6 | **AssemblyAI STT-3.7 Realtime** | Speech in | Near-top accuracy with a self-serve no-retention setting | WebSocket adapter; `speech-bench` run first |
| 7 | **Inworld TTS-2** or **Cartesia Sonic 3.6** | Voice | Best timing data for marks (Inworld) or prosody across sentences (Cartesia) | WebSocket adapter each |
| 8 | **OpenAI-shaped `/v1/audio/speech`** presets | Voice | Fish's compatible route, AssemblyAI, local servers; no timings | One HTTP adapter |
| – | On request: Deepgram (code already in `speech-bench`), Soniox (cheapest, most private), Speechify, Gemini TTS, Microsoft MAI once out of preview | | | |

Not recommended: OpenAI's voices (shut down 2027-01-06), Hume, PlayHT, LMNT (gone), Gladia
(trains on self-serve data by default), Rev (slow, least accurate on AA), Cohere's API (batch, no
word list, and the same model runs locally already), and any open voice under a non-commercial or
research-only licence.

---

## 1. Cloud speech-to-text

**Latency** is Artificial Analysis' "time to final" (AA TTF): from the end of speech to the final
text, with a forced endpoint sent where the provider has one, which is the same event as Morse's
key release. AA measures from its own network; add about one round trip for a home Mac.
**Accuracy**: AA's streaming word error rate on general speech (AA-S; no code in it), and the
Hugging Face Open ASR Leaderboard's VoiceCodeBench entity match (VCB-EM, higher is better:
names, numbers, identifiers in 300 workplace recordings), the closest public stand-in for Morse's
code words. Only batch APIs are on the leaderboard. Prices are per hour of audio.

| Provider, model | Streaming, how it finishes | AA TTF | AA-S WER | VCB-EM | Word boosting | Langs | $/hr stream / batch | Retention | API shape |
|---|---|---|---|---|---|---|---|---|---|
| **ElevenLabs** Scribe v3 Live / v3 | WebSocket, manual `commit` | **81 ms** | **2.86%** | not listed | 100 terms, updatable mid-session; 10k-term library | 90+ | 0.22 / 0.20 | Kept by default; zero retention enterprise only | Own WS + REST; one key also does voices |
| **AssemblyAI** STT-3.7 Realtime (Agent) | WebSocket, `ForceEndpoint` | 101 ms | 3.22% | 86.5 (U3.5 Pro) | 100 terms + prompt, mid-stream, included | 32 | 0.30–0.45 (billed while the socket is open) / 0.21 | Nothing kept once the account turns training off (self-serve) | Own WS |
| **Deepgram** Nova-3 / Flux | WebSocket, `Finalize` | 66 ms / 42 ms (**121 ms measured here**) | 6.59% / 5.91% | not listed | `keyterm`, 500 tokens, mid-stream | 55+ / en, 10 | 0.29 / 0.26 | **Per-request `mip_opt_out=true`** keeps nothing | Own WS (already in `speech-bench`) |
| **Soniox** v6 | WebSocket, `finalize` | 80 ms | 4.57% | not listed | `context`: terms and text, 8k tokens | 60+ | **0.12 / 0.10** | **Never trains; real-time never stored** | Own WS |
| Microsoft MAI-Transcribe-2-Streaming / 2.5 | WebSocket (preview) | 128 ms | **2.51%** | 87.8 (Azure Speech) | batch: 10,000-word phrase list; streaming unverified | 60 / 65 | ~0.54 / 0.10–0.36 | Azure policy (not read) | Needs an Azure resource and region |
| Cartesia Ink-2 | WebSocket, `finalize` | 136 ms | 3.17% | not listed | 100 key terms at connect | English (unverified) | ~0.40–0.61 | Zero retention enterprise only | Own WS |
| **OpenAI** `gpt-transcribe` / `gpt-live-transcribe` | Batch REST; or Realtime WS with `commit` | live: 812 ms; batch and commit: unmeasured | live 3.92% | **90.0** (best self-serve) | prompt + keywords | many | 1.02 live / 0.27 | `/audio/transcriptions` keeps nothing; realtime keeps 30 days | **OpenAI `/v1/audio/transcriptions`** |
| Mistral Voxtral Mini Transcribe Realtime 3 / Mini 3, Small 3 | WebSocket (preview) | 755 ms | 3.57% | 89.6 / 89.5 | `context_bias` | 35–50 | 0.48 / 0.21–0.24 | Zero retention on request | REST close to OpenAI's (unverified) + WS |
| Google Gemini 3.5 Transcribe Live / Chirp 3 | Live API WS | 395 / 1,276 ms | 4.00 / 4.80% | not listed | up to 1,000 terms | 85+ | 0.54 / 0.30 | Paid tier not trained on | Own WS |
| xAI Grok Voice Transcribe 2.0 | WS (protocol not documented) | 490 ms | 2.73% | not listed | not documented | 25–38 | 0.20 / 0.10 | unclear | REST `/v1/stt` |
| Groq Whisper large-v3 / turbo | **batch only** | – | – | 85.8 (open turbo) | prompt, 224 tokens | ~99 | – / 0.04–0.11 (10 s minimum) | Not stored by default | **OpenAI-compatible** |
| Speechmatics Linden 1 / Melia 1 | WebSocket | 157 ms | 4.42% | not listed | up to 20,000 items | 55+ | 0.30 / 0.24 | Real-time never stored; training opt-in | Own WS |
| Gladia Solaria-1 / -3 | REST then WS | 1,523 ms | 7.82% | 84.5 (S-3) | included | 100+ | ~0.47 / ~0.27 | **Self-serve trains by default** | Own |
| Rev.ai Reverb | WebSocket | 697 ms | 10.14% | not listed | by id | 9+ | 0.20 | not found | Own |
| Cohere Transcribe 2.0 API | **batch only** | – | – | 87.8 (2.0) | **none** | 14 | trial; production per GPU-hour | not stated | REST, 25 MB |

Sources: [AA streaming](https://artificialanalysis.ai/speech-to-text/streaming) and
[batch](https://artificialanalysis.ai/speech-to-text) (fetched 2026-12-08), the
[Open ASR Leaderboard](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard) (build
2026-12-07), each provider's own docs (linked per row in `notes/stt-cloud.md`).

- **Every provider here works straight from the Mac with the user's key**; none needs a server.
  Most take the key as a header on the WebSocket upgrade, which `URLSessionWebSocketTask` does
  (Deepgram's adapter in `speech-bench` already does). Gemini Live wants it in the URL; Gladia
  mints a socket URL with a REST call first; Azure needs a region.
- **General-speech WER doesn't predict code words.** On this Mac Deepgram matched Parakeet on
  pasted accuracy but got fewer code-word prompts right (25 vs 26 of 65 with key terms). The
  fast providers have no public code-word score at all. They have to be run through
  `just speech-bench` with Morse's word list before any is called better than Parakeet.
- **New since November.** AssemblyAI launched a Dictation API (one chunked POST that returns raw
  and cleaned-up text, $0.62/hour): a ready-made comparison for Morse's own cleanup. ElevenLabs
  shipped Scribe v3 and v3 Live on 2026-11-10. OpenAI keeps only `gpt-transcribe` after
  2027-02-26. Speechmatics' and Mistral's older realtime models retired in October.

## 2. Cloud voices

**TTFA** is time to first audio. Independent TTFA is from
[Coval's benchmark](https://www.coval.ai/blog/tts-latency-benchmark-2026/) (30-day averages to
2026-10-28, from us-east-1, clock stops at the first audible sample). **Elo** is the
[Artificial Analysis speech arena](https://artificialanalysis.ai/text-to-speech/leaderboard),
fetched 2026-12-08 (109 models). Prices per million characters.

| Provider, model | TTFA vendor / Coval | Elo (rank) | Text streamed in | Word timings in the stream | $/M chars | Cloning | Retention | OpenAI `/v1/audio/speech` |
|---|---|---|---|---|---|---|---|---|
| **ElevenLabs** v4 Turbo / Flash v2.5 | ~100–150 ms / 194, 198 ms | **1343 (#2)** / 1074 (#63) | WS (v4 Turbo on a different socket from Flash) | **Characters** | 40 (v4, v3: 80) | Instant + professional (voice captcha) | Trains unless you opt out; zero retention enterprise | No |
| **Fish Audio** S3 Pro | 80–102 ms / none yet | **1334 (#4)** | WS (MessagePack) | Words on an SSE route; characters on its ElevenLabs-compatible route | **15 per million bytes** | Instant | Vague; zero retention enterprise | **Yes** (no timings) |
| **Inworld** TTS-2 / Flash | <100 / **166, 81 ms** | 1273 (#11) / 1215 (#20) | WS + HTTP | **Words + phonemes + visemes** | 7–25 by plan | Yes | **Zero retention self-serve** ($300/month plan up) | No |
| **Cartesia** Sonic 3.6 | sub-90 / 292 ms | 1294 (#7) | WS with **continuations (keeps prosody)**, cancel per context | **Words + phonemes** | 38–65 | Instant / pro | Trains unless you opt out | No |
| **Speechify** Simba 3.5 | – / 111–122 ms (3.0, 3.2) | 1295 (#6) | WS, speaks whole sentences | Words | 10–15 | With recorded consent | not researched | No |
| Google Gemini 3.8 Flash TTS | – / – | 1284 (#8) | complete text in (unverified) | **No** | ~16 (doubles 2027-01-01) | Custom voices | Paid tier not trained on | No |
| Deepgram Flux TTS / Aura-2 | 80 / 203, 300 ms | 1050 (#75) / – | WS, flush | **No** | 45 / 30 | – | **Per-request opt-out** | No |
| Rime Coda / Mist v3 | 37 (Mist) / 339, 319 ms | 1122 (#44) / – | HTTP + WS | Coda: words | ~50 / ~30 | Enterprise | not stated | No |
| Azure HD 2.5 / Neural | – / – | 1155 (#34) / 1033 (#84) | SDK text streaming | Word boundaries + visemes | 15–22 | With consent | **Keeps no text or audio** | Separate deployment |
| MiniMax Speech 2.8 HD / Turbo | – / – | 1172 (#31) / 1150 (#37) | WS | Words | 60–100 | Yes | not researched | No |
| Smallest.ai Lightning v3.1 | ~200 / 393 ms | 1279 (#10) | HTTP, SSE, WS | Some voices | ~19.50 | Yes | Audio not kept | No |
| Murf Falcon 2 | <100 / 200 ms | 1158 (#33) | HTTP + WS | Words | 10 | – | not stated | No |
| AssemblyAI TTS-1 | – / 232 ms | 1207 (#22) | WS + HTTP | Native route only | 15 | Yes | not researched | **Yes** (no timings) |
| Mistral Voxtral TTS 3 | ~90 model / – | 1210 (#21) | complete text in | No | 16 | Zero-shot | not researched | Nearly |
| xAI Grok TTS | – / 345 ms | 1161 (#32) | WS | not found | 15 | Yes | not researched | No |
| Alibaba Qwen-Audio-3.1 TTS Plus | – / – | **1352 (#1)** | not found | not found | ~27.6 (AA) | – | – | via OpenRouter |
| ~~OpenAI~~ `gpt-4o-mini-tts`, `tts-1` | – | 1088–1108 | HTTP out only | **No** | 12–15 | Approval | Nothing kept by default | **Shuts down 2027-01-06** |
| ~~Hume~~ Octave 2, ~~PlayHT~~, ~~LMNT~~ | – | – | – | – | – | – | – | **Shut down** |

Sources: each provider's docs, linked per row in `notes/tts-cloud.md`.

- **For one sentence at a time** (how Morse speaks, ADR 0027): Cartesia is the only provider that
  documents keeping the voice's flow across separately sent pieces. ElevenLabs and Fish take text
  over a socket and `flush` per sentence; how prosody carries across flushes isn't documented.
  Speechify's socket splits on sentences itself. The OpenAI-shaped routes are one HTTP request per
  sentence: simplest, but each pays connection setup and is spoken without the one before it.
- **For marks** (ADR 0028), word timings in the stream matter: Inworld (words, phonemes, visemes),
  Cartesia (words, phonemes), ElevenLabs and Fish (characters, or words on Fish's SSE route).
  OpenAI, Deepgram and Gemini give none, so Morse would estimate from the text as it does for
  Kokoro today.
- **Fish via the ElevenLabs protocol.** Fish documents an ElevenLabs-compatible route with
  character timings, so one ElevenLabs-protocol adapter might serve both (unverified that it
  covers the WebSocket).

## 3. Open speech-to-text models on Apple silicon

### Measured here

`just speech-bench` on the 65 eval clips (synthetic 30, holdout 20, prose 15; macOS `say`
voices, 1.8–5.6 s, median 3.0 s), 5 timed runs each after a warm-up, the way
[`cohere-transcribe.md`](cohere-transcribe.md) measured Cohere. Time is release → text (the
whole transcription; these are batch models). Accuracy is scored the scoreboard's way on what
Morse would paste; "names around" adds the project's and screen's names as in real use
(ADR 0019). Pairs are synthetic / holdout. The `fa-*` rows are FluidAudio's Core ML builds of
other Parakeet-family models, with no word checker, so compare them with "Parakeet, no word
checker". The `mlx` rows run through mlx-audio in Python, 8-bit. Full tables, including each
stage: [`research/speech-landscape/results/stt.md`](../../research/speech-landscape/results/stt.md).

| Model | Runtime | p50 / p90 | Peak memory | Prompts with a code word wrong, names around | Code words misheard, names around | WER, names around | Prose WER |
|---|---|---|---|---|---|---|---|
| **Parakeet Clean** (`bark-3.0`) + word checker: today's default | FluidAudio | 63 / 95 ms | 470 MB | **9 of 30 / 11 of 20** | 5 / 8 | 12.5 / 18.3% | **3.8%** |
| Parakeet Clean, no word checker | FluidAudio | **36 / 39 ms** | 470 MB | 9 / 13 | 5 / 9 | 12.5 / 21.0% | 3.8% |
| **Parakeet Ultra** (Moondream) | FluidAudio | 38 / 40 ms | 80 MB* | 9 / 14 | **3 / 6** | **10.6** / 18.3% | 7.6% |
| Parakeet TDT 0.6B v3 | FluidAudio | 38 / 42 ms | 121 MB* | **8** / 15 | **2 / 6** | 11.1 / **17.7%** | 5.7% |
| Parakeet TDT 0.6B v2 | FluidAudio | 42 / 46 ms | 111 MB* | 10 / 14 | 2 / 6 | 12.0 / 22.0% | 8.3% |
| Phonon-2.5 (Fermion) | FluidAudio | 42 / 45 ms | 92 MB* | 12 / 14 | 5 / 7 | 17.1 / 21.0% | 8.3% |
| Qwen3-ASR 0.6B | mlx-audio (Python) | 93 / 105 ms | 2.1 GB | 12 / 15 | 7 / 5 | 12.0 / 17.2% | 7.0% |
| Qwen3-ASR 1.7B | mlx-audio (Python) | 192 / 223 ms | 3.7 GB | 12 / **10** | 3 / 6 | 15.3 / 17.7% | 5.1% |
| Granite Speech 4.0 1B | mlx-audio (Python) | 264 / 387 ms | 6.5 GB | 15 / 18 | 6 / 10 | 11.6 / 22.6% | 8.3% |
| *Cohere Nano (shipped, ADR 0030)* | mlx-audio-swift | 63 / 64 ms (5 s clip) | +660 MB | 9 / 12 | 3 / 4 | 11.1 / 16.1% (no names) | 1.9% |

\* Core ML models run mostly on the Neural Engine, whose memory may not show in the process's
footprint. The Cohere Nano row is from [ADR 0030](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0030-cohere-nano-runs-on-mlx-in-morsespeech-as-a-spee.md)
and [`cohere-transcribe.md`](cohere-transcribe.md), measured the same way on the same Mac.
Load times aren't comparable here (first loads compiled Core ML models and downloaded weights).

What it says:

- **No open model beats what Morse ships, on Morse's own sets.** With names around, Parakeet
  Clean with its word checker gets 9 / 11 prompts wrong; the best of the rest are v3 (8 / 15) and
  Qwen3-ASR 1.7B (12 / 10). Each wins on one set and loses on the other.
- **The newer Parakeets hear code words better but write them in a style Morse's rules weren't
  tuned for.** Ultra and v3 mishear half as many code words as Morse's Parakeet (2–3 / 6 against
  5 / 8, close to Cohere Nano) and are as fast (38 ms without a word checker). But their prose is
  worse only because they write numbers as digits ("a perfect 10" where the set expects "ten"),
  the same thing Cohere's style rule fixed (ADR 0030), and they weren't run with the word
  checker. Both are cheap to try properly: an `AsrModelVersion` case in the FluidAudio Morse
  already uses, a pinned download, Nano's number rule, and the word checker on.
- **Phonon-2.5 and Granite are worse here**; Granite is also slow and big. Qwen3-ASR 0.6B is
  fast enough (93 ms) but no better than Parakeet. 1.7B is the best on holdout and the slowest
  usable one.
- **Already measured, not repeated**: Whisper large-v3-turbo through WhisperKit 444 ms; Moonshine
  medium streaming 72 ms after release with first words 0.85 s into the clip; Voxtral Realtime 4B
  960 ms (`speech-providers.md`). Whisper's MLX build didn't load in mlx-audio 0.6.10 (it wants a
  separate processor), and Nemotron 3.5 streaming isn't in that version's model table.

### The wider field (sourced, not measured here)

| Model | Licence | Size | Mac runtime | Open ASR (9-set avg WER, rank of 79) | VCB entity match | Streaming |
|---|---|---|---|---|---|---|
| Cohere Transcribe 2.0 | Apache-2.0 | 2B | FluidAudio 0.18.6, mlx-audio-swift | **4.97 (#3, best open)** | 87.8 | no |
| Cohere Transcribe 2.0 Nano | Apache-2.0 | 0.46B | same (in Morse) | 5.77 (#16) | 86.6 | no |
| Fluid Speech Pro (FluidVoice, on Ultra) | CC-BY-4.0 + credit line | 0.63B | card claims FluidAudio; not in its README (unverified) | 6.06 (#25), best under 1B | 83.9 | no |
| Qwen3-ASR 1.7B / 0.6B | Apache-2.0 | 1.7B / 0.9B | mlx-audio-swift | 6.15 / 7.07 | 86.6 / 80.8 | no (windowed) |
| Parakeet Ultra | CC-BY-4.0 | 0.6B | FluidAudio, mlx-audio-swift | 6.56 (#31) | 84.4 | no |
| Parakeet TDT v2 / v3 | CC-BY-4.0 | 0.6B | FluidAudio, MLX | 6.93 / 7.04 | 85.7 / 78.8 | chunked |
| Nemotron Speech Streaming en 0.6B | NVIDIA "other" | 0.6B | FluidAudio, mlx-audio-swift | 7.47 | 75.6 | **yes** |
| Moonshine v2 medium | MIT | 0.25B | `moonshine-swift` (ONNX) | not listed | – | **yes** |
| Kyutai STT 1B / 2.6B | CC-BY-4.0 | 1–2.6B | `moshi-mlx` (Python) | not listed | – | **yes**, word times |
| Whisper large-v3-turbo | MIT | 0.8B | WhisperKit, whisper.cpp, MLX | 8.75 (#66) | 85.8 | WhisperKit |
| Canary-Qwen 2.5B | CC-BY-4.0 | 2.5B | none on Mac | 6.92 | – | no |
| Voxtral Mini 3B / Realtime 4B | Apache-2.0 | 3–4B | mlx-audio(-swift) | 8.32 / 9.72 | – | Realtime yes |
| Granite Speech 5.0 2B | Apache-2.0 | 2.3B | mlx-audio-swift | 6.68 | 72.9 | no |
| Kroko ASR XL | community licence, revenue cap | 0.15B | sherpa-onnx | 6.59 | – | no, and gated |

Source: [Open ASR Leaderboard v1.18.1](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard),
2026-12-07 (now a 9-set average, not comparable with older figures); runtimes from the
[FluidAudio](https://github.com/FluidInference/FluidAudio) and mlx-audio-swift READMEs; licences
from each model card (links in `notes/open-models.md`). Leaderboard WER is long-form general
speech; on Morse's short code-heavy clips the order changes, as the measured table shows.

## 4. Open voices on Apple silicon

### Measured here

`research/speech-landscape/bench_tts.py` (mlx-audio 0.6.10, Python, on the GPU) and
`bench_phonon.py` (Phonon's own Rust runtime, `ptts` 0.7.1, CPU), six short assistant-style
sentences, 3 runs after a warm-up, median. **First audio** is from the call to the first audio
chunk of the first sentence, streamed where the model streams. **RTF** is render time over audio
length across all six (under 1 is faster than real time). **Words wrong** is a rough
intelligibility check: Parakeet v2 transcribes what each voice said, scored against the text
(75 words). It catches skipped or garbled words; it says nothing about how natural a voice
sounds, which needs a listen. Raw results:
[`research/speech-landscape/results/tts.jsonl`](../../research/speech-landscape/results/tts.jsonl);
the WAVs are in `.build/speech-landscape/tts/` after a run.

| Voice | Licence | First audio | RTF | Peak memory (GPU / process) | Words wrong | Arena |
|---|---|---|---|---|---|---|
| *Kokoro-82M (in Morse, ADR 0027)* | Apache-2.0 | 179 ms (whole sentence, not streamed) | **0.028** | – | – | AA 1058 (#72); TTS Arena #29, best open |
| **Phonon 31m** (Gradium) | Apache-2.0 | **13 ms** (80 ms frames, CPU) | 0.105 | – / 282 MB | 0 of 75 | AA 1103 (#50), above Kokoro |
| **Pocket TTS** (Kyutai) | CC-BY-4.0 (some voices differ) | 177 ms | 0.115 | 951 / 441 MB | 0 | not ranked |
| Soprano 1.1 80M | Apache-2.0 | 216 ms | 0.052 | 359 / 656 MB | 0 | not ranked |
| ZONOS3 Mini | Apache-2.0 | 253 ms | 0.288 | 1.95 / 1.5 GB | 0 | not ranked |
| Qwen3-TTS 0.6B CustomVoice | Apache-2.0 | 653 ms | 0.848 | 5.7 / 2.4 GB | 0 | not ranked |
| Chatterbox Turbo | MIT; **retired upstream Aug 2026** | 676 ms | 0.309 | 4.1 / 3.4 GB | 0 | TTS Arena #26 |
| Orpheus 3B (4-bit) | Apache-2.0 on Llama 3.2; upstream gated | 4.9 s | 1.657 (slower than real time) | 3.6 / 2.6 GB | 3 of 75 | – |
| VibeVoice Realtime 0.5B | MIT, "research only" | 3.4 s | 1.616 | 5.0 / 2.4 GB | garbled (108%) | – |

Kokoro's row is from `research/assistant/results/kokoro.json` (same Mac, same mlx-audio model,
a longer sentence); in Morse it runs through FluidAudio on Core ML, which FluidAudio puts at
36–54 ms for about 3 s of audio on an M5 Pro. It didn't run in this venv (its English front end
needs espeak-ng data the bundled loader couldn't find). Not run: Kitten (needs espeak-ng
installed), MeloTTS (needs `g2p_en`), Sesame CSM (its prompt voices are gated), and the
non-commercial ones below. VibeVoice's MLX port babbled without a voice prompt; that's a port
or setup problem, not a verdict on the model, but its licence rules it out anyway.

What it says:

- **Phonon 31m is the one to try next to Kokoro.** It starts speaking almost at once (its first
  80 ms frame in 13 ms, on the CPU, leaving the GPU to a local language model), every word came
  out right, it uses under 300 MB, it ranks above Kokoro on Artificial Analysis, and both
  FluidAudio and mlx-audio-swift already run it. Whether people prefer it to Kokoro needs a blind
  listen.
- **Pocket TTS** is the other small streaming voice, already in FluidAudio, with voice cloning
  (which Morse doesn't need).
- **The 0.5B+ voices are too slow for one sentence at a time** next to a local language model:
  0.6–5 s to first audio and gigabytes of GPU memory.

### The wider field (sourced, not measured here)

| Voice | Licence for an MIT app | Mac runtime | Notes |
|---|---|---|---|
| Kokoro-82M | OK (Apache-2.0) | FluidAudio (in Morse), mlx-audio; **not in mlx-audio-swift** | Best-ranked maintained open voice |
| Phonon 31m / 40m | OK (Apache-2.0); 40m repos gated | FluidAudio, mlx-audio-swift, `ptts` | Streams |
| Pocket TTS | OK with attribution (CC-BY-4.0) | FluidAudio, mlx-audio-swift | `kyutai/pocket-tts` is gated; the no-cloning repo isn't |
| Supertonic 3 | **Unclear** (OpenRAIL-M, use restrictions) | ONNX, FluidAudio | 31 languages |
| Kitten TTS 2 nano | OK (Apache-2.0) | ONNX | 9–17 MB |
| Qwen3-TTS 0.6B / 1.7B | OK (Apache-2.0) | mlx-audio-swift | Slow here (above) |
| Kyutai TTS 1.6B | OK with attribution | `moshi-mlx` | Streams text in; audio lags text 1.28 s by design |
| Chatterbox (all) | OK (MIT) but **retired** Aug 2026; watermark on output | FluidAudio beta | |
| Orpheus 3B, Sesame CSM 1B, NeuTTS | Gated upstream (account click) | mlx-audio | Too slow (Orpheus) |
| **Fish S1-mini, S2 Pro, Voxtral TTS, F5-TTS** | **No: non-commercial** | – | Fish's open weights aren't usable; its cloud is |
| VibeVoice Realtime, Dia2 | **No: research only** | – | |
| Piper | **No: GPL-3.0** | – | |

Sources: model cards and READMEs linked in `notes/open-models.md`;
[TTS Arena](https://huggingface.co/spaces/TTS-AGI/TTS-Arena-V2) and the
[AA open-weights filter](https://artificialanalysis.ai/text-to-speech/leaderboard?open_weights=true).
No open voice is near the top of either arena: the best are about 200 Elo below #1.

## 5. LiveKit as a signal

Read through LiveKit's docs server on 2026-12-08 ([STT models](https://docs.livekit.io/agents/models/stt/),
[TTS models](https://docs.livekit.io/agents/models/tts/), [Inference pricing](https://livekit.com/pricing/inference)).
No LiveKit account was used.

- **Agents plugins** (your own key): 32 speech-to-text and 39 voice plugins. Every provider in the
  shortlist has one, except Hume and PlayHT (dead) and Rev and Cohere (no plugin).
- **LiveKit Inference** (one LiveKit key, zero data retention on every plan) is the curated list,
  and the better signal of which vendors matter to voice-agent builders:

| Direction | On Inference ($ per minute, or per million characters, Build plan) | Plugin only |
|---|---|---|
| Speech-to-text | AssemblyAI Universal-Streaming 0.0025, STT 3.7 Realtime Agent and Universal-3.6 Pro 0.0075; Deepgram Nova-3 0.0048, Flux 0.0065; Cartesia Ink Whisper 0.003, Ink 2 0.009; Gemini 3.5 Transcribe Live 0.0095; Inworld STT 1 0.0025; Meta Muse Voice Transcribe 0.003; OpenAI GPT-Live Transcribe 0.017; Speechmatics Linden-1 0.005, Oak-1 0.0038; xAI 0.0033 | ElevenLabs, Soniox, Gladia, Groq, Mistral, Google Cloud, Azure, AWS, Nvidia and 15 more |
| Voices | Fish Audio S2/S3 Pro $15, Drama 3 $10; Inworld TTS-2 $25, Flash $15; Deepgram Aura-2 $30, Flux TTS $45; Cartesia Sonic 3–3.6 $50; Rime Coda $50, Mist v3 $30; Gemini 3.8 Flash TTS $24, Flash-Lite $16; AssemblyAI TTS-1 $15; Gradium $48; xAI $15 | ElevenLabs, OpenAI, Azure, Google Cloud, Polly, MiniMax, Murf, Speechify, Neuphonic, Resemble, Smallest.ai, Kokoro and more |

- What it says: AssemblyAI, Deepgram, Cartesia and Inworld are on Inference in **both**
  directions; Fish, Rime and Gemini for voices. ElevenLabs isn't on Inference at all, though it's
  the most common plugin pairing in LiveKit's own examples.
- LiveKit itself isn't a speech provider for Morse: an Inference key works only from a LiveKit
  agent. It becomes relevant with the remote stage (`speech-providers.md`, "LiveKit belongs later").

## 6. What each would cost to build: the seams Morse already has

| Seam | Today | What fits it cheaply | What needs a new adapter |
|---|---|---|---|
| `SpeechToText` (ADR 0012), local | Parakeet (FluidAudio, Core ML), Cohere Nano (mlx-audio-swift) | Any FluidAudio Parakeet-family model (Ultra, Phonon-2.5, v2, v3) is an `AsrModelVersion` case plus a pinned download (ADR 0014); any mlx-audio-swift model (Qwen3-ASR, Granite, Nemotron streaming) is a model id in the same package as Nano | Moonshine (its own Swift package, ONNX), WhisperKit, Kyutai |
| `SpeechToText`, cloud | none (Deepgram only in `speech-bench`) | **OpenAI-shaped batch**: OpenAI, Groq, Together (one adapter, URLSession multipart, keys already in the Keychain for OpenAI) | Every streaming provider: one WebSocket adapter each (ElevenLabs, AssemblyAI, Deepgram, Soniox, Cartesia). Deepgram's protocol code exists in `Tools/speech-bench/Sources/speech-bench/Deepgram.swift` |
| `TextToSpeech` (ADR 0027), local | Kokoro (FluidAudio) | FluidAudio's other voices (Pocket TTS, Phonon, Supertonic, Paradee); mlx-audio-swift's (Phonon, Pocket, Qwen3-TTS) | – |
| `TextToSpeech`, cloud | Fish (ADR 0033) | **OpenAI-shaped `/v1/audio/speech`**: Fish's compatible route, AssemblyAI, local servers. OpenAI itself drops off 2027-01-06 | ElevenLabs WS (and maybe Fish's ElevenLabs-compatible route), Cartesia WS, Inworld, Speechify, Deepgram |

Each cloud provider also needs, per ADR 0008/0012 style: a row in the ADR saying what's sent to
whom, the Keychain item, the network guard touching `docs/adr/`, and a `MorseModels` home for the
network code (`scripts/guards.sh`).

## 7. Measuring the clouds: what Savi runs

`just speech-bench --cloud` measures every provider ADR 0034 shortlisted, with Savi's own keys,
before any of them ships. Nothing in the app changes. The adapters live in
`Tools/speech-bench/CloudBench`, one per provider, written from each vendor's API docs as they
read on 2026-12-08 (`research/speech-landscape/notes/cloud-apis.md`). None has been run
against the real services yet: the first run is the test.

**Speech to text.** The 65 eval clips go to each provider the way a microphone would send them:
streaming providers get the audio in real time and the "key release" message at the end of the
clip (ElevenLabs `commit`, AssemblyAI `ForceEndpoint`, Deepgram `Finalize`, Soniox `finalize`);
batch providers get the whole clip as one upload at the moment the clip ends. The clock runs from
the end of the clip to the final text. Each transcript then goes through the same spelling, text
rules and code-words stage as Parakeet's, and is scored the same way: word accuracy, code-word
prompts right (out of 50), and the same with names around. Parakeet runs in the same session as
the bar to beat. Key terms are the written forms of the words Parakeet's word checker listens
for, sent wherever a provider takes them (Groq's Whisper doesn't).

| Id | Provider and model | How it ends a clip |
|---|---|---|
| `openai` | OpenAI `gpt-transcribe`, `/v1/audio/transcriptions` | one upload |
| `groq` | Groq `whisper-large-v3-turbo`, same OpenAI shape | one upload |
| `scribe` | ElevenLabs Scribe v3 | one upload, raw PCM |
| `scribe-live` | ElevenLabs Scribe v3 Live | last chunk has `commit: true` |
| `assemblyai` | AssemblyAI STT-3.7 Realtime (Agent model) | `ForceEndpoint` |
| `assemblyai-batch` | AssemblyAI STT-3.7 | upload, submit, poll; deleted after |
| `nova-3+keyterms` | Deepgram Nova-3 | `Finalize` |
| `flux-close` | Deepgram Flux | `CloseStream` |
| `soniox` | Soniox `stt-rt-v6` | `finalize` |

**Voices.** The six assistant-style answers the local voices were measured on (§4), one request
per answer, the way Morse's speaker asks for a sentence. The clock runs from the request to the
first audio, and to the last byte. Every voice is asked for 24 kHz 16-bit PCM. Each answer's
audio is transcribed back by Parakeet to count words that came out wrong, and saved twice: by
name, and under a shuffled letter in `listen/` for a blind listen (the letters are matched to
voices in `results.json`, `listenKey`). Fish's own `/v1/tts`, called the way the app calls it, is
the baseline.

| Id | Voice | Route |
|---|---|---|
| `fish` | Fish Audio S3 Pro (baseline) | `/v1/tts`, `latency: low` |
| `fish-openai` | Fish Audio S3 Pro | the OpenAI-shaped `/compat/v1/audio/speech` |
| `elevenlabs-flash` | ElevenLabs Flash v2.5 | HTTP stream |
| `elevenlabs-v4-turbo` | ElevenLabs v4 Turbo | Text-to-Dialogue socket (the only place ElevenLabs serves it) |
| `inworld`, `inworld-flash` | Inworld TTS-2, TTS-2 Flash | HTTP stream (NDJSON) |
| `cartesia` | Cartesia Sonic 3.6 | server-sent events |
| `speechify` | Speechify Simba 3.5 | HTTP stream |

### Steps

1. **Get the keys you want to test.** Any subset works; providers without a key are skipped.

   | Provider | Where | Keychain account |
   |---|---|---|
   | OpenAI | https://platform.openai.com/api-keys | `openai` |
   | Groq | https://console.groq.com/keys | `groq` |
   | ElevenLabs (Scribe and voices) | https://elevenlabs.io/app/settings/api-keys | `elevenlabs` |
   | AssemblyAI | https://www.assemblyai.com/dashboard/api-keys | `assemblyai` |
   | Deepgram | https://console.deepgram.com/ | `deepgram` (already stored if you ran the Deepgram bench) |
   | Soniox | https://console.soniox.com/ | `soniox` |
   | Fish Audio | https://fish.audio/app/api-keys/ | `fish` |
   | Inworld | https://platform.inworld.ai/ (API Keys; copy the "Basic (Base64)" key as it is) | `inworld` |
   | Cartesia | https://play.cartesia.ai/keys | `cartesia` |
   | Speechify | https://console.speechify.ai/api-keys | `speechify` |

2. **Store each key in the Keychain, in your own terminal.** One command per provider; replace
   the last word with the account from the table. `security` asks for the key, so it never
   lands in your shell history or in a chat:

   ```bash
   security add-generic-password -U -s fyi.savi.morse.bench -a openai -w
   ```

   An environment variable works instead (`OPENAI_API_KEY`, `GROQ_API_KEY`,
   `ELEVENLABS_API_KEY`, `ASSEMBLYAI_API_KEY`, `DEEPGRAM_API_KEY`, `SONIOX_API_KEY`,
   `FISH_API_KEY`, `INWORLD_API_KEY`, `CARTESIA_API_KEY`, `SPEECHIFY_API_KEY`) and wins over
   the Keychain. The bench reads Keychain items through `/usr/bin/security`, the tool that
   stored them, so macOS doesn't ask for permission.

3. **Turn on the privacy settings that exist** (the bench sets the per-request ones itself):
   - Groq: Settings → Data Controls, zero data retention on.
   - AssemblyAI: Dashboard → Data Controls, opt out of model training (paid accounts only).
     Once it has a transcript ID, the bench waits for a deletion request after success,
     failure or cancellation. Check the notes and errors for deletion failures.
   - Deepgram: nothing; every request carries `mip_opt_out=true`.
   - ElevenLabs: each adapter starts with `enable_logging=false` (Zero Retention).
     Only an explicit `zero_retention_not_allowed` refusal triggers a retry with logging on.
     After a successful retry that adapter keeps logging on for later clips and reports it
     in the notes column. Delete the history in ElevenLabs afterwards if you like.
   - OpenAI and Soniox keep nothing from these calls by default. Fish, Cartesia, Inworld (below
     its Developer plan) and Speechify offer no setting.

4. **Run it** from the Morse checkout:

   ```bash
   just speech-bench --cloud
   ```

   It lists each provider with its estimated cost (or "skipped: no key"), the privacy notes for
   the accounts it found, and asks `Run it? [y/N]`. Nothing is sent before you type `y`. With
   every key the estimate is about $0.50 at list prices: 2 runs of the 65 clips (about 200 s of
   audio) per speech provider, and 2 runs of the 6 answers per voice. Free credit on most of
   these accounts covers it. It takes about 40 minutes with every provider, since the five streaming
   ones send audio in real time.

   To run fewer: `--speech openai,scribe-live` and `--voices fish,elevenlabs-flash` (or `none`).
   `--runs` and `--voice-runs` change the repeats; `--no-keychain` uses environment variables
   only; `--no-parakeet` skips the local baseline row.

5. **Paste back** the two tables it prints at the end (also saved as `summary.md`). Everything
   else stays on the Mac in `.build/speech-bench/cloud/<date and time>/`: `results.json` with
   every run and transcript, the voice audio by name, and `listen/` for the blind listen.

A provider whose first three clips (or answers) all fail is skipped for the rest of the run, so a
bad key or a retired model costs a few cents at most. Errors are printed with any key cut out.

For contributors: `cd Tools/speech-bench/CloudBench && swift test` runs every adapter against a
fake server on 127.0.0.1 (request shape, streaming, errors, and that no key is ever printed).
`SPEECH_BENCH_LOCAL_PORT=<port>` points the whole `--cloud` run at a local server instead of the
providers, for a rehearsal with fake keys. An empty or invalid port (outside 1–65535 or
not an integer) stops the run before key lookup. It was rehearsed against a fake OpenAI
route and a fake Fish route that speaks with `say`.

### What to check on the first run

These came from the docs but couldn't be confirmed without a key, and are the likeliest to need a
one-line fix:

- ElevenLabs: how its list fields go in a form and a query (the bench repeats `keyterms`), what
  a non-enterprise account gets for `enable_logging=false`, and that the Eldrin voice
  (`6WwXjDDEMyNmFG95zycZ`, George's replacement) works on the account's plan.
- AssemblyAI: the upload and poll paths of the batch API; the `Begin` message says which model
  the socket really ran, and the notes column shows it if it differs.
- Speechify's `geffen_32` and Cartesia's Skylar voices, Inworld's "Ashley".
- Short clips on Scribe v3 Live: its docs say processing starts after the first 2 s of audio,
  and many eval clips are about 3 s.

Not measured: OpenAI's own voices (shut down 2027-01-06) and OpenAI's Realtime committed-turn
path for `gpt-transcribe` (24 kHz audio only, and that endpoint keeps 30 days for abuse
monitoring).

## Sources

Every claim above links to its source in this doc or in the notes files. The main ones:
[Artificial Analysis STT](https://artificialanalysis.ai/speech-to-text/streaming),
[AA TTS arena](https://artificialanalysis.ai/text-to-speech/leaderboard),
[Open ASR Leaderboard](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard),
[Coval TTS latency](https://www.coval.ai/blog/tts-latency-benchmark-2026/),
[LiveKit STT](https://docs.livekit.io/agents/models/stt/) and [TTS](https://docs.livekit.io/agents/models/tts/),
[OpenAI deprecations](https://developers.openai.com/api/docs/deprecations),
[FluidAudio](https://github.com/FluidInference/FluidAudio),
[mlx-audio](https://github.com/Blaizzy/mlx-audio).
