# Speech in: Parakeet, Deepgram, LiveKit and the local challengers

Research and measurements: 2026-12-07, on Savi's Mac (Apple M4 Pro, 24 GB, macOS 26.6,
home Wi‑Fi). Doc pages were read the same day. Anything not confirmed on an official page
is marked **(unverified)**. Proposed decision: `docs/adr/0012-speech-provider-layer.md`.

## Summary

- **Deepgram is not faster than Parakeet on this Mac, and not clearly more accurate.**
  After you let go of the key, Nova-3 takes 121 ms (p50) to return the final text against
  Parakeet's 64 ms, and 207 ms against 98 ms at p90: about one extra round trip to
  Sacramento. Accuracy on what Morse would paste is within two points (Nova-3 80.0%,
  Nova-3 with our word list sent as keyterms 81.4%, Parakeet 79.2%), which on 559 scored
  words is about ten words. Parakeet got every code word right in 26 of 65 prompts;
  Nova-3 in 21, or 25 with keyterms.
- **Flux, Deepgram's voice-agent model, doesn't suit hold-to-talk.** Waiting for its own
  end-of-turn call takes 1.35 s; forcing it with `CloseStream` lost the reply in 67 of
  325 runs. It's built for the assistant stage, where nobody holds a key.
- **Of the local challengers, two are more accurate than Parakeet and both are slower.**
  Qwen3-ASR 1.7B got code words right in 29 of 65 prompts (82.1% of words) but takes
  356 ms, needs 9 GB of memory and runs only from Python today. Whisper large-v3-turbo
  through WhisperKit (Swift, MIT) gets 82.8% of words but only 19 of 65 code-word prompts,
  at 444 ms. Moonshine's streaming model shows first words 0.85 s into a clip and finishes
  72 ms after release, but misses more code words (19 of 65). Voxtral Realtime is slow on
  this Mac (960 ms after release) and also Python-only. NVIDIA's full Nemotron 3.5
  Transcribe needs ~22 GB and wasn't run; the small community CoreML "Lite" port scored
  below Parakeet.
- **LiveKit belongs later.** It moves audio between devices and people (an iPhone, a phone
  call, a second person). Morse on one Mac has none of that, and LiveKit would add a Python
  or Node worker and a server. It comes in when a remote or multi-device stage starts.
- All clips are macOS `say` voices: clean, no accent, no room noise. Real speech will score
  lower for everyone, and the gaps between engines may change. Re-run with
  `just speech-bench` once there's a recorded test set.

---

## What we measured, and how

`just speech-bench` (code in `Tools/speech-bench/`, outside the app) sends the same 65
clips to each engine: the 30 `synthetic`, 20 `holdout` and 15 `prose` prompts from
`evals/`, spoken by macOS `say` in three voices (2–6 s each, about 3 s typical, 203 s in
all). No one's real voice was used or sent anywhere.

For custom `--set` runs, a prompt's `audio` file takes precedence over `say`. The default
provider list includes Deepgram. To send recordings to Deepgram, pass `--allow-recorded-upload`.
Use `--providers parakeet` to keep them local. The separate `--cloud` command asks for confirmation.

- **Release → text** is the time from the end of the audio (the moment the key is let go)
  to the final text. For a local batch model (Parakeet, Whisper, Qwen) that's the whole
  transcription, since it starts at release. For Deepgram the clip is streamed in 50 ms
  chunks at real-time speed while the "key is held", like a mic, and release sends
  `Finalize`; the number is the wait for Deepgram's reply. The clips end within about
  35 ms of the last word (median), so a streaming engine gets no free head start.
- **5 runs per clip**, after a warm-up run. p50 and p90 are over every run of every clip
  (325 runs per engine).
- **Accuracy** is scored on what Morse would paste: each engine's text goes through the
  same word list and text rules as the app (no cleanup), then against the expected text,
  the way `just eval` scores it. "Word accuracy" is 1 − word errors / words; "code-word
  prompts" counts prompts where every code word (`useEffect`, `AppModel.swift`…) came out
  exactly right. "Raw word accuracy" compares the engine's own words with what `say` spoke,
  before Morse touches them.
- **Peak memory** is the most memory the engine's process ever used (its footprint, GPU
  memory included), from `proc_pid_rusage`. Swift engines run inside the bench, so their
  figure includes the bench itself (~30 MB).
