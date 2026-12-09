# Cloud speech-to-text for Morse (bring your own key), refreshed 2026-12-08

Refreshes `research_notes/Morse model providers at launch/stt_cloud.md` (2026-11-25) and builds on
`docs/research/speech-providers.md` (Deepgram measured on Savi's Mac 2026-12-07: Nova-3 121 ms p50
release → text, Parakeet local 64 ms). All pages read 2026-12-08. Nothing signed up for, no paid
API called, no key used. **(unverified)** = not confirmed on an official or primary page.

Abbreviations. **AA** = Artificial Analysis. **AA-S** = AA streaming WER index; **TTF** = AA "time to
final transcript after speech end" (SileroVAD marks speech end, then a forced endpoint is sent where
the provider supports one, which is the same event as Morse's key release). **AA-B** = AA batch
(non-streaming) WER v2.2. **HF** = Hugging Face Open ASR Leaderboard, build "latest" (07-12-2026).
**VCB-EM** = VoiceCodeBench entity match on HF (higher is better). $/hr from AA's "$ per 1k min" is
÷16.67.

## What changed since 2026-11-25

- **AA streaming numbers are now extracted** (they were "client-rendered, couldn't read" last time).
  The page embeds them; 54 models. Table below.
  [AA streaming](https://artificialanalysis.ai/speech-to-text/streaming)
- **The HF Open ASR Leaderboard does list proprietary APIs**, with a toggle "Show proprietary (API)
  models", plus private test sets and a VoiceCodeBench column. But ElevenLabs, Deepgram, Speechmatics,
  Soniox, Google, Cartesia and Microsoft MAI are **not** on it. Pulled through the Space's Gradio API
  (`/_main_table_update`, version "latest", newest build 07-12-2026).
  [HF Space](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard),
  [about text / constants.py](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard/raw/main/constants.py)
- **VoiceCodeBench is Besimple AI's, not Cohere's.** It has 300 English workplace recordings
  (35–123 s) with 1,482 annotated entities (names, numbers, identifiers, commands). Entity match is
  judged by a pinned Qwen3.8-27B. Repeat runs vary by about 0.1–0.4 points. It is not in HF's
  default average. Cohere quotes it on its model cards.
  [constants.py](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard/raw/main/constants.py),
  [dataset](https://huggingface.co/datasets/besimple-ai/voice-code-bench)
- **OpenAI.** `gpt-transcribe` is now the only recommended model on `/v1/audio/transcriptions`.
  `whisper-1`, `gpt-4o-transcribe`, `gpt-4o-mini-transcribe` and `-diarize` **shut down 2027-02-26**.
  `gpt-transcribe` also runs inside a Realtime WebSocket session as "committed turns": stream while
  the key is held, `commit` on release.
  [STT guide](https://developers.openai.com/api/docs/guides/speech-to-text),
  [gpt-transcribe](https://developers.openai.com/api/docs/models/gpt-transcribe)
- **AssemblyAI** now has a **Dictation API**: one chunked HTTP POST that returns verbatim plus
  LLM-cleaned text, $0.62/hr. That is a direct analogue of Morse's whole pipeline. STT-3.7-Realtime
  replaces Universal-Streaming, which retires 2027-02-01.
  [models](https://www.assemblyai.com/llms/models.md),
  [Dictation blog](https://www.assemblyai.com/blog/dictation-api)
- **ElevenLabs.** Scribe v3 and v3 Live launched 2026-11-10.
  [blog](https://elevenlabs.io/blog/scribe-v3)
- **Microsoft.** MAI-Transcribe-2.5 (65 languages, keyword biasing up to 10,000 words) is on Azure
  Speech fast transcription.
  [Learn, updated 2026-12-03](https://learn.microsoft.com/en-au/Azure/ai-services/speech-service/mai-transcribe)
- **Deepgram.** Nova-3 language and model updates on 2026-11-16, 11-24 and 12-02. No new model
  family and no price change.
  [changelog](https://developers.deepgram.com/changelog)
- **Mistral.** `voxtral-mini-transcribe-realtime-2602` was deprecated 2026-10-31. Use Realtime 3,
  which is still a Public Preview.
  [realtime docs](https://docs.mistral.ai/studio/audio/speech-to-text/transcribe-in-realtime),
  [model page](https://docs.mistral.ai/models/voxtral-mini-transcribe-realtime-3-0.md)

## Comparison table

Latency in this table is AA's TTF, measured from AA's datacenter. Morse's home network adds about one
round trip on top. On Savi's Mac, Deepgram Nova-3 was 66 ms on AA but 121 ms p50 measured
(`docs/research/speech-providers.md`).

| Provider | Model (streaming / batch) | Streaming | Latency: AA TTF (vendor claim) | Independent WER (source) | Vocab boosting | Languages | $/hr stream / batch | Retention / ZDR | API shape, OpenAI-compatible? |
|---|---|---|---|---|---|---|---|---|---|
| ElevenLabs | Scribe v3 Live / Scribe v3 | WS, realtime-first; manual `commit` | **81 ms** (none given) | AA-S **2.86%**; AA-B v3 1.95%. Not on HF | RT: 100 terms / 1,000 chars, `update_keyterms` mid-session (v3 Live); keyterm library 10k terms; batch 1,000 × 50 chars; +$0.05/hr | 90+ | 0.22 / 0.20 | Retained by default. ZRM (`enable_logging=false`) is enterprise only | WS JSON (`xi-api-key` header) and REST multipart. Not OpenAI-compatible |
| AssemblyAI | STT-3.7-Realtime-Agent, STT-3.7-Realtime / STT-3.7; Dictation API | WS v3; `ForceEndpoint`. Dictation = chunked POST | **101 ms** Agent (vendor: final 86 ms after speech end) | AA-S Agent **3.22%**; AA-B 3.7 2.51%; HF U3.5 Pro 8.50, VCB-EM 86.5 | RT: 100 terms (50 chars each) + `prompt`, updatable mid-stream, included; async 1,000 terms +$0.05/hr; Dictation 100 terms / 8,000 chars | 32 | 0.30 RT, 0.45 Agent, **billed on socket-open time** / 0.21; Dictation 0.62 | Streaming, Sync and Dictation keep nothing if the account opts out of training (self-serve toggle, paid accounts only) | WS JSON; raw key in `Authorization`. Not OpenAI-compatible |
| Deepgram | Nova-3, Flux / Nova-3 | WS `/v1/listen`, `/v2/listen` (Flux); `Finalize` | 66 ms Nova-3, 42 ms Flux (Morse measured Nova-3 121 ms p50) | AA-S Nova-3 6.59%, Flux 5.91%; AA-B Nova-3 5.18%. Not on HF | `keyterm`, 500 tokens, `Configure` mid-stream; +$0.078/hr | Nova-3 multi 55 + many mono; Flux en / 10 | 0.29 Nova-3 (promo), 0.39 Flux / 0.26 | **Per-request `mip_opt_out=true`** keeps no audio or transcript | WS; `Token` header. Not OpenAI-compatible |
| Soniox | stt-rt-v6 / stt-async v6 | WS; `finalize` message | **80 ms** v6 (54 ms v5) | AA-S v6 4.57%; AA-B v5 4.0 (3.81%). Not on HF | `context`: terms, text, key-values; 8,000 tokens; billed as text tokens | 60+ | **0.12 / 0.10** | **Never trains on API data. Real-time not stored**; async auto-deleted after 30 days | WS; key in `Authorization` header (from 2027-01-15 the in-message key is refused). Not OpenAI-compatible |
| Microsoft | MAI-Transcribe-2-Streaming / MAI-Transcribe-2.5 (Azure Speech) | WS, preview | **128 ms** | AA-S **2.51%**; AA-B 2.5 1.95%; HF Azure Speech 09-2026 7.60, VCB-EM 87.79 | Batch 2.5: `phraseList` up to 10,000 words. Streaming: (unverified) | 60 stream / 65 batch | 0.54 (AA) / MAI 0.10 promo, fast transcription 0.36 | Azure policy (not read this pass) | Fast transcription = REST multipart. Streaming said to be an OpenAI-Realtime-compatible WS (unverified). Needs an Azure resource and region |
| OpenAI | gpt-live-transcribe; gpt-transcribe (also in committed-turn Realtime) | WS `?intent=transcription`; `input_audio_buffer.commit` | **812 ms** live (TTF), 256 ms first partial; gpt-transcribe committed: not measured | AA-S live 3.92%; AA-B gpt-transcribe 3.31%; **HF gpt-transcribe 7.41, VCB-EM 90.01** | `prompt` + `keywords` (one per line), `session.update` mid-session | Multilingual, count not published | 1.02 / 0.27 | No training by default. `/audio/transcriptions` keeps nothing; `/realtime` keeps 30 days (abuse monitoring). ZDR via sales | **Batch is the OpenAI `/v1/audio/transcriptions` (native)**; realtime WS. Bearer |
| Cartesia | Ink-2, Ink Preview | WS; `finalize` text frame | 136 ms Ink-2, 105 ms Ink Preview (external endpoints) | AA-S Ink-2 3.17%, Preview 3.11% | 100 keyterms / 1,200 chars, set at connect (Ink-2); mid-stream only on Ink Preview | Ink-2 English only (unverified on a primary page) | 0.61 (AA); vendor: 3 credits/s, "$0.40/hr on Scale" | ZDR enterprise only; training policy not found | WS. Not OpenAI-compatible |
| Mistral | Voxtral Mini Transcribe Realtime 3 / Mini 3, Small 3 | WS `/v1/audio/transcriptions/realtime`; `input_audio.end` | 755 ms at 480 ms delay; 1,119 ms at 960 ms (vendor: "sub-500ms") | AA-S 3.34–3.57%; AA-B Small 2.09%, Mini 2.22%; HF Small 7.91 / VCB-EM 89.47, Mini 8.54 / 89.61 | `context_bias`; 65,536-token window shared with the audio (unverified number) | 35–40+ RT / 50 batch | 0.48 / 0.21 Mini, 0.24 Small | ZDR on request (not Public Preview models); training opt-out in the admin console | REST `/v1/audio/transcriptions` close to OpenAI's shape (unverified as compatible) + WS. Bearer |
| Google | Gemini 3.5 Transcribe Live / Gemini 3.5 Transcribe; Chirp 3 | Live API WS; `activityEnd` (manual VAD) | 395 ms Gemini Live; 1,276 ms Chirp 3 | AA-S Gemini Live 4.00%, Chirp 3 4.80%; AA-B Gemini 3.5 2.60%, Chirp 3 4.32% | `customVocabulary` up to 1,000 terms (about 100 best) | 85+ (Gemini) | 0.54 / 0.30 Gemini; Chirp 0.96 | Paid tier not used for training; free tier is | Gemini WS (key as query parameter in the example). Not OpenAI-compatible |
| xAI | Grok Voice Transcribe 2.0 | WS (no protocol doc found) | 490 ms | AA-S 2.73%; AA-B 2.29% | not documented | 38+ (docs) / 25+ (launch) | 0.20 / 0.10 | ZDR mentioned, scope unclear | REST `POST /v1/stt` multipart. Not OpenAI path |
| Groq | whisper-large-v3-turbo, -v3 | **batch only** | none (vendor 216× / 189× speed) | AA-B turbo 4.62%, v3 4.49%; HF whisper-turbo (open weights) 9.55, VCB-EM 85.76 | `prompt` 224 tokens | ~99 | — / 0.04 turbo, 0.111 v3; **10 s minimum billed** | Not stored by default; self-serve ZDR toggle; training not stated | **OpenAI-compatible** `api.groq.com/openai/v1/audio/transcriptions` |
| Speechmatics | Linden 1 (RT agent), Melia 1 / Melia 1 | WS; `ForceEndOfUtterance` (not listed for Linden 1) | 157 ms Linden 1 (vendor <350 ms) | AA-S Linden 4.42%; AA-B Melia 4.87% | `additional_vocab` ≤ 20,000 items; Linden 1 support conflicting | 55+ | 0.30 Linden (promo) / 0.24 Melia | RT never stored; batch 7 days. Training opt-in (33% off) | WS JSON. Not OpenAI-compatible |
| Gladia | Solaria-1 (live) / Solaria-3 (async) | POST `/v2/live`, then WS; `stop_recording` | 1,523 ms Solaria-1 RT | AA-S 7.82%; AA-B Solaria-3 3.23%; HF Solaria-3 7.87, VCB-EM 84.48 | custom vocabulary included (limits not found) | 100+ (S-1) / 29 (S-3) | €0.47 S-1, €0.38 S-3 / €0.27, €0.16 | **Self-serve trains by default**, opt-out in profile; ZDR on Pro | REST then WS. Not OpenAI-compatible |
| Rev.ai | Reverb | WS | 697 ms | AA-S 10.14%; AA-B 5.92% | custom vocabulary by id (create-only) | 9+ stream / 58+ async | 0.20 English / 0.30 foreign; 15 s minimum | not found | WS + REST |
| Cohere | Transcribe 2.0, 2.0 Nano, 03-2026 | **batch only** | none | HF 2.0 6.88 / VCB-EM 87.79; Nano 7.59 / 86.64 (open weights); AA-B 03-2026 4.57% | **none** | 14 | Free trial API (rate-limited); production = Model Vault per GPU-hour | not stated | REST "Audio Transcriptions" (`/v2/audio/transcriptions`, unverified), 25 MB |
| Others worth knowing | Inworld STT 1; Meta Muse; Reson8 Rumble-2; Smallest Pulse; Zoom Scribe | WS | 71 / 163 / 131 / 132 / 660 ms | AA-S 4.18 / 3.06 / 2.89 / 4.98 / 2.44% | — | — | 0.15 / 0.18 / 1.34 / 0.24 / 0.40 | — | not researched |

Sources for the table: AA streaming numbers come from the JSON embedded in
[artificialanalysis.ai/speech-to-text/streaming](https://artificialanalysis.ai/speech-to-text/streaming)
(fetched 2026-12-08). AA-B comes from [artificialanalysis.ai/speech-to-text](https://artificialanalysis.ai/speech-to-text).
HF comes from [the Space](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard). Per-provider
sources are below.

## AA streaming leaderboard, full extract (35 of 54 shown; sorted by WER)

Final WER / first-partial WER / time to final / time to first partial / $ per 1k min. Methodology:
[AA streaming](https://artificialanalysis.ai/speech-to-text/streaming),
[launch article 2026-06-01](https://www.artificialanalysis.ai/articles/new-streaming-speech-to-text-benchmark-aa-wer-streaming).
Data is general speech (AgentTalk 50%, VoxPopuli 25%, Earnings22 25%), with no code.

```
Zoom Scribe V2.1 Pro Live          2.44  5.02   660  553  6.67
MAI-Transcribe-2-Streaming         2.51  2.52   128  122  9
Grok Voice Transcribe 2.0 (Str.)   2.73  3.36   490  489  3.33
ElevenLabs Scribe v3 Live          2.86  2.88    81   72  3.67
Reson8 Rumble-2 Realtime           2.89  2.90   131  115  22.25
Meta Muse Voice Transcribe         3.06  3.57   163  127  3
Cartesia Ink Preview (ext. endp.)  3.11  4.13   105   89  4
Cartesia Ink-2 (ext. endpoints)    3.17  4.27   136  117  10.2
AssemblyAI STT-3.7-Realtime-Agent  3.22  3.31   101  100  7.5
Voxtral Mini RT 3 @960ms           3.34  7.67  1119  230  8
Voxtral Mini RT 3 @480ms           3.57  5.95   755  270  8
AssemblyAI U3.6 Pro RT min-lat.    3.57  3.57   192  188  7.5
ElevenLabs Scribe v2 Realtime      3.59  3.59   141  134  6.5
GPT Live Transcribe (OpenAI)       3.92  6.35   812  256  17
Gemini 3.5 Transcribe Live         4.00  5.77   395  250  9
Inworld Realtime STT 1             4.18  4.18    71   68  2.5
Speechmatics Linden 1              4.42  4.58   157  128  5
Soniox v5 / v6 Real-Time           4.50 / 4.57   54 / 80   47 / 61  2
Chirp 3 Streaming (Google)         4.80  4.93  1276 1200  16
OpenAI GPT Realtime Whisper        4.89  7.31   688  206  17
Smallest Pulse realtime            4.98  5.05   132  122  4
Amazon Transcribe Streaming        5.10  5.10   488  230  10
Azure STT real-time                5.25  5.89   625  215  16.67
Deepgram Flux                      5.91  5.92    42   40  7.7
Deepgram Nova-3 Realtime           6.59  6.59    66   64  7.7
Gladia Solaria 1 Realtime          7.82  9.14  1523  431  12.65
Speechmatics RT Enhanced           8.05  8.33   317  201  13.33
AssemblyAI Universal Streaming En  8.18  8.41    34   32  2.5
RevAI Streaming                   10.14 12.19   697  178  3.33
```

AA's streaming prices are list prices and don't always match vendor pages: Deepgram's promo is
$4.8/1k, and ElevenLabs' page says $0.22/hr for v2 Realtime.

## HF Open ASR Leaderboard: proprietary APIs and Morse-relevant open models (latest, 07-12-2026)

Avg WER is HF's default average (AMI, Earnings22, Gigaspeech, SPGI, URGENT24, Voice Arena Monsoon,
VoxPopuli). Private sets are excluded from it. This is a newer dataset mix than the "4.39 / 5.22 /
6.38" Cohere quotes for leaderboard v1.18.0, so the two can't be compared.
[Space](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard)

| Model | Avg WER | VCB WER | VCB-EM | Private scripted / conversational |
|---|---|---|---|---|
| OtterAI speech-v3.1 (API) | 8.29 | 9.99 | **90.96** | 3.08 / 11.79 |
| Zoom Scribe v2.1 Pro (API) | 7.41 | 7.68 | 90.82 | 2.87 / 11.67 |
| OpenAI gpt-transcribe (API) | 7.41 | 5.72 | **90.01** | 3.24 / 13.28 |
| Mistral Voxtral Mini Transcribe 3 (API) | 8.54 | 9.41 | 89.61 | 3.18 / 13.02 |
| Reson8 rumble-2 (API) | 7.45 | 7.23 | 89.68 | 2.82 / 12.30 |
| Mistral Voxtral Small Transcribe 3 (API) | 7.91 | 7.90 | 89.47 | 3.04 / 12.78 |
| Cohere Transcribe 2.0 (open) | 6.88 | 6.65 | 87.79 | 2.38 / 11.61 |
| Azure Speech 09-2026 (API) | 7.60 | 7.43 | 87.79 | 2.17 / 13.21 |
| Smallest Pulse (API) | 7.10 | 3.95 | 86.98 | 3.59 / 13.76 |
| Cohere Transcribe 2.0 Nano (open) | 7.59 | 7.40 | 86.64 | 3.10 / 12.26 |
| Qwen3-ASR-1.7B (open) | 8.09 | 9.10 | 86.64 | 2.87 / 12.29 |
| AssemblyAI Universal-3.5 Pro (API) | 8.50 | 10.21 | 86.50 | 2.67 / 12.62 |
| whisper-large-v3-turbo (open; what Groq hosts) | 9.55 | 8.64 | 85.76 | 4.06 / 15.95 |
| Gladia Solaria-3 (API) | 7.87 | 7.93 | 84.48 | 3.12 / 12.57 |
| Parakeet TDT 0.6B v3 (open; Morse's family) | 9.28 | 10.03 | 78.81 | 4.27 / 13.53 |
| Meta Muse Voice Transcribe (API) | 7.91 | 6.14 | 78.27 | 4.52 / 13.07 |

Missing from HF: ElevenLabs, Deepgram, Speechmatics, Soniox, Google, Cartesia, MAI and xAI. So there
is **no independent code-vocabulary score for the streaming leaders** (ElevenLabs v3 Live, AssemblyAI
3.7 RT, Deepgram, Soniox). Morse's own `just speech-bench` remains the only judge for them. VCB also
measures batch transcripts of 35–123 s clips. Morse's clips are about 3 s, and the streaming models
aren't scored on VCB at all.

## Per-provider notes

### ElevenLabs: Scribe v3 Live / v3
- **Models.** Scribe v3 (batch) and Scribe v3 Live, launched 2026-11-10. Vendor claims: v3 has 27%
  fewer word errors than v2 across 102 languages on an internal FLEURS; v3 Live has 31% lower WER and
  43% lower semantic WER than v2 Realtime. No latency figure is given.
  [blog](https://elevenlabs.io/blog/scribe-v3), [capabilities](https://elevenlabs.io/docs/capabilities/speech-to-text)
- **Streaming.** Commit strategies are `manual` (the default for every model), `vad`, and
  `turn_prediction` (v3 Live only).
  - Manual commit is an `input_audio_chunk` with `commit: true` (an empty audio payload is allowed),
    and returns `committed_transcript`.
  - Processing starts after the first 2 s of audio. Auto-commit happens at about 36 s. The server
    closes after 15 s without messages; `keepalive_interval_ms` runs 500–10,000.
  - Auth: `xi-api-key` header, or a single-use token.
  - [commit strategies](https://elevenlabs.io/docs/eleven-api/guides/how-to/speech-to-text/realtime/transcripts-and-commit-strategies)
  - The "first 2 s" line matters for 1–2 s dictations. Morse should measure what a 1 s clip does
    (inference).
- **Keyterms.**
  - Realtime: 100 terms / 1,000 characters.
  - Batch: 1,000 terms × 50 characters.
  - Keyterm library (v3 Live): 10,000 terms.
  - Updatable mid-session with `update_keyterms` (per LiveKit and ElevenLabs docs; the limit is
    disputed in a German page that says 50).
  - Add-on: $0.05/hr.
  - [capabilities](https://elevenlabs.io/docs/capabilities/speech-to-text),
    [pricing](https://elevenlabs.io/pricing/api)
- **Price.** v3 Live $0.22/hr, v3 $0.20/hr; silence is billed.
  [pricing](https://elevenlabs.io/pricing/api)
- **Data.**
  - STT audio and text are retained by default under the privacy policy.
  - Zero Retention Mode is per request (`enable_logging=false`) but only for "select enterprise
    customers".
  - The training opt-out in the account's "Data use" settings is (unverified).
  - [ZRM](https://elevenlabs.io/docs/eleven-api/resources/zero-retention-mode),
    [third-party tracker](https://baa-atlas.vercel.app/ai/elevenlabs)
- **Independent.** AA-S 2.86% at 81 ms TTF, the best accuracy below 100 ms on AA. AA-B v3 1.95%.
  Not on HF, so no VCB score.

### AssemblyAI: STT-3.7-Realtime(-Agent), STT-3.7, Dictation API, Sync API
- **Models and price (page dated 2026-11-10).** [pricing](https://www.assemblyai.com/pricing),
  [models](https://www.assemblyai.com/llms/models.md)
  - STT-3.7-Realtime $0.30/hr: partials about once a second, "not tuned for low-latency
    turn-taking".
  - STT-3.7-Realtime-Agent $0.45/hr: vendor says final 86 ms after speech end.
  - STT-3.7 async $0.21/hr. Universal-2 $0.15/hr covers 99 languages.
  - Streaming is billed on **socket-open time**.
  - 32 languages. $50 free credit.
- **Streaming protocol.** `wss://streaming.assemblyai.com/v3/ws` (US/EU hosts). `ForceEndpoint` ends
  the turn now. `UpdateConfiguration` replaces `keyterms_prompt` mid-stream.
  [keyterms](https://www.assemblyai.com/docs/streaming/keyterms-prompting),
  [mid-stream config](https://www.assemblyai.com/docs/streaming/updating-configuration-mid-stream.md)
- **Keyterms.** RT: 100 terms (50 chars each) plus `prompt`, included in the price. Async: 1,000
  terms, +$0.05/hr. [models](https://www.assemblyai.com/llms/models.md)
- **Dictation API** (2026-09-15). [docs](https://www.assemblyai.com/docs/api-reference/dictation-api/transcribe-live.md),
  [blog](https://www.assemblyai.com/blog/dictation-api)
  - Endpoint: `POST https://dictation.assemblyai.com/v1/transcribe/live`, multipart with `config`
    first, then `audio`.
  - **The body is read while it uploads**, so Morse could open the request at key-down and stream
    PCM. Up to 120 s, WAV or PCM only.
  - Parameters: `keyterms_prompt` (100 terms / 8,000 chars), `stt_prompt` (6,000 chars),
    `rewrite_mode` smart|fast, `llm_instruction`, or bring-your-own `llm`.
  - Returns verbatim `text` plus `llm_response`, and timing fields (`request_time_ms`,
    `sync_time_ms`).
  - Vendor: a 0.36 s mean to finished text over ten requests; requests are capped at 5 s.
  - Runs on Universal-3.6 Pro, 32 languages, $0.62/hr.
- **Sync API.** `sync.assemblyai.com`: one HTTP request for clips up to 20 min, no LLM, $0.30/hr.
  The vendor says it is "not recommended for dictation".
  [models](https://www.assemblyai.com/llms/models.md)
- **Data.** [retention](https://www.assemblyai.com/docs/data-retention-and-model-training.md),
  [opt-out FAQ](https://assemblyai.com/docs/faq/how-to-opt-out-of-data-sharing-for-our-model-improvement-program.md)
  - Streaming, Sync and Dictation: **zero retention of audio and transcripts if opted out of
    training**; metadata is kept. The Dictation LLM step is always zero-retention.
  - The opt-out is a self-serve Data Controls toggle (Owner/Admin, paid accounts only; free users
    can't). There is no per-request flag. The default for pay-as-you-go isn't stated.
  - Async: audio is deleted after 24–48 h and transcripts after 30 days, unless a TTL is set.
- **Independent.** AA-S Agent 3.22% at 101 ms; U3.6 Pro RT 3.57% at 192 ms; AA-B 3.7 2.51%; HF
  Universal-3.5 Pro 8.50, VCB-EM 86.5.

### Deepgram: Nova-3, Flux (depth in `docs/research/speech-providers.md`; only refreshed here)
- **Price unchanged.** Streaming Nova-3 $0.0048/min (promo, was $0.0077), multilingual $0.0058;
  Flux $0.0065 en / $0.0078 multi. Batch Nova-3 $0.0043. Keyterms +$0.0013/min. $200 free credit.
  [pricing](https://deepgram.com/pricing)
- **Changelog** (Nov–Dec 2026): Nova-3 languages added and improved (36 new on 11-16, more on 11-24
  and 12-02). Self-hosted finals held for formatting now release after 2 s of silence instead of
  3 s. No Nova-4.
  [changelog](https://developers.deepgram.com/changelog)
- **Independent.** AA-S Nova-3 6.59% at 66 ms; Flux 5.91% at 42 ms, the fastest final on AA. Least
  accurate of the fast group. Not on HF.

### Soniox: v6
- **Price.** $0.12/hr real-time, $0.10/hr async, "same model, same accuracy". Context billed as text
  tokens ($4 / 1M real-time). 60+ languages. No free credit stated.
  [pricing](https://soniox.com/pricing)
- **Protocol.** [WS API](https://docs.soniox.com/stt/api-reference/websocket-api),
  [RT guide](https://docs.soniox.com/stt/rt/real-time-transcription)
  - `wss://stt-rt.soniox.com/transcribe-websocket`.
  - Key goes in the `Authorization` header (the in-message `api_key` is refused from 2027-01-15).
    Temporary keys exist.
  - A `finalize` message forces final tokens.
  - `context` takes general key-values, text, terms and translation_terms, up to 8,000 tokens.
- **Data.** API content is "never used to train". Real-time requests are processed transiently and
  not stored. Async data is deleted after 30 days. Region can be chosen per project.
  [security](https://soniox.com/docs/stt/security-and-privacy), via search summary
- **Independent.** AA-S v6 4.57% at 80 ms (v5 4.50% at 54 ms), $2/1k min, the cheapest fast
  option. AA-B v5 async 3.81%. Not on HF.

### Microsoft: MAI-Transcribe-2.5 / 2-Streaming, Azure Speech
- **MAI-Transcribe-2.5 and 2** run through Azure Speech fast transcription.
  [Learn](https://learn.microsoft.com/en-au/Azure/ai-services/speech-service/mai-transcribe)
  - REST multipart:
    `POST https://<resource>.cognitiveservices.azure.com/speechtotext/transcriptions:transcribe?api-version=2025-10-15`
    with `enhancedMode.model`.
  - `phraseList.phrases` takes up to 10,000 words on 2.5 (200 keywords on 2).
  - 65 / 60 languages. 600 RPM.
  - Nine regions (eastus, westus, westus2, centralus, westeurope, northeurope, swedencentral,
    southeastasia, centralindia).
  - Auth: `Ocp-Apim-Subscription-Key`.
- **Price.** Azure retail API, eastus: "Fast Transcription Promo" $0.10/hr (from 2026-09-01; that
  this is MAI's promo is an inference), Fast Transcription $0.36/hr, S1 real-time $1.00/hr, batch
  $0.18/hr. 5 free real-time hours a month.
  [Azure retail prices API](https://prices.azure.com/api/retail/prices),
  [pricing page](https://azure.microsoft.com/en-us/pricing/details/speech/) (MAI-Transcribe-2 is
  "promotional till 12/31/2026")
- **MAI-Transcribe-2-Streaming** (2026-10-01, preview, 60 languages). An OpenAI-Realtime-compatible
  WS at `wss://{resource}.services.ai.azure.com/mai/v1/realtime?intent=transcription` (unverified).
  AA streaming price $9/1k min ($0.54/hr).
  [Foundry catalog](https://ai.azure.com/catalog/models/MAI-Transcribe-2-Streaming),
  [testingcatalog](https://testingcatalog.com/microsoft-launches-mai-transcribe-2-streaming)
- **Independent.** AA-S **2.51% at 128 ms**: the best accuracy-latency pair on AA. AA-B 2.5 1.95%.
  HF Azure Speech 09-2026 7.60 / VCB-EM 87.79.
- **Friction.** The user needs an Azure subscription, a Foundry Speech resource, a region and a key:
  heavier than any other row.

### OpenAI: gpt-transcribe, gpt-live-transcribe
- **Prices.** [pricing](https://developers.openai.com/api/docs/pricing)
  - gpt-transcribe $0.0045/min.
  - gpt-live-transcribe $0.017/min; gpt-realtime-whisper $0.017/min.
  - gpt-4o-transcribe $0.006/min, mini $0.003/min, Whisper $0.006/min.
- **Shutdowns.** whisper-1, gpt-4o(-mini)-transcribe and -diarize shut down **2027-02-26**.
  [STT guide](https://developers.openai.com/api/docs/guides/speech-to-text)
- **`/v1/audio/transcriptions`.**
  - Supports `stream=true` (`transcript.text.delta` / `.done`) with gpt-transcribe.
  - `prompt` plus `keywords` (one per line; a bad keyword rejects the whole request).
  - `languages` array, 25 MB limit.
  - **This is the shape Morse's OpenAI-compatible client already speaks.**
  - [STT guide](https://developers.openai.com/api/docs/guides/speech-to-text)
- **Realtime.** `wss://api.openai.com/v1/realtime?intent=transcription`, server-side key auth.
  [realtime transcription](https://developers.openai.com/api/docs/guides/realtime-transcription)
  - `session.update` sets `type:"transcription"`, PCM 24 kHz and `turn_detection: null`.
    `server_vad`/`semantic_vad` are not supported for the live model.
  - Append audio as base64; `input_audio_buffer.commit` finalizes; `...transcription.completed`
    carries the text.
  - `transcription.delay` = minimal…xhigh. `prompt`, `keywords` and `languages` can change
    mid-session.
  - **gpt-transcribe can run as a committed turn in the same session**: deltas, then `completed`
    after commit. Latency is unpublished and unmeasured, and the right one to test for Morse.
- **Data.** Not used for training by default. `/v1/audio/transcriptions` keeps nothing; `/v1/realtime`
  keeps 30 days for abuse monitoring. ZDR needs OpenAI approval through sales.
  [your data](https://developers.openai.com/api/docs/guides/your-data)
- **Independent.**
  - AA-S live 3.92% at **812 ms** TTF (256 ms first partial). gpt-realtime-whisper 4.89% at 688 ms.
  - AA-B gpt-transcribe 3.31%.
  - HF gpt-transcribe 7.41 avg, **VCB 5.72 WER / 90.01 entity match**: the best code-vocabulary
    result of any API with a self-serve key.
  - [AA](https://artificialanalysis.ai/speech-to-text), [HF](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard)

### Cartesia: Ink-2, Ink Preview
- **Streaming protocol.** [keyterms](https://docs.cartesia.ai/use-the-api/stt/keyterms),
  [WS ref](https://docs.cartesia.ai/api-reference/stt/websocket.md)
  - `wss://api.cartesia.ai/stt/websocket?model=ink-2&encoding=pcm_s16le&sample_rate=16000`, with a
    `Cartesia-Version` header.
  - A bare-text `finalize` frame flushes the buffered audio.
  - Keyterms: 100 / 1,200 chars, set at connect; Ink-2 can't change them mid-stream (Ink Preview
    can).
- **Languages.** Ink-2 is English only per the migration guides (unverified; the WS reference shows
  a `language_hints` field).
- **Price.** 3 credits per second; "$0.40/hr on Scale". AA lists $10.2/1k min.
  [pricing](https://cartesia.ai/pricing)
- **Data.** ZDR covers STT for Enterprise, admin-enabled. Training policy not found.
  [ZDR](https://docs.cartesia.ai/enterprise/zero-data-retention)
- **Independent.** AA-S Ink-2 3.17% at 136 ms; Ink Preview 3.11% at 105 ms ($4/1k). The June
  article named Cartesia Pareto-optimal.

### Mistral: Voxtral Transcribe 3
- **Prices.** Mini $0.0035/min, Small $0.0040/min, Realtime 3 $0.008/min. 50 languages batch, "over
  35" realtime (the model page says 40+). Realtime 3 is a **Public Preview**. Vendor: "sub-500ms".
  [announcement](https://mistral.ai/news/voxtral-3/),
  [model page](https://docs.mistral.ai/models/voxtral-mini-transcribe-realtime-3-0.md)
- **Realtime protocol.** `wss://api.mistral.ai/v1/audio/transcriptions/realtime`, Bearer.
  `session.update`, `input_audio.append`, then `input_audio.end` → `transcription.done`.
  `target_streaming_delay_ms` takes 80–1,200 or 2,400 (480 recommended).
  [realtime](https://docs.mistral.ai/studio/audio/speech-to-text/transcribe-in-realtime)
- **Batch.** `POST /v1/audio/transcriptions` takes `model`, `file`, `language`, `context_bias[]`,
  `stream` (SSE), `timestamp_granularities` and `diarize`. That's close to OpenAI's shape, but
  compatibility isn't claimed (unverified).
  [endpoint ref](https://docs.mistral.ai/api/endpoint/audio/transcriptions)
- **Context bias.** Limited by a 65,536-token window shared with the audio (unverified number;
  biasing is optimized for English).
  [bias guide](https://docs.mistral.ai/studio/audio/speech-to-text/bias-context-and-vocabulary)
- **Data.** ZDR on request via support, and not for Public Preview models, so **not Realtime 3**.
  The training opt-out is in the admin console privacy menu.
  [ZDR](https://docs.mistral.ai/admin/monitor-comply/zero-data-retention)
- **Independent.** AA-S RT3 3.57% at 755 ms (480 ms setting). AA-B Small 2.09%, Mini 2.22%. HF Mini
  VCB-EM 89.61, Small 89.47.

### Google: Gemini 3.5 Transcribe (Live), Chirp 3
- **Gemini 3.5 Transcribe.** [model](https://aistudio.google.com/docs/models/gemini-3.5-transcribe)
  - `gemini-3.5-transcribe`: about $0.005/min. `-live`: about $0.009/min. Free tier available.
  - 85+ languages. `customVocabulary` up to 1,000 terms (about 100 recommended).
  - Live sessions last up to 10 min.
  - Paid-tier data is not used to improve products; free-tier data is.
- **Live protocol.** Live API WS
  `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`.
  [live transcribe](https://aistudio.google.com/docs/live-api/live-transcribe)
  - Manual VAD: `activityStart`, then `activityEnd` on key release (push-to-talk is documented).
  - 16 kHz PCM. The example puts the key in a URL query parameter; ephemeral tokens exist.
- **Chirp 3.** Speech-to-Text v2 standard: $0.016/min ($0.96/hr), $0.003/min dynamic batch. gRPC
  or REST. [pricing](https://cloud.google.com/speech-to-text/pricing)
- **Independent.** AA-S Gemini Live 4.00% at 395 ms; Chirp 3 4.80% at 1,276 ms. AA-B Gemini 3.5
  Transcribe 2.60%.

### xAI (SpaceXAI): Grok Voice Transcribe 2.0
- **Protocol.** REST `POST https://api.x.ai/v1/stt` multipart, Bearer. A WS streaming mode exists but
  isn't documented on the page. 38+ languages.
  [voice guide](https://docs.grok.com/docs/guides/voice)
- **Price.** $0.10/hr REST, $0.20/hr streaming. [pricing via search](https://docs.x.ai/docs/pricing)
- **Independent.** AA-S 2.73% at 490 ms; AA-B 2.29%.

### Groq: hosted Whisper
- **Protocol and price.** OpenAI-compatible `https://api.groq.com/openai/v1/audio/transcriptions`.
  turbo $0.04/hr, v3 $0.111/hr, 10 s minimum billed. `prompt` 224 tokens. 25 MB limit (free tier).
  **No streaming.** [docs](https://console.groq.com/docs/speech-to-text)
- **Data.** Inputs not stored by default; self-serve ZDR in Data Controls; training not stated.
  [your data](https://console.groq.com/docs/your-data)
- **Independent.** AA-B turbo 4.62% at 434×, v3 4.49%. HF (open weights) whisper-turbo VCB-EM 85.76.
  Morse measured WhisperKit turbo locally: 19/65 code-word prompts (speech-providers.md).

### Speechmatics
- **Price.** Linden 1 RT $0.30/hr (promo), Melia 1 $0.24 batch / $0.40 RT, Enhanced $0.75 / $0.80.
  55+ languages. $100 free credit. A training opt-in takes 33% off.
  [pricing](https://www.speechmatics.com/pricing)
- **Data.** Real-time audio is never stored; batch is kept 7 days.
  [security](https://docs.speechmatics.com/administration/security-and-compliance)
- **Finalize and vocab.** `ForceEndOfUtterance` isn't listed for Linden 1. `additional_vocab` allows
  ≤ 20,000 items, but Linden 1 support conflicts between sources (unverified).
  [custom dictionary](https://docs.speechmatics.com/features/custom-dictionary)
- **Independent.** AA-S Linden 1 4.42% at 157 ms; AA-B Melia 4.87%.

### Gladia
- **Price.** Solaria-1 €0.47/hr RT, €0.27 async; Solaria-3 €0.38 RT, €0.16 async (0–100 h tier).
  Custom vocabulary included. €50 free credit.
  [pricing](https://www.gladia.io/pricing)
- **Data.** **Self-serve trains by default**, with an opt-out in the profile. ZDR on Pro only.
  [pricing](https://www.gladia.io/pricing)
- **Protocol.** `POST /v2/live` (`x-gladia-key`) returns a WS URL. `stop_recording` finalizes. The
  quickstart says live is "solaria-1" only.
  [quickstart](https://docs.gladia.io/chapters/live-stt/quickstart.md)
- **Independent.** AA-S Solaria-1 7.82% at 1,523 ms. Not a dictation candidate.

### Rev.ai
- **Price.** Reverb $0.20/hr English, $0.30/hr foreign, 15 s minimum.
  [pricing](https://www.rev.ai/pricing)
- **Streaming.** 9+ languages; custom vocabulary by id, create-only.
  [FAQ](https://docs.rev.ai/faq), [custom vocab](https://docs.rev.ai/api/custom-vocabulary/)
- **Independent.** AA-S 10.14% at 697 ms. Not a candidate.

### Cohere: Transcribe API
- **Models and protocol.** `cohere-transcribe-2.0`, `-2.0-nano`, `-03-2026` and `-arabic-07-2026`
  on "Audio Transcriptions". 25 MB limit; `transcript_mode` verbatim|clean; 14 languages. **No
  keyword prompting or custom vocabulary.** No streaming.
  [docs](https://docs.cohere.com/docs/transcribe)
- **Access.** Free API "subject to rate limits"; production means Model Vault per GPU-hour.
  OpenRouter pay-as-you-go is "coming soon". The trial limit of 5 RPM and "$3.75/hr/instance" are
  (unverified, [ecorpit](https://ecorpit.com/cohere-transcribe-no-per-minute-price-model-vault-hour-instance-2026/)).
- **For Morse.** The weights are Apache-2.0 and already run locally through FluidAudio (ADR 0021,
  `docs/research/cohere-transcribe.md`), so the cloud API adds nothing.

### Hosted open models: Fireworks, Together
- **Together.** Parakeet TDT 0.6B v3 and Whisper on OpenAI-style `/audio/transcriptions`, plus
  realtime WS `wss://api.together.ai/v1/realtime`. Parakeet ignores prompts.
  [Together docs](https://docs.together.ai/docs/inference/transcription/overview)
- **Fireworks.** Whisper v3 / turbo batch and a streaming WS. Prices on primary pages are stale
  (2024–25 blog posts) (unverified).
  [Fireworks ASR](https://docs.fireworks.ai/guides/querying-asr-models)
- **For Morse.** Both host models Morse already runs locally (Parakeet) or measured locally (Whisper
  turbo, Nemotron), so they don't matter here.

## Can a native Mac app connect directly with the user's key?

Yes for every provider above. None needs a server; all accept a static key over TLS.
- **Header auth on the WS upgrade**, which `URLSessionWebSocketTask` supports: Deepgram (`Token`),
  AssemblyAI (raw key), ElevenLabs (`xi-api-key`), OpenAI, Mistral and Together (`Bearer`), Soniox
  (`Authorization`), Cartesia (plus a `Cartesia-Version` header).
- **Gemini Live** documents the key as a `key=` query parameter. It stays on the wire inside TLS, but
  avoid logging the URL.
- **Gladia** needs a REST call first to mint the WS URL.
- **Azure** needs resource and region config.
- Vendors' "keep keys server-side" warnings concern developers shipping their own key, not users
  typing in theirs.
- **OpenAI-compatible batch (`/v1/audio/transcriptions` multipart)**: OpenAI, Groq, Together,
  Fireworks, DeepInfra (via AA listing), and Mistral (near-compatible, unverified). One adapter
  covers all of them. But batch uploads the whole clip after release, so it can't reliably meet a
  200 ms budget unless upload overlaps speech. Only AssemblyAI Dictation documents that overlap for
  plain HTTP.

## Ranking for Morse (top 5)

Criteria, in order:
1. Release → final text with forced finalize, plus about one home round trip (~55 ms measured to
   Deepgram), inside ~200 ms. Inference: AA TTF ≤ ~120 ms is needed.
2. Code vocabulary that Morse can set **per session or mid-stream** from MorseContext's project and
   screen names.
3. A privacy control Morse can rely on without an enterprise contract.
4. Accuracy.
5. Assistant ears: turn detection and multilingual.

Price is cents a month for one user and doesn't decide anything.

1. **ElevenLabs Scribe v3 Live.**
   - Best accuracy under 100 ms on AA (2.86% at 81 ms), so roughly 140–190 ms at Morse (inference).
   - Manual `commit` maps exactly to key release. Keyterms are updatable mid-session, with a
     10k-term library. 90+ languages.
   - For the assistant, `turn_prediction` and diarization are built in.
   - Against: retains data by default, ZRM is enterprise only, and the training opt-out is
     unverified. The "processing starts after first 2 s" line needs a short-clip test. No VCB score.
2. **AssemblyAI STT-3.7-Realtime-Agent.**
   - 3.22% at 101 ms on AA. `ForceEndpoint`; 100 keyterms plus prompt, updatable mid-stream,
     included in the price.
   - Zero retention on streaming once the account toggles off training (self-serve).
   - The Dictation API ($0.62/hr, overlapped upload, verbatim plus cleaned text in one call) is a
     ready-made benchmark for Morse's own cleanup path.
   - Against: billed on socket-open time; 32 languages; the opt-out is account-level, not
     per-request. HF VCB-EM is only 86.5 (for U3.5 Pro, not 3.7).
3. **Deepgram Nova-3, with Flux for the assistant.**
   - Already integrated in speech-bench and measured on this Mac (121 ms p50, 80.0–81.4% pasted
     word accuracy).
   - The only **per-request** privacy switch (`mip_opt_out=true`), so Morse can make it private in
     code. Keyterms changeable mid-stream. $200 free credit.
   - Against: weakest accuracy of the fast group (AA-S 6.59%). It didn't beat Parakeet on code words
     even with keyterms (25 vs 26 of 65).
4. **Soniox v6.**
   - 80 ms TTF, $0.12/hr, 60+ languages, an 8,000-token `context` (terms, text), a `finalize`
     message.
   - **The strongest default privacy**: never trains, real-time never stored, no contract needed.
   - Against: middling general WER (AA-S 4.57%); no code-vocabulary benchmark; context is set at
     session start (mid-stream updates unverified).
5. **Microsoft MAI-Transcribe-2-Streaming (watch).**
   - The best accuracy-latency on AA (2.51% at 128 ms). The batch sibling 2.5 takes a 10,000-word
     phrase list.
   - Against: preview; Azure resource and region setup; streaming biasing and protocol unverified.
     Ranked fifth on numbers, not on readiness.

**Not ranked, but cheap to add:** an "OpenAI-compatible batch" engine (OpenAI `gpt-transcribe`,
Groq Whisper turbo, Mistral Voxtral Mini 3, Together) through Morse's existing HTTP client.
- `gpt-transcribe` has the best code-entity score of any self-serve API on HF (VCB-EM 90.01,
  VCB WER 5.72). OpenAI keys are common, and `/audio/transcriptions` keeps no data.
- Batch upload after release is unmeasured at Morse's clip sizes. AA puts OpenAI's live model at
  812 ms TTF. Expect it to miss 200 ms; measure before offering it for dictation.
- `gpt-transcribe` as a committed turn over the Realtime WS (stream while held, `commit` on release)
  is the OpenAI path most likely to be fast. It's unmeasured, and the realtime endpoint keeps
  30 days of data.
- Note the 2027-02-26 shutdown of whisper-1 and gpt-4o-transcribe: target `gpt-transcribe` only.

**Bottom line (inference).** No cloud provider beats local Parakeet's 64 ms. The clouds win only on
accuracy, languages and code-entity recall, and AA's general-speech WER doesn't predict code words.
The next step is `just speech-bench` runs for ElevenLabs v3 Live, AssemblyAI 3.7 RT Agent and
Soniox v6, with keyterms from the word list, on Morse's 65 clips. That needs Savi's keys.

## Gaps

- No independent code-vocabulary score exists for ElevenLabs, Deepgram, Soniox, Cartesia, MAI or
  AssemblyAI 3.7 (HF VCB covers batch APIs only).
- AA TTF is from AA's network, not a home Mac. Add the RTT.
- ElevenLabs' training opt-out, Cartesia's training policy, Speechmatics' training default and
  Groq's training statement weren't confirmed on primary pages.
- MAI streaming protocol and pricing, xAI's WS protocol, and Gladia's live custom-vocabulary limits
  weren't found.
- Rev.ai and Fireworks streaming details are thin.
