# Cloud TTS for Morse's assistant, December 2026

Researched 2026-12-08. This refreshes `research_notes/Morse model providers at launch/tts.md` (2026-11-25) and `research/assistant/notes/speech-out.md` §2. Research only: no sign-ups, keys or paid calls. Every fact has a URL. "(unverified)" means it came from a third party, a search snippet or a reseller, not the vendor's own page. "Vendor" means the vendor measured it itself.

## 0. What changed since 2026-11-25

- **OpenAI is retiring its TTS models.** `tts-1`, `tts-1-hd` and every `gpt-4o-mini-tts` snapshot were deprecated on 2026-10-01 and shut down on **2027-01-06**. The replacement is `gpt-realtime-2.1-mini`, which runs only on the Realtime API (WebRTC, WebSocket or SIP) and is not served on `/v1/audio/speech`. — [OpenAI deprecations](https://developers.openai.com/api/docs/deprecations), [TTS guide](https://developers.openai.com/api/docs/guides/text-to-speech), [gpt-realtime-2.1-mini](https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini). **For Morse, an OpenAI-compatible TTS client can no longer assume OpenAI is behind it.**
- **Fish Audio S3 Pro** launched 2026-12-02: Elo 1334 (#4), $15 per million UTF-8 bytes, vendor TTFA of 80 ms (`latency:"low"`) or 102 ms (default) measured from US West. `s1` retires 2026-12-31. — [Fish S3 Pro blog](https://fish.audio/blog/fish-audio-s3-pro/), [Fish models](https://docs.fish.audio/developer-guide/models-pricing/models-overview)
- **Alibaba Qwen-Audio-3.1-TTS-Plus** is now #1 on the Artificial Analysis arena (1352). — [AA leaderboard](https://artificialanalysis.ai/text-to-speech/leaderboard)
- **Rime Arcana is gone from the cloud.** It retired 2026-08-15 and its requests are now served by Coda. Mist v1/v2 retired 2026-12-03. — [Rime changelog](https://docs.rime.ai/docs/changelog)
- **ElevenLabs "Default" voices expire 2026-12-31** and are being replaced by "Infinity" voices. Don't hard-code their voice IDs. — [ElevenLabs voices](https://elevenlabs.io/docs/overview/capabilities/voices)
- **Hume's shutdown is confirmed**: TTS and EVI access ended 2026-11-13 at 12:01 a.m. EST and account data is deleted. Sources are the changelog anchor `dev.hume.ai/voice/changelog#tts-evi-sunset-10-2-2026` as cited by [Fish](https://fish.audio/hume-tts-alternative) and [Stork](https://www.stork.ai/blog/hume-ai-alternatives-2026). Hume's own [TTS overview page](https://dev.hume.ai/docs/text-to-speech-tts/overview) still shows no notice, so the changelog itself is (unverified, not fetched).

## 1. Comparison table

TTFA = time to first audio. Independent TTFA comes from the [Coval TTS benchmark, 30-day averages to 2026-10-28](https://www.coval.ai/blog/tts-latency-benchmark-2026/): workers in us-east-1, the clock stops at the first *audible* sample, network included. Coval numbers from before May/June 2026 are not comparable ([Coval method note](https://www.coval.ai/blog/time-to-first-audio-ttfa-benchmark/)). Fish's cross-provider run (US West, HTTP streaming, 60 requests, first audible sound, published 2026-12-02) is marked "Fish-run"; it is a competitor's test, so it isn't neutral. Elo and rank come from the [Artificial Analysis Speech Arena, fetched 2026-12-08](https://artificialanalysis.ai/text-to-speech/leaderboard) (109 models). Arena $ is AA's own figure; official $ is linked in §2.

| Provider / model | TTFA claim (vendor) | Independent TTFA | AA Elo (rank), 2026-12-08 | Stream in / out | Word timing in stream | $ / 1M chars (official) | Cloning | Retention / ZDR | OpenAI `/v1/audio/speech` |
|---|---|---|---|---|---|---|---|---|---|
| **ElevenLabs Eleven v4 Turbo** | ~100 ms inference; ~150 ms request→speech, network removed | Coval 194 ms; Fish-run 275 ms | 1343 (#2) | WS text-in (Text-to-Dialogue WS only), audio out | Yes, `sync_alignment` | $40 | Instant + Professional (voice-captcha) | Trains by default, opt-out; ZRM enterprise only | No (own shape) |
| ElevenLabs Flash v2.5 | ~100 ms | Coval 198 ms; Fish-run 252 ms | 1074 (#63) | TTS WS text-in, multi-context | Yes, per character | $40 (AA lists $50) | same | same | No |
| ElevenLabs v4 / v3 / Multilingual v2 | not stated | Fish-run v4 679 ms; Vapi v3 758 ms (unverified method) | 1338 (#3) / 1194 (#24) / 1090 (#56) | v4/v3 TTD WS; v2 TTS WS | Yes | $80 / $80 / $80 | same | same | No |
| **Fish Audio S3 Pro** | 40–60 ms inference; 80–102 ms US West | None yet (S2.1 Pro: Coval 359 ms, Vapi 141 ms) | 1334 (#4) | WS text-in (MessagePack), HTTP stream | Yes: word segments on HTTP SSE `/v1/tts/stream/with-timestamp`; character timings on its ElevenLabs-compatible route | $15 per 1M **UTF-8 bytes** | Instant (zero-shot) | Vague policy; ZDR enterprise only | **Yes** (`/compat/v1/audio/speech`, no timestamps) |
| **Inworld TTS-2 / TTS-2 Flash** | Flash <25 ms P99 server; TTS-2 <100 ms | Coval: Flash 81 ms, TTS-2 166 ms | 1273 (#11) / 1215 (#20) | WS + HTTP stream | Yes: word (+phonemes, visemes) or character | TTS-2 $25→$12.50; Flash $15→$7 by plan | Yes (instant; pro on higher tiers) | **ZDR self-serve from the Developer plan ($300/mo)** | No |
| **Cartesia Sonic 3.6** | sub-90 ms | Coval 292 ms; Fish-run 235 ms | 1294 (#7) | WS text-in with **continuations**, cancel by context | Yes: words + phonemes | 1 credit/char; overage $38–65 | Instant (Pro+), Professional (Startup+) | Trains unless you opt out; ZDR enterprise | No (unverified) |
| Speechify Simba 3.5 | none for 3.5 (3.2 ~430 ms per vendor) | Coval Simba 3.2 122 ms, 3.0 111 ms | 1295 (#6) | WS takes text pieces but **speaks whole sentences** | Yes, `speech_marks=true` | $15 / $12 / $10 by plan (from 2026-11-22) | Yes, with a recorded consent challenge | not researched | No (via OpenRouter only) |
| Google Gemini 3.8 Flash TTS / Flash-Lite | none | none | 1284 (#8) / 1269 (#12) | `stream:true` → PCM out; text in must be complete (unverified) | Not documented | Token-priced; doubles 2027-01-01 (AA: $16.49 / $11.03) | Voice replication (custom voices) | Paid tier not used for training; logs 55 days by default | No (unverified) |
| Google Chirp 3 HD | none | Coval 588 ms | 1062 (#68) | gRPC bidirectional text-in (Chirp 3 HD only) | SSML marks only, probably not on Chirp 3 HD (unverified) | $30 (AA) | Instant Custom Voice (unverified) | unverified | No |
| Deepgram Flux TTS / Aura-2 | Flux "as low as 80 ms", <200 ms | Coval Flux 203 ms, Aura-2 300 ms | 1050 (#75) / not ranked | WS `/v2/speak`, flush/interrupt | No (not documented) | $45 / $30 | Not documented | `mip_opt_out=true` per request | No (unverified) |
| Rime Coda v2 / Mist v3 | Mist v3 37 ms P50 | Coval Coda 339 ms, Mist v3 319 ms | 1122 (#44) / Mist v3 not ranked | HTTP + WS | Coda: word timestamps on JSON WS | ~$50 / ~$30 (billed per minute, ~1K chars/min) | Enterprise only | not stated | No |
| Azure Neural / HD 2.5 | none | none | 1033 (#84) / 1155 (#34) | SDK input text streaming (WS) | WordBoundary + visemes; HD support conflicting | AA: $15 / $22 | Custom/Personal Voice with recorded consent | **No storage of real-time text or audio** | Separate Azure OpenAI deployment (not checked) |
| Amazon Polly Generative | none | none | 1062 (#69) | Bidirectional HTTP/2 `StartSpeechSynthesisStream` | **No** on the stream; speech marks only on `SynthesizeSpeech` | $30 (Neural $16) | Cloned voices billed at Generative rate | not researched | No |
| MiniMax Speech 2.8 Turbo / HD | none official | Vapi 325 ms (2.8, method unknown) | 1150 (#37) / 1172 (#31) | WS (incl. bidirectional) | Subtitles: sentence, word, `word_streaming` | $60 / $100 | Rapid clone ~$1.50/voice (unverified) | not researched | No |
| Smallest.ai Lightning v3.1 Pro | ~200 ms same-region | Coval 393 ms; Vapi 420 ms | 1279 (#10) | HTTP, SSE, WS | Only a few voices | ~$19.50 | Yes | "Synthesized audio not retained" | No |
| Murf Falcon 2 / 2.1 | <100 ms; 55 ms inference | Coval Falcon 2 200 ms | 1158 (#33) / 1152 (#36) | HTTP stream + WS | Yes, `add_word_timestamps` on WS (not CJK) | $10 (1¢/1K chars per docs) | separate pages, not checked | not stated | No |
| AssemblyAI TTS-1 | none | Coval 232 ms | 1207 (#22) | WS + HTTP | Native route only | $15 (AA) | Yes | not researched | **Yes** (`tts.us.assemblyai.com/v1/openai`, no word timings) |
| Mistral Voxtral TTS | ~90 ms model; ~0.7–0.8 s end-to-end PCM | none | Voxtral 3: 1210 (#21); 26-03: 1096 (#53) | Event stream out; complete text in | Not documented | $16 | Zero-shot `ref_audio` 3–25 s | not researched | Near: `/v1/audio/speech` but `voice_id` and base64 JSON |
| xAI / "SpaceXAI" Grok TTS | none | Coval 345 ms | 1161 (#32) | WS on `/v1/tts`, text deltas in | not found | $15 | custom `voice_id` | not researched | via Oracle OCI only (unverified) |
| Qwen-Audio-3.1-TTS-Plus | none | none (Qwen3 TTS Flash Realtime: Coval 729 ms) | **1352 (#1)** | SSE on sibling Flash model (unverified) | not found | AA $27.59; resellers conflict | not researched | not researched | via OpenRouter |
| StepFun StepAudio 3 TTS | none | none | 1307 (#5) | HTTP + WS (unverified) | not found | AA $14; other sources conflict | ~$1.50/voice (unverified) | not researched | No |
| Neuphonic | 83 ms median, London (vendor) | none | 942 (#96) | — | — | AA $20.79 | — | — | — |
| Resemble Chatterbox HD | 200 ms TTFS via WS (vendor) | none | 1111 (#46) | WS (Business plan+) | — | AA $40 | yes | — | — |
| ~~OpenAI gpt-4o-mini-tts / tts-1~~ | none | none | tts-1 1088 (#57), tts-1-hd 1108 (#48); mini-tts not listed | HTTP chunked out only | **No** | tts-1 $15; mini-tts $12/M audio tokens | Custom voices need consent + approval | No training by default; ZDR on approval | Native, but **shut down 2027-01-06** |
| ~~Hume Octave 2~~ | — | — | 1058 (#71) | — | — | — | — | data deleted | **Shut down 2026-11-13** |
| ~~PlayHT~~, ~~LMNT~~ | — | — | — | — | — | — | — | — | **Shut down** (see §3) |

## 2. Per-provider notes

### ElevenLabs
- **Models.** Current: `eleven_v4` (no stated latency, 90+ languages, 100K chars/request), `eleven_v4_turbo` (~100 ms), `eleven_v3`, `eleven_v3_conversational` (~165 ms), `eleven_multilingual_v2` (29 languages), `eleven_flash_v2_5` (~100 ms, 32 languages, normalization off by default) and `eleven_flash_v2` (English). `eleven_turbo_v2_5` and `eleven_turbo_v2` are deprecated in favor of Flash. — [Models](https://elevenlabs.io/docs/overview/models)
- **Latency.** The v4 launch post (2026-09-28) claims v4 Turbo has ~100 ms median inference and ~150 ms request→audible speech over WebSocket, with network removed. — [v4 blog](https://elevenlabs.io/blog/eleven-v4). Independent: Coval 194 ms (v4 Turbo) and 198 ms (Flash v2.5). — [Coval](https://www.coval.ai/blog/tts-latency-benchmark-2026/)
- **Transport split, which matters for Morse.**
  - The TTS WebSocket (`/v1/text-to-speech/{voice}/stream-input` and the multi-context variant) serves Flash, Multilingual v2 and other non-v3 models. **It excludes v3 and v4.**
  - v4 and v4 Turbo run on the **Text-to-Dialogue WebSocket**. v4 Turbo allows one voice per connection. It waits for ~40 characters and 8 words unless you flush, and it times out after 20 s idle unless you send `keep_alive`.
  - TTD multi-context covers v3 only.
  - Both sockets offer `sync_alignment`. — [TTS vs TTD WebSockets](https://elevenlabs.io/docs/eleven-api/guides/how-to/websockets/tts-vs-ttd-websockets)
- **Timestamps.** `alignment` and `normalizedAlignment` carry `chars`, `charStartTimesMs` and `charDurationsMs`, relative to each chunk. `chunk_length_schedule` defaults to [120,160,250,290]; `flush` forces out the buffered text. — [WS ref](https://elevenlabs.io/docs/api-reference/text-to-speech/v-1-text-to-speech-voice-id-stream-input)
- **Price.** v4 Turbo, v3 Conversational and Flash: $0.04 per 1K chars. v4, v3 and Multilingual v2: $0.08 per 1K. Free tier: 10K chars, and Voice Library voices aren't available over the API on Free. — [API pricing](https://elevenlabs.io/pricing/api)
- **Voices and cloning.** The Voice Library has >10,000 community voices. Instant clones need <2 min of audio. Professional clones need the Creator plan or above and pass a voice-captcha to prove the voice is yours. Default voices expire 2026-12-31. — [Voices](https://elevenlabs.io/docs/overview/capabilities/voices)
- **Retention.**
  - Zero Retention Mode is enterprise-only: `enable_logging=false` on TTS endpoints and the WS. Without it, history is kept, and deleted items stay in backups up to 30 days. — [ZRM](https://elevenlabs.io/docs/eleven-api/resources/zero-retention-mode)
  - Training on content is the default, with an opt-out in account settings that applies only going forward. — [ElevenLabs terms](https://elevenlabs.io/terms), [ConductAtlas summary (unverified)](https://conductatlas.com/platform/elevenlabs/elevenlabs-terms-of-service-non-eea/provision/CA-P-062506/user-may-opt-out-of-content-used-for-training/)
- **OpenAI compatibility.** None. ElevenLabs' own migration guide says it uses a different request shape, auth header and voice IDs. — [Migrate from OpenAI](https://elevenlabs.io/docs/eleven-api/guides/how-to/text-to-speech/migrate-from-openai)

### Fish Audio (another session is integrating it now)
- **S3 Pro** (2026-12-02), model ID `s3-pro`.
  - Vendor TTFA: ~40 ms (`low`) or ~60 ms (`balanced`) at the inference service; 80 ms or 102 ms from US West over the public internet. Fish's same-method run: Cartesia Sonic 3.6 235 ms, EL Flash v2.5 252 ms, EL v4 Turbo 275 ms, S2.1 Pro 169 ms.
  - Claims AA Elo 1342 after 1,000+ votes, tied #1–4, and #1 on AA Pronunciation Robustness at 95.8%.
  - 68 languages. `s3-pro-free` is free until 2026-12-31, without TTFA, DPA or ZDR guarantees. — [S3 Pro blog](https://fish.audio/blog/fish-audio-s3-pro/)
  - Today's arena shows 1334 (#4). — [AA](https://artificialanalysis.ai/text-to-speech/leaderboard)
- **Price.** $15 per million **UTF-8 bytes**, so non-Latin text costs more per character. ZDR and a DPA need an enterprise agreement. `s1` retires 2026-12-31 and gets served by S3 Pro. — [Models](https://docs.fish.audio/developer-guide/models-pricing/models-overview)
- **Streaming.** The WebSocket takes text through `TextEvent` messages after a `StartEvent`, with `flush` (very short text may sound worse) and MessagePack framing. — [WS ref](https://docs.fish.audio/api-reference/endpoint/websocket/tts-live)
- **Timestamps.** `POST /v1/tts/stream/with-timestamp` (SSE) returns word `segments{text,start,end}` as cumulative snapshots per `chunk_seq`, plus `chunk_audio_offset_sec`. — [Timestamps endpoint](https://docs.fish.audio/api-reference/endpoint/openapi-v1/text-to-speech-stream-with-timestamps.md). Whether the WS sends timestamp events is not documented.
- **OpenAI-compatible route.** `POST https://api.fish.audio/compat/v1/audio/speech` (also `/api/v1` and `/openai/v1`).
  - `voice` must be a Fish voice ID; `nova` and similar names return 400.
  - Defaults to `latency:"low"`; audio stream only; mp3/wav/pcm/opus.
  - **No timestamps on this route.** Character timestamps exist only on Fish's ElevenLabs-compatible protocol.
  - `instructions` is refused. — [Compat capabilities](https://docs.fish.audio/developer-guide/compat/capabilities.md)
- **Voices and consent.**
  - About 2M community voices (unverified: [Unite.AI via search](https://www.unite.ai/), [usecarly](https://www.usecarly.com/blog/fish-audio/)).
  - Creators have alleged their voices were uploaded without consent ([TechTimes, 2026-07-29](https://www.techtimes.com/articles/322100/20260729/fish-audio-raised-52m-seed-voice-cloning-tech-that-can-outlive-any-takedown.htm), opinion piece).
  - The privacy policy (effective 2024-08-28) sets no retention periods and has no training opt-out. Content is kept "as long as we need it". — [Fish privacy](https://fish.audio/privacy/)
- **Stability.** Raised a $52M seed per [TechTimes (unverified)](https://www.techtimes.com/articles/322100/20260729/fish-audio-raised-52m-seed-voice-cloning-tech-that-can-outlive-any-takedown.htm).

### Inworld
- **Pricing per 1M chars.** On-Demand: TTS-2 $25, Flash $15. Creator ($25/mo): $20 / $10. Builder: $17.50 / $9. Developer ($300/mo): $15 / $8. Growth: $12.50 / $7. Enterprise: ≤$5. **ZDR starts at the Developer plan.** — [Inworld pricing](https://inworld.ai/pricing)
- **ZDR scope.** Input text is redacted from logs and processed in memory. It is a workspace setting turned on by Inworld engineering. — [Inworld ZDR](https://docs.inworld.ai/tts/resources/zero-data-retention)
- **Timestamps.**
  - `timestampType: WORD` gives words with phonemes and visemes; `CHARACTER` gives characters. Works for `inworld-tts-2` and `-flash`.
  - With HTTP streaming, `SYNC` adds slight first-chunk delay and `ASYNC` sends timestamps after the audio.
  - The page doesn't say whether WS carries timestamps. — [Timestamps](https://docs.inworld.ai/tts/capabilities/timestamps)
- **Latency.** Coval: Flash 81 ms, TTS-2 166 ms. — [Coval](https://www.coval.ai/blog/tts-latency-benchmark-2026/). Vendor: <100 ms P99 server TTFB for TTS-2 and <25 ms for Flash (unverified, [Inworld comparison via search](https://inworld.ai/resources/tts-2-vs-tts-2-flash)).
- **API shape.** Not OpenAI-compatible: REST `api.inworld.ai/tts/v1/voice[:stream]`, Basic auth, `voiceId`/`modelId`, base64 `audioContent`, NDJSON stream. — [Inworld drop-in page](https://inworld.ai/resources/tts-openai-sdk-drop-in-replacement)

### Cartesia
- **Sonic 3.6.** GA 2026-08-27 (pin `sonic-3.6-2026-08-27`); vendor claims sub-90 ms and 44 languages. — [Changelog via search](https://docs.cartesia.ai/changelog/2026), [MarkTechPost (unverified)](https://www.marktechpost.com/2026/08/18/cartesia-ships-sonic-3-6-a-streaming-tts-model-that-now-leads-both-artificial-analysis-speech-arenas/)
- **WebSocket.**
  - Models: `sonic-3.6`, `3.5`, `3`, `-latest`. Output is raw PCM (f32/s16/mulaw/alaw, 8–48 kHz).
  - `context_id` is required; `continue` is true on every chunk except the last; `cancel` stops a context.
  - `add_timestamps` gives words, `add_phoneme_timestamps` gives phonemes, both in seconds.
  - `max_buffer_delay_ms` defaults to 3000 ms. — [WS ref](https://docs.cartesia.ai/api-reference/tts/websocket)
- **Continuations.** They "maintain the prosody of the previous generation across chunks". Pieces must join into a valid transcript, leading spaces included. Chunks without sentence-ending punctuation can wait up to the buffer delay (3 s by default). SSE does not support continuations. — [Continuations](https://docs.cartesia.ai/build-with-cartesia/capability-guides/stream-inputs-using-continuations.md)
- **Pricing.** Free 20K credits; Pro $5 for 100K; Startup $49 for 1.25M; Scale $299 for 8M. TTS costs 1 credit per character. Overage per 1M credits: $65 / $45 / $38. TTS concurrency: 2 / 3 / 5 / 15. Instant cloning from Pro; Professional clones from Startup. — [Cartesia pricing](https://cartesia.ai/pricing)
- **Data.** The privacy policy (revised 2026-11-15) allows training on inputs, with a forward-only opt-out form (unverified, from a search snippet of [Cartesia privacy](https://cartesia.ai/legal/privacy)). ZDR is enterprise-only. — [Cartesia ZDR](https://docs.cartesia.ai/enterprise/zero-data-retention)

### OpenAI
- Deprecated 2026-10-01; shutdown 2027-01-06; replaced by `gpt-realtime-2.1-mini` (Realtime only). — [Deprecations](https://developers.openai.com/api/docs/deprecations)
- `gpt-4o-mini-tts`: $0.60 per 1M text tokens + $12 per 1M audio tokens; only `/v1/audio/speech`. — [Model page](https://developers.openai.com/api/docs/models/gpt-4o-mini-tts)
- `gpt-realtime-2.1-mini`: $0.60 text in + $20 per 1M audio tokens; not on `/v1/audio/speech`. — [Model page](https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini)
- 13 voices (marin and cedar are best); custom voices need a consent recording and approval; pcm is 24 kHz s16le; streaming is chunked transfer; no timestamps. — [TTS guide](https://developers.openai.com/api/docs/guides/text-to-speech)
- API data isn't used for training by default; ZDR is on approval. — [Your data](https://developers.openai.com/api/docs/guides/your-data) (from the 2026-11-25 notes)

### Google
- **Gemini TTS models:** `gemini-3.8-flash-tts` (130+ languages), `gemini-3.8-flash-lite-tts` (100+), `gemini-3.1-flash-tts-preview`, 2.5 Pro Preview TTS. `stream:true` returns 24 kHz s16le PCM. 30 prebuilt voices plus "hundreds" in an extended library. Custom voices have a 1-year TTL. Input is text only. No timestamps are documented. — [Speech generation](https://aistudio.google.com/docs/speech-generation)
- **Price.** 3.8 Flash TTS: $0.50 text / $9 audio per 1M tokens through 2026-12-31, then $1 / $18 from 2027-01-01. Flash-Lite output: $6, then $12. Audio is 25 tokens per second. (Unverified: search snippets of [Cloud TTS pricing](https://cloud.google.com/text-to-speech/pricing); the page didn't render when fetched.) At $18 that is ~$0.027 per audio minute (my arithmetic).
- **Data.** On paid use, prompts aren't used to improve products, and logs expire after 55 days by default. On free/unpaid use outside the EEA, UK and Switzerland, content may be used. — [Logs policy](https://ai.google.dev/gemini-api/docs/logs-policy), [Terms archive 2025-09](https://ai.google.dev/gemini-api/terms-archive/terms_09_25_25)
- **Cloud TTS streaming.** Bidirectional `StreamingSynthesize` (config first, then text) works **only with Chirp 3 HD voices**. Output: PCM, OGG_OPUS, MULAW or ALAW. — [Bidirectional streaming](https://docs.cloud.google.com/text-to-speech/docs/create-audio-text-streaming), [Chirp 3 HD](https://docs.cloud.google.com/text-to-speech/docs/chirp3-hd). Coval: Chirp 3 HD 588 ms.

### Deepgram
- **Flux TTS** went GA 2026-08-12 on `/v2/speak`. Streaming WS returns raw linear16/mulaw/alaw. Sessions last up to 1 h, with a 60 s inactivity timeout. 36 English voices. Vendor claims <200 ms and "as low as 80 ms". — [Changelog](https://developers.deepgram.com/changelog/2026/8/12), [Launch post](https://deepgram.com/blog/introducing-flux-tts-conversation-native-text-to-speech-for-real-time-voice-agents)
- **Features.** Prosody persists across turns, with no control over it. `Flush` ends a turn; `Interrupt` cancels. Timestamps and cloning aren't covered. — [Feature overview](https://developers.deepgram.com/docs/flux-tts/feature-overview)
- **Price** per 1K chars, PAYG / Growth: Flux $0.045 / $0.0405, Aura-2 $0.030 / $0.027, Aura-1 $0.015. — [Pricing](https://www.deepgram.com/pricing)
- **Data.** `mip_opt_out=true` per request; opted-out data is kept only as long as processing needs. The default enrolment is disputed. — [MIP docs](https://developers.deepgram.com/docs/the-deepgram-model-improvement-partnership-program)

### Rime
- **Models.** Coda (May 2026): 10 languages, 313 voices, word timestamps. Mist v3 (March 2026): 4 languages, 78 voices, ~37 ms P50 vendor. Both stream over HTTP and WS. — [Models](https://docs.rime.ai/api-reference/models)
- **History.** Arcana retired 2026-08-15, now served by Coda. Coda added JSON WS word timestamps on 2026-05-19. — [Changelog](https://docs.rime.ai/docs/changelog)
- **Price per minute** (~1K chars/min). Flex: Mist v3 $0.030, Coda v2 $0.050. Scale ($100/mo): $0.024 / $0.040. Free: $50/month of usage. Cloning is Enterprise-only. — [Rime pricing](https://rime.ai/pricing)

### Azure
- **Retention.** For real-time synthesis, Microsoft "doesn't retain or store the text" and doesn't store the output audio (page updated 2026-11-24). This is the clearest default no-retention policy of any provider here. Custom and Personal Voice need a recorded consent statement from the talent and a speaker-verification check. — [Azure TTS data privacy](https://learn.microsoft.com/en-us/legal/cognitive-services/speech-service/text-to-speech/data-privacy-security)
- **Timing events.** WordBoundary carries `AudioOffset`, `Duration`, `Text`, `TextOffset` and `BoundaryType`; there are viseme events too. Events are SDK-only; REST is plain SSML→audio. — [How to synthesize](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/how-to-speech-synthesis)
- **HD voices.** Whether HD voices fire WordBoundary is contradictory: the older HD page says no, while Dragon HD Omni says yes. Input text streaming exists in the SDK, with a known issue: it returns 503 if no text arrives for ~30 s. — [HD voices](https://learn.microsoft.com/azure/ai-services/speech-service/high-definition-voices), [Known issues](https://docs.azure.cn/en-us/ai-services/speech-service/known-issues)
- **Prices.** The official page shows masked prices when fetched. AA lists Neural $15 and HD 2.5 $22.

### Amazon Polly
- **Price per 1M chars.** Standard $4, Neural $16, Long-Form $100, Generative $30. Generative is listed as "speech only", i.e. no speech-marks pricing. Cloned voices are billed at the Generative rate. — [Polly pricing](https://aws.amazon.com/polly/pricing/)
- **Streaming.** `StartSpeechSynthesisStream` is bidirectional over HTTP/2, generative engine only, and **does not support speech marks**. It needs SigV4 and AWS SDKs; there is no Swift SDK on its list. — [API ref](https://docs.aws.amazon.com/polly/latest/dg/API_StartSpeechSynthesisStream.html)

### Speechify
- **Simba 3.5.** Recommended model since 2026-10-18. Price per 1M chars from 2026-11-22: $15 Free/Starter, $12 Pro, $10 Scale.
- **Endpoints.** `/v1/audio/stream`, `/v1/audio/stream/with-timestamps`, and WS `/v1/audio/stream/ws`. The WS speaks each sentence once it is complete, and each segment is billed as one request. A session holds one request at a time, ends after 60 s idle, and stops accepting text after 5 min. `speech_marks=true` gives word timestamps.
- **Cloning** requires a recorded consent challenge (`/v1/voices/consent-challenges`) and is blocked in some regions. 48 languages for clones. — [Speechify changelog](https://docs.speechify.ai/tts/changelog)

### Others
- **MiniMax.** speech-2.8-hd $100/M, turbo $60/M (unverified, [MiniMax PAYG via search](https://platform.minimax.io/docs/guides/pricing-payg)). Synchronous WS at `wss://api.minimax.io/ws/v1/t2a_v2` plus a bidirectional WS reference. Subtitles at sentence, word or `word_streaming` granularity. — [WS guide](https://platform.minimax.io/docs/guides/speech-t2a-websocket)
- **Smallest.ai Lightning v3.1 Pro.**
  - Transports: HTTP, SSE and WS `wss://api.smallest.ai/waves/v1/tts/live`. Max chunk 250 chars. 31 languages. 511 Pro voices.
  - Word timestamps only for a few voices. "Synthesized audio is not retained". ~200 ms TTFB when the client is in the same AWS region. — [Model card](https://docs.smallest.ai/waves/model-cards/text-to-speech/lightning-v-3-1-pro)
  - Independent: Vapi 420 ms ([Vapi](https://humannessindex.vapi.ai/models/smallestai-lightning-v31)), Coval 393 ms.
- **Murf Falcon 2.1.** 1¢ per 1K chars, ~100 ms TTFA claim, 150+ voices, stream endpoint and WS. — [Falcon docs](https://murf.ai/api/docs/text-to-speech-models/falcon-2). Word timestamps on the WS via `add_word_timestamps` (not CJK) (unverified, [changelog via search](https://murf.ai/api/docs/changelog)). Coval Falcon 2: 200 ms.
- **AssemblyAI TTS-1.** OpenAI-compatible route `https://tts.us.assemblyai.com/v1/openai` (EU host too). Model `assemblyai-tts-1-1` (25 languages). OpenAI voice names map to a default voice. pcm/wav/mp3/mulaw/alaw. Optional SSE. No word timings on this route; the native route has them. Use pcm, because MP3 adds ~46 ms. — [AssemblyAI OpenAI compat](https://www.assemblyai.com/docs/tts/openai-compatibility)
- **Mistral Voxtral TTS.** `POST /v1/audio/speech` with `model`, `input`, `voice_id`/`ref_audio`, `response_format` and `stream`. Returns base64 events, so it is close to OpenAI's shape but not the same. ~0.7 s to first PCM audio. — [Mistral speech](https://docs.mistral.ai/studio-api/audio/text_to_speech/speech). $16/M (unverified, search).
- **xAI Grok TTS.** $15/M on `/v1/tts`; WS by upgrading the same path, with text deltas in. — [xAI voice docs via search](https://docs.x.ai/developers/model-capabilities/audio/voice) (unverified)
- **Qwen-Audio-3.1-TTS-Plus and StepAudio 3.** Top-5 Elo, but pricing, streaming and latency for these two are unclear or only from resellers. Treat as (unverified). — [OpenRouter Qwen](https://openrouter.ai/zh-CN/qwen/qwen-audio-3.1-tts-plus), [Runtimewire StepAudio 3](https://runtimewire.com/article/stepfun-stepaudio-3-five-audio-models)
- **Neuphonic, Resemble.** Low Elo (942) or mid (1111); only vendor latency figures. AA prices $20.79 and $40.

## 3. Business stability, 2025–2026

| Event | Date | Source |
|---|---|---|
| Meta acquires PlayAI/PlayHT; public API reportedly stops 2025-07-26; service shut by 2025-12-31; domain dead by 2026-01-06 | Jul–Dec 2025 | [Yahoo Finance](https://finance.yahoo.com/news/meta-strengthens-portfolio-playai-acquisition-091648759.html); shutdown dates (unverified) [Murf](https://murf.ai/blog/play-ai-transition-guide), [Stork](https://www.stork.ai/blog/playht-alternatives-2026) |
| Groq retires `playai-tts`, moves to Canopy Orpheus | 2025-12-31 | [Groq community](https://community.groq.com/t/playai-service-ending-what-happens-to-the-dialog-tts-model-and-gorq/664) |
| LMNT shuts down (between Wayback snapshots of 2026-08-03 and 2026-09-01) | Aug 2026 (unverified) | [usagepricing](https://www.usagepricing.com/blueprint/activity/lmnt-2026-09-01-deprecation), [Stork](https://www.stork.ai/blog/playht-alternatives-2026) |
| Hume ends Octave TTS and EVI; data deleted; company keeps an audio-analysis API | 2026-11-13 | see §0 |
| Rime retires Arcana from the cloud, then Mist v1/v2 | 2026-08-15, 2026-12-03 | [Rime changelog](https://docs.rime.ai/docs/changelog) |
| OpenAI retires all `/v1/audio/speech` models | 2027-01-06 | [Deprecations](https://developers.openai.com/api/docs/deprecations) |
| ElevenLabs Default voices expire | 2026-12-31 | [Voices](https://elevenlabs.io/docs/overview/capabilities/voices) |
| Fish `s1` retires and is served by S3 Pro | 2026-12-31 | [Fish models](https://docs.fish.audio/developer-guide/models-pricing/models-overview) |
| Gemini 3.8 TTS token prices double | 2027-01-01 | Cloud TTS pricing (unverified, search snippet) |

**Inference:** four of the providers on the brief died within 18 months (PlayHT, LMNT, Hume, and OpenAI's TTS line), and model or voice IDs churn every quarter. Morse should store the provider and voice as data, not code, and treat voice IDs as perishable.

## 4. Fit for sentence-by-sentence streaming

Morse sends one sentence at a time as the LLM streams.

- **Best fit, keeps prosody across sentences:** Cartesia continuations (one `context_id`, `continue:true`), documented to keep prosody. — [Continuations](https://docs.cartesia.ai/build-with-cartesia/capability-guides/stream-inputs-using-continuations.md)
- **ElevenLabs:** the TTS WS with `flush` per sentence keeps one connection and voice. For v4 Turbo, use the TTD WS: ~40 chars / 8 words buffer, flush to force. Neither page documents how prosody carries across flushes. — [TTS vs TTD](https://elevenlabs.io/docs/eleven-api/guides/how-to/websockets/tts-vs-ttd-websockets)
- **Deepgram Flux:** says prosody persists across turns. — [Flux features](https://developers.deepgram.com/docs/flux-tts/feature-overview)
- **Speechify:** the WS already splits on sentences server-side, so it fits Morse's model directly; each sentence is billed as its own request. — [Speechify changelog](https://docs.speechify.ai/tts/changelog)
- **One-request-per-sentence over HTTP** (OpenAI-compat routes for Fish and AssemblyAI, Mistral, Gemini): simplest to build, but each sentence pays connection setup and is synthesized without the previous one as context. AssemblyAI recommends keep-alive and pre-warming. — [AssemblyAI](https://www.assemblyai.com/docs/tts/openai-compatibility). Whether cross-sentence prosody suffers is not measured; it needs a listening test.
- **Cartesia caveat:** sentences without `.?!` can sit in the buffer for up to 3 s. Morse already splits on sentence ends, so this is low risk, but set `max_buffer_delay_ms` low.

## 5. Top 5 for Morse

The criteria, in order: TTFA with input streaming, word timing for marks, quality, cost under BYO key, privacy, and fit with an OpenAI-compatible client.

1. **ElevenLabs (Flash v2.5 on the TTS WS; v4 Turbo on the TTD WS).**
   - For: #2 Elo (v4 Turbo 1343); Coval 194–198 ms; per-character alignment in the stream; mature WS with flush and multi-context; the most likely second key a developer already has.
   - Against: $40/M; trains by default (opt-out); ZRM enterprise-only; v4 Turbo needs a different socket from Flash, and v4 can't use multi-context; Default voices die 2026-12-31.
2. **Fish Audio S3 Pro.**
   - For: #4 Elo (1334) at $15/M bytes, the best quality per dollar near the top. Its OpenAI-compatible route works with Morse's existing client today. Word timestamps on the SSE route; character timestamps on the ElevenLabs-compatible route, so Morse's ElevenLabs adapter could serve both. WS input streaming. Already being integrated.
   - Against: the TTFA numbers are the vendor's own (80–102 ms); the only independent figure is for the older S2.1 Pro (Coval 359 ms). The privacy policy is vague, ZDR is enterprise-only, the voice library has consent controversies, and non-ASCII text costs more because billing is per byte.
3. **Inworld TTS-2 / TTS-2 Flash.**
   - For: fastest independently measured (Flash 81 ms, TTS-2 166 ms on Coval); cheapest of the good ones ($7–25/M); word timestamps with **phonemes and visemes**, the richest data for marks; self-serve ZDR from $300/mo.
   - Against: Elo 1273 / 1215 (mid-pack); its own REST/NDJSON shape; timestamps on the WS aren't documented.
4. **Cartesia Sonic 3.6.**
   - For: Elo 1294; the only provider that documents prosody kept across streamed chunks (continuations); word and phoneme timestamps; per-context cancel for barge-in; raw PCM out.
   - Against: Coval 292 ms; $38–65/M via credits; trains on inputs unless you opt out; ZDR enterprise-only.
5. **Speechify Simba 3.5.**
   - For: Elo 1295 (#6) at $10–15/M; the WS speaks whole sentences, matching Morse's design; word speech marks; Coval 111–122 ms for Simba 3.0 and 3.2; consent-verified cloning.
   - Against: no TTFA measured for 3.5; each sentence is billed and moderated as its own request; data policy not researched; no OpenAI-compatible route.

**Close calls.**
- **Google Gemini 3.8 Flash TTS:** Elo 1284 and keys are common, but no timestamps, no measured TTFA, and prices double 2027-01-01.
- **Azure:** the only one that stores no text or audio by default, with WordBoundary and visemes, but Elo 1155 for HD, an SDK/SSML-centric API, and conflicting HD word-boundary support.
- **AssemblyAI TTS-1:** Elo 1207, Coval 232 ms, a drop-in OpenAI route at $15/M, but no timings on that route.
- **Not recommended:** OpenAI (shuts down 2027-01-06), Hume, PlayHT, LMNT (dead), Polly (Elo 1062, SigV4, no marks on the streaming API), and Qwen/StepFun (top Elo but unclear international API and latency).

**Design inference for Morse.** The "OpenAI-compatible TTS" preset will no longer point at OpenAI after 2027-01-06. Keep the shape for Fish's compat route, AssemblyAI and local servers. Add one WebSocket adapter that speaks ElevenLabs' protocol: it covers ElevenLabs itself and, per Fish's docs, Fish with character timestamps (unverified that Fish's EL-compatible route includes the WS). For marks on providers without timings, keep the estimation fallback from `speech-out.md` §5.

## 6. Gaps

- No neutral TTFA yet for Fish S3 Pro, Gemini 3.8 TTS, Azure HD, Polly Generative, Qwen 3.1 or Speechify Simba 3.5. Artificial Analysis measures TTFA daily (12 requests a day, 7-day average), but its pages didn't expose the numbers to the fetcher. — [AA TTS](https://artificialanalysis.ai/text-to-speech)
- TTS Arena V2 on Hugging Face didn't render its leaderboard when fetched. — [TTS Arena V2](https://huggingface.co/spaces/TTS-AGI/TTS-Arena-V2)
- The Coval live board (benchmarks.coval.ai/tts) didn't render; I used Coval's 2026-10-28 post instead.
- Not checked: whether Fish's WS emits timestamps; ElevenLabs TTD-WS prosody across flushes; Inworld WS timestamps; data policies for Speechify, MiniMax, AssemblyAI, Mistral and xAI.
- All latency figures are US-measured, from us-east-1 (Coval) and US West (Fish).