- **Network** (Deepgram only): Wi‑Fi; `api.deepgram.com` resolved to Deepgram's
  Sacramento site, ping 72–200 ms (avg ~112 ms) before and after the runs. The four
  Deepgram configurations ran at the same time over the same connection (each sends 32 KB/s).

### Parakeet against Deepgram

325 runs per row. Parakeet runs the way the app runs it (FluidAudio, `bark-3.0`, word
boosting on). The four Deepgram rows send `mip_opt_out=true`.

| Engine | Release → text p50 | p90 | Raw word acc | Word acc (pasted) | Code-word prompts right | Failed runs |
|---|---|---|---|---|---|---|
| **Parakeet** (local) | **64 ms** | **98 ms** | 85.6% | 79.2% | **26/65** | 0 |
| Nova-3 | 121 ms | 207 ms | 83.6% | 80.0% | 21/65 | 0 |
| Nova-3 + keyterms | 117 ms | 210 ms | 84.4% | **81.4%** | 25/65 | 0 |
| Flux, waits for its end of turn | 1347 ms | 2125 ms | 85.7% | 73.3% | 20/65 | 0 |
| Flux, `CloseStream` at release | 92 ms | 209 ms | 84.4% | 72.5% | 20/65 | 67 |

- **Connecting** to Deepgram took 111 ms (p50). That happens at key-down, while you talk,
  so it isn't in the numbers above, but a streaming engine has to open the socket every
  time the key goes down (or keep one open).
- **Nova-3's extra ~55 ms** is the network: Deepgram replied to `Finalize` in roughly one
  ping time, and `from_finalize: true` was on the reply in all 650 Nova runs.
- **Keyterms help Deepgram** (21 → 25 code-word prompts), close to what Parakeet already
  gets with the same word list.
- **Flux's early guess** (`EagerEndOfTurn`) arrived 993 ms after the audio ended (p50).
  With `CloseStream`, 67 runs got no final message before the socket closed; the bench
  counts them as failed and leaves them out of the timings.
- **Raw word accuracy** compares an engine's words with what `say` spoke, so an engine
  that writes `CoreTests.swift` where `say` spoke "core tests dot swift" loses points
  there and wins them back after Morse's rules. The pasted column is the fair one.

---

## Deepgram

