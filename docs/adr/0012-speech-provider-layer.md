---
status: accepted
date: 2026-12-07
deciders: [Savi]
area: [speech, network, dependencies]
related: [0003]
code: [Packages/MorseKit/Sources/MorseSpeech/]
note: "Accepted 2026-12-10 with the docs catch-up: Savi accepted ADR 0034 on 2026-12-09, which extends this one, and the code follows it (SpeechToText and the voice protocols, engines in MorseSpeech, a cloud voice with the user's own key in ADR 0033). No cloud speech-to-text engine is built yet. The body's \"Status: proposed\" is from when it was written."
---

# 12. Speech in and speech out are plug-ins; cloud ones connect straight from the Mac

Date: 2026-12-07. Status: **proposed**. Evidence: `docs/research/speech-providers.md`.

**Context.** Morse hears through Parakeet on the Mac. People will ask for cloud speech
engines (Deepgram, AssemblyAI, ElevenLabs, OpenAI), and the assistant stage will need a
voice that answers and something that knows when you've finished talking. LiveKit keeps
coming up as the way to wire all of that. We measured Deepgram against Parakeet on this
Mac and read both companies' current docs before deciding anything.

What the numbers said (Apple M4 Pro, home Wi‑Fi, ~114 ms average ping to Deepgram's
Sacramento site, 65 `say` clips, 5 runs each): Parakeet returns text 64 ms after you let
go (p50; 98 ms p90), Deepgram Nova-3 121 ms (207 ms p90). Accuracy on what Morse pastes
was within two points (79–81%). A cloud engine needs at least one round trip after the
last audio, and Parakeet needs none. Of the local models tried, Qwen3-ASR 1.7B and
Whisper large-v3-turbo were a few points more accurate and 6–7× slower after release;
Moonshine's streaming model shows words while you talk.

LiveKit doesn't run models. It moves audio between devices and people.

**Decision (proposed).**

1. **Two protocols, one per direction.** `SpeechToText` (exists) for speech in, and a
   `TextToSpeech` protocol for speech out when the assistant stage starts. A cloud engine
   is one file behind its protocol; the app never imports a vendor SDK. Streaming engines
   get two more calls on `SpeechToText`, added when the first one ships, not before:
   *start* (open the connection at key-down, send audio while the key is held) and
   *finish* (key release: tell the engine to finalize now, as Deepgram's `Finalize` does).
2. **Parakeet stays the default.** It's free, works offline, sends nothing, and was the
   fastest after release in our measurements. A cloud engine is something a user picks.
3. **Cloud engines are bring-your-own-key and connect straight from the Mac.** The user's
   key lives in the Keychain (as cleanup keys do, ADR 3). Morse opens the websocket to the
   provider itself. There's no Morse server in between: nothing to run, nothing that
   could see audio, no extra hop.
4. **Audio to a cloud engine is a new kind of network call.** It follows ADR 3's rules:
   off until the user picks the engine and adds a key; only while the key is held (or
   tapped on); only to the provider picked; the provider's no-retention flag is set in
   code when it has one (Deepgram: `mip_opt_out=true` on every request), and Settings
   says what that provider keeps when it doesn't. Logs keep provider, model and timings,
   never audio or text. Silence still never reaches a model: the loudness check runs
   before the connection is used. Each vendor added under this capability gets a line
   in this ADR, not a new ADR (research/model-providers.md, point 8).
5. **LiveKit is not part of Morse now.** It solves moving audio between devices and
   people: an iPhone talking to the Mac, phone calls over SIP, more than one person. Its
   agents run in a separate Python or Node worker process and, outside a developer
   console mode, need a LiveKit server (Cloud or self-hosted). Morse on one Mac has none
   of those problems. It gets its own ADR when a remote or multi-device stage starts,
   and would sit as a layer *beside* the providers above, not under them.

**Options this leaves open (no pick made here).**

- Which cloud engine ships first, if any: Deepgram Nova-3, Deepgram Flux, AssemblyAI,
  ElevenLabs Scribe, OpenAI. The bench (`just speech-bench`) can measure a new one once
  its codec exists.
- Who decides when the user is done talking in the assistant: the key release (as now),
  a local voice-activity check, or a provider's turn detector (Deepgram Flux's
  `EndOfTurn`, LiveKit's turn-detector model).
- Whether the assistant's voice is local (Kokoro, Apple) or cloud (Deepgram Aura,
  ElevenLabs, Cartesia), behind `TextToSpeech` either way.
- Whether to offer a second local engine next to Parakeet, behind the same protocol:
  - an **accurate** one that's slower after release: Whisper large-v3-turbo (444 ms,
    Swift via WhisperKit, 1.5 GB, but fewer code words right than boosted Parakeet) or
    Qwen3-ASR 1.7B (356 ms, most code words right, 9 GB of memory, no Swift path today);
  - a **streaming** one that shows words while you talk: Moonshine medium streaming
    (first words ~0.85 s in, 72 ms after release, official Swift package, misses more
    code words).
  Each is a download the user opts into; none changes the default.
  Settled for one: **Cohere Transcribe 2 Nano**, on MLX, is a second local engine the user
  can pick (ADR 0021, built in ADR 0030). It's the better hearer of code words and fast
  speech, not a streaming one.

**Consequences.** Each cloud engine costs the user a little per minute and needs their
network. Cloud engines can't beat local on release → text from this Mac, so their case
is accuracy, languages or a Mac too slow for Parakeet, and the research doc says where
that holds. A remote layer (iPhone, calls) is a separate, later decision; nothing here
blocks it.