**Speech to text.** Two streaming families matter
([models](https://developers.deepgram.com/docs/models-languages-overview)):

- **Nova-3** on `wss://api.deepgram.com/v1/listen`. General, medical and pharma variants.
  English plus a multilingual model that covers 55 languages since 2026-10-23, and more
  single-language models added in November
  ([changelog](https://developers.deepgram.com/changelog)). No Nova-4 exists.
- **Flux** on `/v2/listen` only, made for voice agents: it decides when the speaker's turn
  is over, inside the model. `flux-general-en` (English) and `flux-general-multi` (10
  languages). Events come as `TurnInfo` messages: `StartOfTurn`, `Update`,
  `EagerEndOfTurn` (an early guess, if `eager_eot_threshold` is set), `TurnResumed`,
  `EndOfTurn`. Settings `eot_threshold` (default 0.7) and `eot_timeout_ms` (default 5000).
  Deepgram recommends 80 ms chunks of 16 kHz audio and quotes about 260 ms for end-of-turn
  detection ([Flux quickstart](https://developers.deepgram.com/docs/flux/quickstart)).

**Keyterms.** `keyterm=` repeated per term, up to 500 tokens per request (docs suggest
20–50 terms), on Nova-3 and Flux, changeable mid-stream with a `Configure` message
([keyterm](https://developers.deepgram.com/docs/keyterm)). Extra $0.0013/min.

**Latency and finishing.** Deepgram's product page says "up to 40x faster inference" but
gives no milliseconds for Nova-3; the only figure is Flux's ~260 ms end of turn
([STT product](https://deepgram.com/product/speech-to-text)). Results carry `is_final`,
`speech_final`, and `from_finalize`, plus `start` and `duration` but no server timing
([listen-streaming](https://developers.deepgram.com/reference/speech-to-text/listen-streaming)).
`{"type":"Finalize"}` makes the server process what it has and reply now, marked
`from_finalize: true`, though the docs say the flag "isn't guaranteed"
([Finalize](https://developers.deepgram.com/docs/finalize)). In our 650 Nova runs it was
always there. `CloseStream` flushes, sends `Metadata` and closes
([CloseStream](https://developers.deepgram.com/docs/close-stream)); an idle socket closes
after about 12 s unless it gets audio or a `KeepAlive`
([KeepAlive](https://developers.deepgram.com/docs/audio-keep-alive)).

**Price** (streaming, pay as you go, marked "promo" with no end date): Nova-3 $0.0048/min,
Nova-3 multilingual $0.0058, Flux $0.0065, Flux multilingual $0.0078, billed per second.
New accounts get $200 of credit with no card
([pricing](https://deepgram.com/pricing)). An hour of dictation a month is about 30 cents.

**Your audio.** By default every customer is in the Model Improvement Program: audio and
transcripts are kept to train models and may be processed outside your region. With
`mip_opt_out=true` on a request, Deepgram keeps neither after it replies; only usage
metadata stays, for 90 days
([your data](https://developers.deepgram.com/trust-security/your-data),
[MIP](https://developers.deepgram.com/docs/the-deepgram-model-improvement-partnership-program)).
The pricing page shows no surcharge for opting out (whether there is one: unverified).
Regional hosts exist: `api.eu.deepgram.com` (EU), plus US, Australia and India; the global
host has no residency promise
([regional endpoints](https://developers.deepgram.com/reference/regional-endpoints)).
The bench sent `mip_opt_out=true` on every request.

**Can the Mac connect straight to it with the user's key?** Yes. A native app sets
`Authorization: Token <key>` on the websocket request
([auth](https://developers.deepgram.com/guides/fundamentals/authenticating)); the bench does
exactly that with `URLSessionWebSocketTask`. Deepgram's warning against keys in
"client-side code" is about a developer shipping their own key, not a user typing in
theirs. Short-lived tokens also exist (`POST /v1/auth/grant`, 30 s by default, up to an hour,
sent as `Bearer`) ([tokens](https://developers.deepgram.com/guides/fundamentals/token-based-authentication)),
which would matter only if a Morse server ever handed out access. No server is needed.

**Speech out: Aura-2.** 89 voices across English, Spanish, Italian, Dutch, German,
Japanese and French ([TTS models](https://developers.deepgram.com/docs/tts-models)), streamed
over a websocket that takes `Speak`, `Flush` and `Close` (2000 characters per message)
([streaming TTS](https://developers.deepgram.com/docs/streaming-text-to-speech)). $0.030 per
1,000 characters ([pricing](https://deepgram.com/pricing)). No latency figure for Aura-2 on
an official page; a newer "Flux TTS" claims "as low as" 80 ms to first audio at $0.045 per
1,000 characters ([TTS product](https://deepgram.com/product/text-to-speech)).

**Voice Agent API.** One websocket that hears, thinks and speaks: Flux for turns, an LLM
(theirs, or your own OpenAI-compatible endpoint or Bedrock), and a voice, with barge-in
([Voice Agent](https://deepgram.com/product/voice-agent-api)). Endpoint `/v1/agent/converse`
([regional endpoints](https://developers.deepgram.com/reference/regional-endpoints)). $0.075
per connected minute, $0.050–0.065 with your own LLM. Each turn reports its own latency
breakdown ([changelog 2026-07-31](https://developers.deepgram.com/changelog/2026/7/31)).
For Morse it would replace the parts Morse wants to own (word lists, text rules, the
user's own model choice), so it's a reference design more than a component.

## LiveKit

**What Agents needs.** An agent is a Python or Node program that registers with a LiveKit
server as an "agent server" and waits; when a user joins a room, the server dispatches a
job and the agent starts a process for it
([lifecycle](https://docs.livekit.io/agents/server/lifecycle/)). So a normal setup is three
pieces: a LiveKit server (LiveKit Cloud, or self-hosted `livekit-server`), the agent
worker, and a client in the room. The quickstart assumes a LiveKit Cloud project
([quickstart](https://docs.livekit.io/agents/start/voice-ai-quickstart/)). Cloud can also
host the agent for you ([deployment](https://docs.livekit.io/agents/ops/deployment/)).

**Without a server, on one Mac.** Two ways, neither a product:
`lk agent console` runs the agent in a terminal against the Mac's own mic and speakers,
joining no room and needing no LiveKit server ([startup modes](https://docs.livekit.io/agents/server/startup-modes/));
it's a developer tool. Or run the server locally (`brew install livekit`,
`livekit-server --dev`, listening on 127.0.0.1:7880) with a local worker
([self-hosting locally](https://docs.livekit.io/home/self-hosting/local/)). Either way Morse
would ship and supervise a Python or Node process next to a Swift app, to move audio a few
centimetres.

**Swift SDK.** `client-sdk-swift` 2.21.0 (2026-12-07), Apache-2.0, iOS/macOS/tvOS/visionOS,
Swift 6 strict concurrency; it has an agent `Session` helper for talking to a LiveKit agent
([repo](https://github.com/livekit/client-sdk-swift),
[Session.swift](https://github.com/livekit/client-sdk-swift/blob/main/Sources/LiveKit/Agent/Session.swift)).
It's a WebRTC room client: it doesn't run models.

**Turn detection.** LiveKit's current turn detector listens to the audio itself (pitch,
rhythm) plus the agent's last message. `v1` runs on LiveKit Inference; `v1-mini` runs on
the worker's CPU in about 310–340 MB; 14 languages. The older text-based model
(Qwen2.5-0.5B, 50–160 ms a turn) is deprecated
([turn detector](https://docs.livekit.io/agents/build/turns/turn-detector/)). Free on
Cloud-hosted agents; self-hosted agents pay $0.50–1.20 per 1,000 requests past a dev
allowance ([pricing](https://livekit.com/pricing)).

**Plugins.** 33 speech-to-text, 38 text-to-speech and 21 language-model plugins, including
Deepgram, AssemblyAI, ElevenLabs, Cartesia, OpenAI, Anthropic, Groq and Ollama
([STT](https://docs.livekit.io/agents/models/stt/), [TTS](https://docs.livekit.io/agents/models/tts/),
[LLM](https://docs.livekit.io/agents/models/llm/)). LiveKit Inference resells some of them
billed through LiveKit, zero retention by default (Deepgram Nova-3 $0.0048/min, Flux
$0.0065/min); Claude isn't on it
([Inference](https://docs.livekit.io/agents/models/inference/),
[Inference pricing](https://livekit.com/pricing/inference)).

**Phone calls.** Inbound and outbound SIP; LiveKit Phone Numbers (US, Cloud only) or your
own trunk (Twilio, Telnyx, Plivo and others). One US number free then $1/month, inbound
$0.01/min past the included minutes ([SIP](https://docs.livekit.io/sip/),
[pricing](https://livekit.com/pricing)).

**Price.** Cloud: Build $0 (1,000 agent minutes, 5 concurrent sessions), Ship $50/month,
Scale $500/month; agent minutes $0.01 past the plan ([pricing](https://livekit.com/pricing)).
Self-hosting the server and agents is free (Apache-2.0), with your own model keys
([Cloud vs self-hosted](https://docs.livekit.io/intro/cloud/)).

**Latency.** LiveKit publishes no added-hop figure; Cloud is described as a global mesh
where users connect to the nearest region ([Cloud](https://docs.livekit.io/intro/cloud/)).
A "100 ms to the edge" line seen in search results wasn't on the page (unverified).

## Local models on this Mac

Same 65 clips, 5 runs each after a warm-up, same scoring. Every engine is a batch model
(starts at release) unless marked streaming; streaming ones were fed the clip at real-time
speed and "first words" is how long after the clip started the first text appeared. Each
engine ran in its own process, one at a time, with nothing else heavy running.

| Engine | Release → text p50 | p90 | First words p50 | Word acc (pasted) | Code-word prompts | Peak memory | Download | Licence | Runs in a Swift app? |
|---|---|---|---|---|---|---|---|---|---|
| **Parakeet** `bark-3.0`, boosted (today) | **61 ms** | 91 ms | – | 79.2% | 26/65 | 68 MB* | 427 MB | CC-BY-4.0 | Yes, today (FluidAudio, CoreML) |
| Parakeet, no boosting | 36 ms | 40 ms | – | 78.4% | 26/65 | 59 MB* | same | same | Yes |
| Whisper large-v3-turbo (WhisperKit) | 444 ms | 475 ms | – | **82.8%** | 19/65 | 234 MB* | 1.5 GB | MIT | Yes: WhisperKit is a Swift package (CoreML) |
| Qwen3-ASR 1.7B | 356 ms | 411 ms | – | 82.1% | **29/65** | 9.2 GB | ~4 GB | Apache-2.0 | No official path: Python + PyTorch on the GPU here |
| Moonshine medium, batch | 142 ms | 220 ms | – | 76.2% | 16/65 | 692 MB | 263 MB | MIT | Yes: official `moonshine-swift` package (ONNX, CPU) |
| Moonshine medium, streaming | 72 ms | 97 ms | **845 ms** | 79.2% | 19/65 | 674 MB | same | MIT | Yes, same package |
| Voxtral Realtime 4B, batch | 2589 ms | 3086 ms | – | 81.4% | 20/65 | 9.4 GB | 8.9 GB | Apache-2.0 | No official path: Python only |
| Voxtral Realtime 4B, streaming | 960 ms | 967 ms | 1309 ms | 81.4% | 20/65 | 9.4 GB | same | Apache-2.0 | No official path |
| Nemotron 3.5 Transcribe **Lite** (community CoreML) | 163 ms | 169 ms | – | 69.1% | 16/65 | 3.8 GB | 1.3 GB | OpenMDW-1.1 | Yes (FluidAudio) |

\* Measured inside the bench process, which runs CoreML models mostly on the Neural
Engine; that memory may not all show up in the process's footprint. The Python rows are
the worker process alone.

Where each came from (official repos only, revisions pinned in `Tools/speech-bench`):
`FluidInference/bark-3.0-coreml`, `argmaxinc/whisperkit-coreml`
(`openai_whisper-large-v3-v20240930_turbo`), `Qwen/Qwen3-ASR-1.7B-hf` @ `bcd2b5b`,
`mistralai/Voxtral-Mini-4B-Realtime-2602` @ `2769294`, Moonshine's own download server via
`moonshine-voice` 0.1.6 (`medium-streaming-en`),
`FluidInference/nemotron-3.5-transcribe-lite-coreml`. None needed a sign-up or a licence
click.

- **Nemotron 3.5 Transcribe (full, 30B-A4B)** wasn't run. NVIDIA ships it for NeMo on
  NVIDIA GPUs; on a Mac it runs through a NeMo-Speech.cpp GGUF build and needs about
  22 GB, and this Mac has 24 GB. The "Lite" row is a community port of only its encoder
  with a simple decoder; its own model card puts it at 5.5% word errors on LibriSpeech
  against 1.1% for the full model, so it says nothing about the full model.
- **Qwen3-ASR** has the best code words here and good prose. On this Mac it runs on the GPU
  through PyTorch in a Python process. A Swift app would need an MLX or CoreML conversion
  that neither Qwen nor Apple publishes today (community ports exist, unverified).
- **Whisper turbo** writes the most natural text (capitals, punctuation, `speech-to-text`),
  which is why its pasted score is high, but it hears our code names less well than
  Parakeet does with boosting (19 vs 26). WhisperKit has no word boosting in its free
  version, only a prompt.
- **Moonshine streaming** is the only local engine that shows words while you're still
  talking and still finishes fast. It misses more code words than Parakeet.
- **Voxtral Realtime** is built for streaming on a GPU server; on this Mac through PyTorch
  it can't keep up with real time, so it finishes about a second after you stop.
  Mistral publishes no MLX or CoreML build; an ExecuTorch Metal build exists, marked
  untested.

### Running the bench yourself

The cloud rows need a Deepgram key in the Keychain, typed in your own terminal (never
pasted into a chat):

```sh
security add-generic-password -U -s fyi.savi.morse.bench -a deepgram -w
```

The Python rows need a venv inside `Tools/speech-bench/python` (commands at the top of
its `requirements.txt`). Models download into `.build/speech-bench/models` (git-ignored),
about 13 GB for all of them; WhisperKit's go to `~/Documents/huggingface`.

```sh
just speech-bench --providers parakeet,nova-3,whisper-turbo,py:qwen3-asr
```

## Where each one fits

| Stage | What it needs | Fits |
|---|---|---|
| **Dictation (now)** | Final text fast after release, code words right, nothing sent by default | Parakeet stays the default. Options a user could pick, none chosen here: Deepgram Nova-3 with keyterms (cloud, ~55 ms slower, similar accuracy, works on a slow Mac); Qwen3-ASR or Whisper turbo as a slower "accurate" mode (Whisper already has a Swift path; Qwen doesn't); Moonshine streaming if live text while talking is wanted |
| **Assistant** | Know when you've stopped talking without a key; a voice that answers; barge-in | Deepgram Flux's end of turn, or a local voice-activity check; Aura-2 or a local voice behind `TextToSpeech`. Deepgram's Voice Agent API is a reference design for this, not a part to adopt |
| **iPhone, phone calls, more than one person** | Audio moving between devices and people | LiveKit: Swift client SDK, SIP, turn detector, a server and an agent worker. Its own ADR when that stage starts |
