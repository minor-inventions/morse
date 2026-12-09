# Speech out for Morse: local and cloud TTS, barge-in, echo cancellation, word timing (researched 2026-12-08)

Builds on the earlier notes (`Morse model providers at launch/tts.md`, 2026-11-25), which cover cloud
providers, prices, retention and the arena rankings. Those findings aren't repeated here. This file adds
detail on local TTS, how it fits with macOS, barge-in, echo cancellation, and word timing.

Method: web search and docs, about 35 tool calls, plus a read of Morse's `MorseAudio`
(`Recorder.swift`, `PlayedAudio.swift`), ADR 0018, `docs/research/wake-word.md`, `VISION.md` and
`docs/PLAN.md`. Nothing was installed or run. No mic was opened and no audio played. The only local
command was `say -v '?'`, which lists 186 installed voices. **No number below was measured on this Mac.**
Vendor numbers say so. UNVERIFIED marks anything that comes from prior knowledge or a single weak source.

---

## 0. Bottom line for Morse

1. **Default local voice: FluidAudio, which Morse already depends on (0.18.4 pinned).** Use Kokoro-82M
   (KokoroAne v3 on macOS 15+) for quality. Use PocketTTS or Phonon 31m when audio has to start
   immediately. No new dependency and no network. Kokoro needs about 40-55 ms for 3 s of audio on an M5
   Pro (vendor figure). Synthesize one sentence at a time while the LLM streams. **Apple
   AVSpeechSynthesizer is the zero-download fallback.** It is the only local option with real per-word
   markers.
2. **Word timing:** Apple gives it. Kokoro gives it in Python (English only), but FluidAudio doesn't
   document it. Most other local models give none. In the cloud, ElevenLabs gives characters, Cartesia
   gives words and phonemes, and Inworld gives words, phonemes and visemes. OpenAI and Deepgram Aura give
   none. **The plan that works with every engine:** run sentence-level sync from the playback clock,
   estimate words inside each sentence from character or syllable counts, and use real marks when the
   engine has them. Forced alignment with Parakeet, which Morse already has, is an optional upgrade.
3. **Barge-in means the mic is open while Morse talks. That needs echo cancellation, or headphones, or
   both.** On macOS the practical AEC is Apple's voice processing (VPIO) through AVAudioEngine. It has
   real costs: other audio gets ducked, the input format becomes multi-channel at 44.1 kHz, gain shifts,
   it misbehaves when input and output are different devices, and it adds about 1-3 s of startup.
   Because of these costs, **turn it on only for a spoken-answer turn and never for the all-day wake
   listener.** The owner's Mac mini has no built-in mic, so its mic and speaker are always different
   devices. That is the worst case for VPIO. Test it there first.
4. **Interruption policy (copy LiveKit/Pipecat, done locally):** VAD on the echo-cancelled mic. Stop
   playback within about 200 ms only after 300-500 ms of speech, or 2+ words from a quick partial
   transcript. If nothing follows in about 2 s, treat it as a false interruption and resume. While
   speakers are in use without AEC, accept only the ⌥Space key or the wake word as a barge-in.
5. **Architecture:** a `TextToSpeech` protocol in a new `MorseVoice` target, mirroring `SpeechToText`.
   **One audio owner** (an `AudioIO` actor) holds a single AVAudioEngine for input and output. That is
   the only way Apple's AEC gets a reference signal. The recorder, the wake listener and the speaker
   become clients of it. This needs an ADR, because it changes module boundaries and adds a
   playback/AEC mode.

---

## 1. Local TTS on the Mac

### 1a. Apple AVSpeechSynthesizer (system voices)

**Findings**
- Available since macOS 10.14. `speak(_:)` plays through the system. `write(_:toBufferCallback:)` returns
  `AVAudioBuffer`s so the app can play them itself, for example into its own AVAudioEngine. That matters
  for AEC (section 4). `write(_:toBufferCallback:toMarkerCallback:)` also returns
  `AVSpeechSynthesisMarker`s. Markers (class: macOS 13+) come in word, sentence, paragraph, phoneme and
  bookmark types. Each has a `textRange` and a `byteSampleOffset` into the audio. That is exact word
  timing, aligned to samples. —
  [AVSpeechSynthesizer](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer),
  [AVSpeechSynthesisMarker](https://developer.apple.com/documentation/avfaudio/avspeechsynthesismarker)
- With `speak(_:)`, the delegate's `willSpeakRangeOfSpeechString` gives word ranges as they play. — same
  docs (delegate protocol).
- Enhanced and Premium voices (quality enum since iOS 16 / macOS 13) are usable by third-party apps once
  the user downloads them. Each is over 100 MB. No API lists voices that are available but not yet
  downloaded, and no documented way opens the download pane.
  `AVSpeechSynthesizer.availableVoicesDidChangeNotification` fires after a download. —
  [WWDC23 10033](https://developer.apple.com/videos/play/wwdc2023/10033/),
  [forum 758460](https://developer.apple.com/forums/thread/758460),
  [Ben Dodson](https://bendodson.com/weblog/2024/04/03/using-your-personal-voice-in-an-ios-app/)
- **Siri voices are not available** to AVSpeechSynthesizer. A forum answer says Apple locked them so apps
  can't impersonate Siri. That answer is from the iOS 15 era, and macOS is UNVERIFIED but believed the
  same. — [forum 682438](https://developer.apple.com/forums/thread/682438)
- **Personal Voice** (macOS 14+): `requestPersonalVoiceAuthorization` shows a system prompt (TCC
  `kTCCServiceVoiceBanking`). Without it, synthesis fails with "Caller does not have
  kTCCServiceVoiceBanking access". Developers report that **the buffer callback refuses Personal
  Voices**: the log reads "Cannot use AVSpeechSynthesizerBufferCallback with Personal Voices, defaulting
  to output channel". So Personal Voice can only play through the system output. Morse couldn't route it
  through its own engine or put it under AEC. Apple's SLA restricts Personal Voice to "personal,
  non-commercial use". That fits Morse, which is free and MIT, but the forum guidance isn't from Apple
  staff. — [forum 757828](https://developer.apple.com/forums/thread/757828),
  [forum 736148](https://developer.apple.com/forums/thread/736148),
  [forum 812285](https://developer.apple.com/forums/thread/812285)
- An app can also *provide* a system voice via `AVSpeechSynthesisProviderAudioUnit`, for example to
  expose Kokoro to every app. That's a curiosity, not needed. —
  [Creating a custom speech synthesizer](https://developer.apple.com/documentation/avfaudio/creating-a-custom-speech-synthesizer)

**Inferences**
- Apple voices are the only local option with true streaming plus word marks plus zero download (a
  compact voice is always present). Time to first audio is probably tens of ms (UNVERIFIED, not
  measured). Premium voices sound decent but clearly below Kokoro-class neural voices (UNVERIFIED; needs
  a listening test).
- Use them as the fallback and for "Morse is downloading its voice" moments. Don't offer Personal Voice
  in v1: it needs a permission prompt and bypasses Morse's audio graph, which breaks AEC and barge-in
  timing.

### 1b. FluidAudio TTS (Swift, CoreML; already a Morse dependency)

| Backend | Facts (FluidAudio README/docs) |
|---|---|
| Kokoro-82M | Parallel (non-streaming) synthesis. SSML, custom lexicon and IPA overrides. EN/ES/FR/HI/IT/JA/PT/ZH. CoreML G2P, so "no GPL". 24 kHz mono |
| KokoroAne v3 (macOS 15+) | **36-54 ms median for 3.05-3.68 s of audio on an M5 Pro**, which excludes text processing and first-load compile. Mixed CPU/ANE/GPU |
| PocketTTS (Kyutai port) | Autoregressive with 80 ms frames. Docs say audio starts **~80 ms after prefill**. Voice cloning from 1-30 s. CoreML loads `.cpuAndGPU` because ANE fp16 causes artifacts. CoreML benchmark "planned". Weights CC-BY-4.0 |
| Phonon 31m (Gradium) | Apache-2.0, PocketTTS recipe, 103 voices, English text normalizer, ~171 MB, **~20x real time on the ANE**, macOS 15+ |
| Paradee 8M (beta) | Kokoro distilled to 8M, 11 MB int8, ~100x real time on CPU, English, 4 voices |
| Chatterbox (beta) | Multilingual 520M (18 languages). Nano 110M (English, `[laugh]` tags). No speed given |

Sources: [FluidAudio README](https://github.com/FluidInference/FluidAudio),
[PocketTTS docs](https://docs.fluidinference.com/tts/pocket-tts),
[Kokoro docs](https://docs.fluidinference.com/tts/kokoro),
[kokoro-82m-coreml card](https://huggingface.co/FluidInference/kokoro-82m-coreml) (M4 Pro: CoreML
matches MLX speed with 55% less peak RAM; MLX pipeline ~6.4x RTFx on one short test).

- The README contradicts itself: "TTS currently supports American English only" against the
  multilingual lists. An older (0.7.x) README said the TTS product pulled in GPL ESpeakNG. The current
  README says Kokoro and PocketTTS have no GPL dependencies. **Check the license before shipping.**
- **No word timestamps are documented** for any FluidAudio TTS backend. Kokoro's duration predictor
  computes per-phoneme durations internally, so they could probably be exposed (UNVERIFIED; it would
  need a FluidAudio change or a PR).

### 1c. Open-weight models runnable on a Mac (Python/MLX/ONNX)

| Model | Size | License (weights) | Streaming | Mac speed (source) | Word timings | Notes |
|---|---|---|---|---|---|---|
| **Kokoro-82M** v1.0 | 82M, ~330 MB | Apache-2.0 | Sentence-chunked (generator per segment) | mlx-audio ~22x RT on M4 Max ([vllm-mlx bench](https://vllm-mlx.is-a.dev/benchmarks/audio/)). ONNX RTF ~0.12-0.14 on M4 Pro CPU ([Supertonic card](https://huggingface.co/Supertone/supertonic)). CoreML 30 s in 379 ms on a Mac Studio ([mattmireles](https://huggingface.co/mattmireles/kokoro-coreml)) | **Yes, English only**: `KPipeline` results carry `tokens[].start_ts/end_ts`, sometimes None ([Kokoro-FastAPI fix](https://code.amethyst.name/public-mirrors/Kokoro-FastAPI/commit/88f19d775129747129911e35ad61efddee31cdd9), [Replicate note](https://replicate.com/siegerts/kokoro-tts-82m)) | Arena rank 68/106. Python `kokoro` uses misaki plus espeak-ng (GPL) fallback, UNVERIFIED for the current version |
| **Kyutai Pocket TTS** | ~100M | Code MIT. Weights CC-BY-4.0 (some voices NC) | Yes | **~6x RT on MacBook Air M4 CPU; ~200 ms to first chunk** ([repo](https://github.com/kyutai-labs/pocket-tts)) | Not official. Fork `pocket-tts-timestamped` adds them | `pip install pocket-tts`. EN/FR/DE/PT/IT/ES/NL. Cloning (consent rule) |
| **Supertonic** (2 / 3) | 66M (v2), 99M (v3, 31 languages) | OpenRAIL-M (v2 card). v3 UNVERIFIED | Not documented | **Vendor: RTF 0.012-0.015 on M4 Pro CPU (2-step)**, 0.018-0.023 (5-step) ([card](https://huggingface.co/Supertone/supertonic)). Independent CPU RTF 0.12 (2-step) ([report](https://raw.githubusercontent.com/gauravvij/kokoro-tts-vs-supertonic-3-tts/main/results/benchmark_report.md)) | Not documented | `pip install supertonic` ([Better Stack guide](https://betterstack.com/community/guides/ai/supertonic-3)). ONNX. Fastest small model on paper |
| **Kyutai TTS 1.6B** (`kyutai/tts-1.6b-en_fr`) | 1.8B real | CC-BY-4.0 | **Streams text in** (starts after a few words) | MLX script exists (`scripts/tts_mlx.py --quantize 8`). No Mac latency published. Audio lags text by 1.28 s by design ([card](https://huggingface.co/kyutai/tts-1.6b-en_fr), [DSM repo](https://github.com/kyutai-labs/delayed-streams-modeling)) | Kyutai lists **timestamps** as a DSM capability ([kyutai.org/tts](https://kyutai.org/next/tts)) | Basis of Unmute. EN/FR. Too heavy for base Macs (UNVERIFIED) |
| **Qwen3-TTS** 0.6B / 1.7B (Jan 2026) | 0.6-1.7B | Apache-2.0 | Yes: 97 ms first packet (0.6B), 101 ms (1.7B) on GPU | No Mac numbers. mlx-audio: `mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit` | No | Cloning, voice design. ([Cekura roundup](https://www.cekura.ai/blogs/open-source-tts), [mlx-audio](https://github.com/Blaizzy/mlx-audio)) |
| **Soprano 1.1** | 80M | Apache-2.0 (per roundup) | — | Picovoice: 1,702 ms first token on Ryzen (setup unclear) | No | mlx: `mlx-community/Soprano-1.1-80M-bf16` |
| **Kitten TTS** nano/micro/mini 0.8 | 15-80M, nano INT8 42 MB | Apache-2.0 | No | Slow first token in Picovoice (10.5 s, flagged) | No | Tiny, CPU-only. mlx ids `mlx-community/kitten-tts-*-0.8` |
| **NeuTTS Air / Nano** (Neuphonic) | 0.7B / smaller, GGUF | Air: Apache-2.0 *or* NeuTTS Open License (sources conflict). Nano: NeuTTS Open License 1.0 | GGUF only | RTF 0.34-0.39 on M4 Pro CPU, Q8 GGUF (Supertone's table) | No | Cloning. Licence murky |
| **Sesame CSM-1B** | 1B | Apache-2.0 (UNVERIFIED) | Not really | mlx `mlx-community/csm-1b`. No numbers | No | Conversational, needs context audio |
| **Orpheus 3B** | 3B | Apache-2.0 on a Llama-3.2 base (UNVERIFIED) | Yes, ~200 ms on GPU | llama.cpp path. No Mac numbers | No | Humanness 88 (Vapi). Too heavy for a loop on 16-24 GB alongside an LLM |
| **Dia 1.6B / Dia2 1-2B** | 1.6-2B | Apache-2.0 (Dia2 card says research/edu) | Dia2: yes | Dia 1.6B ran on M2 Pro 16 GB (HN) | No | Dialogue, not for agents |
| **Chatterbox / Turbo** (Resemble) | 350-500M | MIT | Not in OSS | Picovoice: 48 s first token on CPU (flagged) | No | One roundup says retired Aug 2026 (UNVERIFIED) |
| **F5-TTS** | 335M | CC-BY-NC (UNVERIFIED) | No | — | No | Non-commercial. Skip |
| **Fish OpenAudio S1-mini** | 0.5B | **CC-BY-NC-SA-4.0** ([card](https://huggingface.co/fishaudio/s1-mini)) | — | — | No | Non-commercial. Skip. (mlx has "fish-audio-drama-3-4bit") |
| **Piper** | 15-60M | piper1 is **GPL-3.0** now. Voice licenses vary | Yes | Real time on a Raspberry Pi | Phoneme durations internal | GPL rules it out of an MIT app binary |
| **VibeVoice Realtime 0.5B** (Dec 2025) | 0.5B | MIT, "research only" on card | Yes, ~300 ms | Someone ported it to Swift | No | Microsoft pulled earlier VibeVoice once |
| **Voxtral TTS 4B** (Mar 2026) | 4B | CC (variant unclear) | Chunked | mlx `mlx-community/Voxtral-4B-TTS-2603-mlx-bf16` | No | Big |
| **CosyVoice 3 0.5B** | 0.5B | Apache-2.0 (academic disclaimer) | Bi-directional, 150 ms | — | No | — |

Picovoice's open-source TTS benchmark (Ryzen 7 5700X; latency hardware unspecified) gives first-token
times: Pocket-TTS 1,713 ms, Piper 1,720 ms, Soprano 1,702 ms, Supertonic-2 2,612 ms, Kokoro 3,658 ms,
Kitten Nano 10,483 ms. These don't match the vendors' Mac figures. Picovoice sells a competitor (Orca),
and its harness feeds LLM tokens, so treat its numbers with suspicion. —
[Picovoice TTS benchmark](https://picovoice.ai/docs/benchmark/tts/)

Newer mlx-audio entries I didn't look into: ZONOS3-Mini (streaming), MisoTTS, OmniVoice, Ming-3.0 TTS
Tiny, VoxCPM2, MOSS-TTS-Nano 100M, Maya2, Reverb, KugelAudio, Higgs Audio v3. —
[mlx-audio README](https://github.com/Blaizzy/mlx-audio)

**Inferences**
- For a ~1 s "answer starts speaking" budget, small models (Kokoro, Pocket/Phonon, Supertonic, Paradee)
  are the only realistic local choice while a local LLM also runs on 16-24 GB. The 1B+ models
  (Kyutai 1.6B, Orpheus, CSM, Qwen3 1.7B, Voxtral) compete with the LLM for GPU and memory.
- Licenses that are clean for shipping in an MIT app: Kokoro (Apache), Phonon (Apache), Kitten
  (Apache), Soprano (Apache), Qwen3-TTS (Apache). PocketTTS and Kyutai are CC-BY (attribution only).
  Excluded: Piper (GPL), F5, Fish S1-mini and XTTS (NC).

### 1d. Benchmark candidates for this Mac (pip, no account)

Run these in a fresh venv. They don't touch the mic. Running them plays nothing unless `--play` is given.

1. **Kokoro-82M via mlx-audio**: `pip install -U mlx-audio`, then
   `mlx_audio.tts.generate --model mlx-community/Kokoro-82M-bf16 --text "..." --voice af_heart --lang_code a`
   (add `--stream` to measure time to first chunk). This is the closest Python stand-in for FluidAudio's
   Kokoro. To get word timestamps on the same model, `pip install kokoro soundfile` and use
   `KPipeline(lang_code='a')` with `hexgrad/Kokoro-82M`. It may need `brew install espeak-ng` for
   out-of-dictionary words (UNVERIFIED).
2. **Kyutai Pocket TTS**: `pip install pocket-tts`, then `pocket-tts generate` (model `kyutai/pocket-tts`;
   the built-in voices need no login, and only cloning weights are gated). This is the streaming
   baseline, with a published M4 reference point (~200 ms first chunk, 6x RT on a MacBook Air M4).

Optional third: `pip install supertonic` (`from supertonic import TTS; TTS(auto_download=True)`), to
check Supertone's 0.012 RTF claim against Kokoro on the same M4 Pro.

The fair comparison for Morse is still FluidAudio in Swift (KokoroAne, PocketTTS, Phonon). That would
mean a small `speech-bench`-style tool in `Tools/` rather than Python.

---

## 2. Cloud TTS: who gives word or character timestamps in the stream

| Provider | Timing in stream | How |
|---|---|---|
| **ElevenLabs** | Yes, **per character** | WebSocket `stream-input` returns `alignment` (original text) and `normalizedAlignment` with `chars`, `charStartTimesMs`, `charDurationsMs` per audio chunk. HTTP `/stream/with-timestamps` also works. — [WS ref](https://elevenlabs.io/docs/api-reference/text-to-speech/v-1-text-to-speech-voice-id-stream-input), [stream with timestamps](https://elevenlabs.io/docs/api-reference/text-to-speech/stream-with-timestamps) |
| **Cartesia** | Yes, **words plus phonemes** | WebSocket `add_timestamps` (words: `word_timestamps{words,start,end}`), `add_phoneme_timestamps`, `use_normalized_timestamps`. Pipecat: the WS service gives word timestamps and HTTP doesn't. — [WS ref](https://docs.cartesia.ai/api-reference/tts/websocket), [Pipecat](https://docs.pipecat.ai/server/services/tts/cartesia) |
| **Inworld TTS-2 / Flash** | Yes, **word (with phonemes and visemes) or character** | `timestampType: WORD/CHARACTER`. `timestampTransportStrategy: SYNC` sends them with each chunk and costs a little TTFA. `ASYNC` trails them. — [docs](https://docs.inworld.ai/tts/capabilities/timestamps) |
| **AssemblyAI TTS-1**, **Soniox** | Yes (words in ms; characters) | — [AssemblyAI](https://www.assemblyai.com/blog/tts-word-timestamps), [Soniox](https://soniox.com/text-to-speech/features/timestamps) |
| **Deepgram Aura-2** | **No** word timestamps found for TTS. Flux word timing is STT | — [Deepgram TTS docs](https://developers.deepgram.com/docs/streaming-text-to-speech) |
| **OpenAI** `gpt-4o-mini-tts` / `tts-1` | **No**: audio only. Long-standing feature request | — [community request](https://community.openai.com/t/timestamped-captions-for-tts-api-feature-request/538339), [API ref](https://developers.openai.com/api/reference/resources/audio/index.html) |
| **Google Cloud TTS** | Only **SSML `<mark>` timepoints** (`enableTimePointing: [SSML_MARK]`, v1beta1), not automatic words. Chirp 3 HD's SSML tag list doesn't include `<mark>`, so likely not for the best voices (UNVERIFIED) | — [synthesize v1beta1](https://docs.cloud.google.com/text-to-speech/docs/reference/rest/v1beta1/text/synthesize), [release notes](https://docs.cloud.google.com/text-to-speech/docs/release-notes) |

Gemini TTS, Azure and Polly weren't checked this pass. From prior knowledge, which is UNVERIFIED: Azure
has a `WordBoundary` event with offsets and visemes, and Polly has speech marks (word, sentence, viseme)
as a separate request.

**Inference:** if Morse's drawing overlay needs real word sync with a cloud voice, ElevenLabs, Cartesia
and Inworld are the ones to support first. OpenAI, the most common key, needs the estimation fallback
(section 5).

---

## 3. Barge-in: how voice agent frameworks handle it

**Findings**
- **LiveKit Agents** (Python ≥1.5, Node ≥1.2). Interruption `mode` is either `"adaptive"` (the default
  on LiveKit Cloud or in dev mode, when a VAD exists) or `"vad"`. Defaults: `interruption.min_duration`
  0.5 s, `resume_false_interruption = True`, false-interruption timeout 2.0 s (after a pause, if the
  user said nothing meaningful, the agent resumes). `interruption.enabled=False` makes the agent
  uninterruptible. — [tuning](https://docs.livekit.io/agents/logic/turns/tuning/),
  [adaptive](https://docs.livekit.io/agents/logic/turns/adaptive-interruption-handling/)
- The **adaptive model** is an audio encoder plus CNN on the first few hundred ms of user speech
  (onset, prosody). Inference ≤30 ms, median 216 ms of audio needed. Detects true barge-ins faster than
  VAD in 64% of cases. 86% precision and 100% recall at 500 ms overlap. **Rejects 51% of VAD barge-ins**
  (backchannels like "mm-hmm", noise). It **runs in LiveKit Cloud**, not locally (40k free inferences a
  month for local dev), so it **isn't usable for Morse** under its privacy rules. The post doesn't say
  how echo is handled. — [LiveKit blog](https://livekit.com/blog/adaptive-interruption-handling)
- **Pipecat**: `interruption_strategies` such as `MinWordsInterruptionStrategy(min_words=3)` require N
  transcribed words before interrupting, which filters out "uh-huh". The first strategy that returns true
  wins. VAD on the user aggregator. Smart Turn (an end-of-turn model on the last 8 s after a 0.2 s VAD
  pause) decides *end* of turn, not interruptions. Krisp VIVA does interruption prediction. "User input
  muting" filters can ignore the user while the bot speaks. —
  [interruption strategies](https://docs.pipecat.ai/server/utilities/interruption-strategies),
  [user turn strategies](https://docs.pipecat.ai/server/utilities/user-turn-strategies),
  [interruptions](https://docs.pipecat.ai/pipecat/fundamentals/interruptions)
- In both frameworks, an interruption means: stop playback now, flush queued TTS audio, cancel the
  in-flight LLM and TTS requests, and **truncate the conversation history to what was actually heard**.
  That last step is why word or sentence timing of playback matters beyond animation (UNVERIFIED as to
  exact internals; it matches LiveKit's documented "agent transcript synchronized to playback").
- **The real-world failure is the echo loop.** Users report the ChatGPT Mac app's voice mode cut itself
  off after 2-3 words on speakers, fixed by headphones or lower volume. OpenAI retired voice in the Mac
  app on 2026-01-15. — [OpenAI forum](https://community.openai.com/t/voice-mode-not-working-in-mac-app-cutting-off/1245791),
  [9to5Mac](https://9to5mac.com/2025/12/19/chatgpt-voice-mode-retiring-on-macos-app/)

**What this means for Morse**
- Barge-in by voice needs the **mic open while Morse speaks**. Under the privacy rule that is fine as
  long as it counts as part of the user's request: the user asked a question, and the turn isn't over
  until the answer ends plus a short window. The ● and the orange dot stay on. It should be written down
  in an ADR as an extension of the "while the user has asked" rule, the same way ADR 0018 extended it for
  the wake word.
- Proposed local policy:
  1. **Always-safe interrupts:** ⌥Space (tap or hold) and Esc stop speech instantly. This works with no
     AEC, so ship it first.
  2. **Voice barge-in only when AEC is active or headphones are the output.** Silero VAD (already in
     FluidAudio) on the echo-cancelled mic. Duck Morse's own volume about 50% on the first 150 ms of
     speech, and stop fully at 400 ms of speech, or when Parakeet's partial shows 2+ words.
  3. **False interruption:** if nothing intelligible follows within ~1.5-2 s, un-duck and resume from
     the sentence that was cut. That's cheap with sentence-by-sentence synthesis.
  4. On built-in speakers without working AEC, voice barge-in is off and only the key or wake word stops
     speech. The wake word detector must ignore Morse's own voice. Without AEC, Morse saying "Morse"
     could wake itself, so mute the wake detector while speaking, or require AEC.
- **Truncation:** keep a playback clock and record per sentence what was played, so the agent's
  history matches what the user heard.

---

## 4. Echo cancellation on macOS with the mic open during playback

### Options

| Option | How | Pros | Cons |
|---|---|---|---|
| **AVAudioEngine voice processing** | `engine.inputNode.setVoiceProcessingEnabled(true)` (macOS 10.15+). It also enables VP on the output node, and **Morse's TTS must play through that same engine** so VPIO has the reference | Apple's AEC, the one FaceTime uses (UNVERIFIED that it's identical). Noise suppression and AGC. No dependency | Ducking, format changes, gain shift, device-mismatch failures, startup cost (below) |
| **VoiceProcessingIO AudioUnit directly** (`kAudioUnitSubType_VoiceProcessingIO`) | AudioToolbox, à la aurioTouch | One developer had it work reliably on iOS and macOS where AVAudioEngine VP gave "occasional issues" | More C-level code. On macOS it reportedly accepts only 44.1 kHz (one report). Init order matters ([OpenAI forum notes](https://community.openai.com/t/audio-notes-for-openai-realtime-on-apple-platforms/1108404)) |
| **WebRTC AEC3 (software)** | Via the LiveKit Swift SDK (`AudioProcessingOptions` `.software` echo cancellation; `.automatic` prefers Apple VPIO) or a standalone extraction | Independent of Apple's device quirks. Reference signal under app control | LiveKit's SDK is a large dependency built around WebRTC rooms. Its manual rendering mode feeds app audio but doesn't play. Standalone AEC3 has no maintained Swift package (only [EitanWong/AEC3](https://github.com/EitanWong/AEC3), C++, no releases, abseil dependency). Must line up playback and mic clocks itself |
| **Headphones** | — | Perfect, free | Users forget. AirPods' mic drops to HFP quality (UNVERIFIED for macOS 26) |
| **Half-duplex** (mic deaf while speaking) | — | Trivial | No voice barge-in |

LiveKit Swift SDK details: AVAudioEngine-based. Echo cancellation, NS and AGC each `.automatic` /
`.platform` (VPIO) / `.software` (WebRTC). `setPlatformVoiceProcessingAllowed(false)` restarts the engine
and falls back to software. `isVoiceProcessingBypassed` can be toggled at runtime. Ducking options:
`isAdvancedDuckingEnabled` and `duckingLevel` `.default/.min/.mid/.max`, with the SDK defaulting to
minimal. Warning in their docs: VPIO mute "may act as an app-wide mute for other AVAudioEngine instances
that use the mic". A community report says v2.12.0 regressed AEC so the agent heard itself, and pinning
2.11.0 fixed it. — [client-sdk-swift Docs/audio.md](https://github.com/livekit/client-sdk-swift/blob/main/Docs/audio.md),
[community thread](https://community.livekit.io/t/ios-aec-persistent-issue-stuck-between-a-rock-and-a-hard-place/1785)

### Known pitfalls of Apple VP on macOS (all from developer reports, not Apple statements, unless marked)

- **Ducking of other apps' audio** is on by default with VP. `AVAudioInputNode.voiceProcessingOtherAudioDuckingConfiguration`
  (macOS 14+) sets `enableAdvancedDucking` (ducks only while someone talks) and `duckingLevel`
  (min/mid/max). Even "min" ducks. There's no documented full off. Ducking can start as soon as the
  engine starts. Other audio in the *same* app can get quieter. VP output uses a separate volume control
  from normal playback. — [WWDC23 10235](https://developer.apple.com/videos/play/wwdc2023/10235/),
  [ducking config doc](https://developer.apple.com/documentation/avfaudio/avaudioinputnode/voiceprocessingotheraudioduckingconfiguration),
  [forum 664346](https://developer.apple.com/forums/thread/664346),
  [forum 829753](https://developer.apple.com/forums/thread/829753),
  [forum 721535](https://developer.apple.com/forums/thread/721535)
- **Gain shift:** Apple engineer: "A slight gain change is expected when enabling voice processing", and
  enabling VP on one IO node enables it on the other. — [forum 733733](https://developer.apple.com/forums/thread/733733)
- **Input format changes:** a mono 48 kHz mic becomes **5 channels, 44.1 kHz, deinterleaved** after
  enabling. AVAudioConverter then produced silence. Installing the tap *with a mono format* let the
  engine convert correctly. This matters for Morse's `Microphone`/`Resampler`, which read the format
  before the tap. — [forum 771530](https://developer.apple.com/forums/thread/771530),
  [forum 710151](https://developer.apple.com/forums/thread/710151)
- **Mismatched input/output devices** (aggregate device channel-count mismatch) cause VP to fail. That's
  exactly the Mac mini case: a USB, display or AirPods mic with display or other speakers. —
  [forum 810129](https://developer.apple.com/forums/thread/810129),
  [forum 772006](https://developer.apple.com/forums/thread/772006)
- **Startup:** `AudioComponentInstanceNew` takes 2-5 s with VP in one report. There's a crash when
  enabling VP right after engine start (macOS 13.3). `start()` can succeed while the engine immediately
  stops with a configuration change. — [forum 756760](https://developer.apple.com/forums/thread/756760),
  [forum 730489](https://developer.apple.com/forums/thread/730489),
  [forum 829753](https://developer.apple.com/forums/thread/829753)
- **AEC needs a moment to converge** before it suppresses well, so the first words of the first answer
  may leak. — [forum 829771](https://developer.apple.com/forums/thread/829771)
- **Other apps:** a recorder with VP enabled cut off Zoom's input. VP in several apps at once is a known
  question. — [forum 751100](https://developer.apple.com/forums/thread/751100)
- VP is tuned for speech. It changes the audio Parakeet and the wake model hear (NS, AGC). **Accuracy
  under VP must be re-measured** with `just eval`-style clips (UNVERIFIED effect size).

### Inferences for Morse
- **Don't run VP all day.** The wake listener (ADR 0018) would duck the user's music all day, shift mic
  gain, and change what the wake model was trained on. Run the wake listener and dictation on the plain
  input as today. Switch the shared engine into VP only for a spoken-answer turn. Budget for the
  switch's cost (engine reconfigure, which may be 100s of ms to seconds, UNVERIFIED on M4). Options:
  pre-warm VP when the LLM call starts, since the first audio is at least ~500 ms away anyway. Or keep
  VP enabled but `isVoiceProcessingBypassed = true` outside answers. Whether bypass also stops ducking is
  UNVERIFIED and must be tested.
- Set `voiceProcessingOtherAudioDuckingConfiguration = (enableAdvancedDucking: true, duckingLevel: .min)`
  on macOS 14+. Morse's own speech is the "voice", so it's arguably *right* to duck music while Morse
  talks.
- Test matrix: (MacBook built-in mic + speakers) is likely the best case, the same device FaceTime is
  tuned for. Mac mini + USB mic + display speakers is the likely worst case (mismatch). AirPods is easy.
  External speakers at high volume.
- Fallback when VP fails or the devices mismatch: half-duplex plus key-only interrupt, with a one-line
  hint: "Use headphones to interrupt by voice."
- WebRTC AEC3 is the escape hatch if Apple's VP is unusable on mismatched devices. It needs an ADR
  (new dependency) and likely the LiveKit SDK, or a vendored C++ build.

---

## 5. Word and phoneme timing for syncing the overlay to speech

| Source | Granularity | Notes |
|---|---|---|
| AVSpeechSynthesizer | word, sentence, phoneme, bookmark, with sample offsets | `write(...toMarkerCallback:)` or the `willSpeakRange` delegate. Not with Personal Voice buffers |
| Kokoro (Python `kokoro`) | word start/end, English only | Not exposed by FluidAudio (UNVERIFIED if available internally) |
| Kyutai TTS 1.6B | timestamps (DSM) | Heavy model |
| Pocket TTS | none (fork adds words) | — |
| ElevenLabs / Cartesia / Inworld | char / word+phoneme / word+phoneme+viseme | Streamed with the audio |
| OpenAI / Deepgram Aura / most local models | none | — |

**Techniques when the engine gives nothing**
1. **Sentence-level from the playback clock (exact).** Synthesize sentence by sentence. Each chunk's
   start is known on the output timeline (`AVAudioPlayerNode` `lastRenderTime` /
   `playerTime(forNodeTime:)`). That's enough for "show item 2 when sentence 2 starts", which is most of
   what an overlay needs.
2. **Within-sentence estimate:** spread the chunk's real duration over its words in proportion to
   syllables or characters, with fixed pause weights for commas and periods. Error is typically tens to
   ~150 ms (UNVERIFIED; easy to measure against Apple's markers as ground truth).
3. **Energy envelope:** low-pass the RMS of the outgoing audio. It's good for mouth or pulse animation,
   and word gaps show as dips.
4. **Forced alignment after synthesis:** run Parakeet (already in Morse) on the TTS output. FluidAudio
   Parakeet returns token timings (UNVERIFIED for the current API). Or use a CTC aligner (Qwen3-ForcedAligner
   in mlx-audio, MMS). Synthesized audio is clean, so alignment is easy. It costs ~tens of ms per
   sentence on the ANE, which is fine since synthesis runs ahead of playback.
5. **Bookmarks:** for "point at X when I say X", insert a marker in the text. Apple has bookmark
   markers. Elsewhere, split the sentence at the marker and start the overlay at the chunk boundary.

**Recommendation:** design the overlay API around **sentence/segment events plus optional word events**.
Use approach 1 everywhere and 2 or 4 when word precision matters. Never make an engine's word timings a
requirement.

---

## 6. Fit with Morse's architecture

**Current state (read from the repo):** `MorseAudio/Recorder.swift` owns a lazily created `Microphone`
(its own `AVAudioEngine`, input only), kept warm because teardown costs ~200 ms. It taps at the device
format and resamples to 16 kHz mono via `Resampler` (AVAudioConverter). The `AudioSource` protocol
abstracts mic vs `PlayedAudio` (tests and live test). No playback exists. ADR 0018 (accepted) adds an
always-on LiveKit WakeWord listener (ONNX, macOS 14+), off by default. `docs/PLAN.md` plans a
`MorseVoice` target for "text-to-speech providers" with local "Kokoro, Apple voices" and cloud
"ElevenLabs, Cartesia, OpenAI".

**Proposed shape**
```swift
public protocol TextToSpeech: Sendable {
    var id: String { get }
    var streamsTextIn: Bool { get }       // Kyutai/ElevenLabs WS true; Kokoro false
    var givesWordTimings: Bool { get }
    func prepare() async throws           // load/compile models, open sockets
    /// One segment (sentence) in, audio chunks plus optional marks out. Cancel = stop synthesis.
    func speak(_ text: String, voice: VoiceID) -> AsyncThrowingStream<SpeechChunk, Error>
}
public struct SpeechChunk: Sendable { let pcm: [Float]; let sampleRate: Double; let marks: [SpeechMark] }
public enum SpeechMark: Sendable { case word(Range<String.Index>, at: Int), sentence(..., at: Int), bookmark(String, at: Int) }
```
- Engines: `AppleVoice` (AVSpeechSynthesizer.write with markers), `FluidKokoro`, `FluidPocket` / `Phonon`
  (all in `MorseVoice`, which may import FluidAudio, so **the guard in `scripts/guards.sh` must allow it,
  or put the FluidAudio TTS engines in `MorseSpeech`**). Cloud adapters live in `MorseModels`, where the
  network APIs must live per the guards.
- A **`Speaker`** (in MorseAudio) owns sentence queueing, the playback clock, interruption (stop and
  flush in <50 ms), resume-after-false-interrupt, and "what was heard" for history truncation.
- **The silence rule mirrored:** never send empty or whitespace text to a TTS engine (models babble).
  A cheap guard and test.

**One audio engine or several?**
- Apple's AEC only works if playback and capture go through the same VP IO unit. So once barge-in
  exists, **the speaker and the mic must share one AVAudioEngine**. Today's design (Recorder owns a
  private input engine, and the LiveKit WakeWord package presumably takes buffers or runs its own
  capture, UNVERIFIED) would give three engines. Several engines on the same mic work without VP, but
  forum reports say VP mute and VP itself can act app-wide and affect other engines.
- Proposal: an **`AudioIO` owner** (one AVAudioEngine, one input tap) that fans out 16 kHz mono frames
  to subscribers: the wake detector (rolling 2 s buffer), the recorder (take), the barge-in VAD. It has
  an output graph (`AVAudioPlayerNode` → main mixer) for `Speaker`. Modes: `listen` (plain input, used
  for wake and dictation, exactly today's behaviour) and `converse` (VP on, ducking min/advanced,
  barge-in VAD on). The existing `AudioSource` protocol already fits as the input side. `PlayedAudio`
  keeps working for tests. Feed the LiveKit WakeWord model from this tap rather than letting it open
  the mic itself (check its Swift API).
- Keep the engine warm, as today. Mode switches (VP on/off) restart the IO unit, so measure that cost,
  and start the switch when the LLM request is sent, not when the first audio arrives.
- **Ducking:** while Morse speaks, other audio is ducked by VP (in converse mode) or by Morse
  (lowering nothing; macOS has no public API to duck other apps without VP, UNVERIFIED). That's
  acceptable and probably desired. During dictation and wake listening, nothing should be ducked, which
  is today's behaviour and another reason to keep VP off in `listen`.
- **Privacy wording:** "the mic stays open while Morse answers, so you can interrupt; it closes when the
  answer ends (plus N s)". The pill and mark need a "speaking" state (ADR 0011 via `concept-loop`).
- **Speed:** the metric becomes "end of user speech → first audio". Pieces: end-of-turn (pause 0.5-2 s
  or key release), Parakeet (~100-200 ms), LLM first sentence (cloud ~300-700 ms), TTS first chunk
  (Kokoro ANE ~50 ms local; cloud ~100-300 ms), plus the VP switch. That fits VISION's "spoken answer
  starts in under a second" only with key release (not pause) or a short pause, a fast LLM, and local
  or fast-cloud TTS. Measure it with a `just live-test`-style harness, using `PlayedAudio` in, and the
  output tapped rather than played.

**ADRs this would need:** a speech-out ADR (engines, protocol, local default, which cloud providers and
what text leaves the Mac). An audio-ownership/AEC ADR (one engine, VP in converse mode only, the mic
open during answers as an extension of the privacy rule). Model downloads per ADR 0014.

---

## 7. Comparison table

TTFA = time to first audio. RTF = compute time / audio time (lower is faster). Mac numbers are vendor or
third-party figures, none measured here. Quality is relative and mostly from the earlier notes' arena
and Humanness data, or UNVERIFIED.

| Option | Local/cloud | TTFA | RTF on M-series | Quality | Streaming | Word timings | License / cost | Size |
|---|---|---|---|---|---|---|---|---|
| Apple AVSpeechSynthesizer (Premium/Enhanced) | Local (system) | tens of ms (UNVERIFIED) | n/a (system) | Fair to good; below neural (UNVERIFIED) | Yes (buffers) | **Yes** (word/sentence/phoneme markers) | Free; Personal Voice personal-use only | Built-in; premium voices >100 MB each, user downloads |
| Kokoro-82M via FluidAudio (KokoroAne v3) | Local | ≈ sentence synth time: ~40-55 ms per 3 s of audio + text processing (M5 Pro, vendor) | ~0.015 (M5 Pro, vendor) | Arena #68/106; good for size | Per sentence | Not exposed | Apache-2.0; free | ~330 MB (UNVERIFIED for CoreML bundle) |
| Kokoro-82M via mlx-audio / ONNX | Local (Python) | not published | ~0.045 (22x, M4 Max); ONNX 0.12-0.14 (M4 Pro CPU) | same | Per segment | **Yes**, English (`kokoro` pkg) | Apache-2.0 | ~330 MB |
| PocketTTS via FluidAudio / `pocket-tts` | Local | ~80 ms after prefill (FluidAudio); ~200 ms first chunk (Kyutai, M4 Air CPU) | ~0.17 (6x RT, M4 Air CPU) | Good, cloning | **Yes**, 80 ms frames | No (fork adds) | Code MIT; weights CC-BY-4.0 | ~100-155M params |
| Phonon 31m (Gradium) via FluidAudio | Local | not published | ~0.05 (20x, ANE) | UNVERIFIED | PocketTTS recipe (likely yes) | No | Apache-2.0 | ~171 MB |
| Paradee 8M (beta) | Local | not published | ~0.01 (100x, CPU) | Below Kokoro (distilled) | — | No | per Kokoro (Apache) | 11 MB |
| Supertonic 2/3 | Local (ONNX) | not published | 0.012-0.015 (M4 Pro CPU, vendor); 0.12 independent | UNVERIFIED | Not documented | No | OpenRAIL-M (v2) | 66-99M params |
| Kyutai TTS 1.6B | Local (MLX) | ≥1.28 s text→audio offset by design (UNVERIFIED in practice) | not published | High | **Text in + audio out** | Yes (DSM) | CC-BY-4.0 | 1.8B |
| Qwen3-TTS 0.6B | Local (MLX) | 97 ms (GPU, vendor) | not published for Mac | High; cloning | Yes | No | Apache-2.0 | 0.6B |
| Orpheus 3B / CSM-1B / Dia | Local (heavy) | ~200 ms on GPU (Orpheus) | not published for Mac | High (Orpheus Humanness 88) | Orpheus yes | No | Apache-2.0 (Llama base for Orpheus, UNVERIFIED) | 1-3B |
| Piper | Local | fast | real time on a Pi | Fair | Yes | Internal only | **GPL-3.0** (excluded) | 15-60M |
| ElevenLabs v4 Turbo / Flash v2.5 | Cloud | ~190-200 ms measured (Coval) | n/a | Best (Elo ~1340) | WS text-in | **Chars** | $40/M chars | — |
| Cartesia Sonic 3.6 | Cloud | 128-292 ms measured | n/a | Elo ~1296 | WS, cancel by context | **Words + phonemes** | ~$49/M | — |
| Inworld TTS-2 Flash | Cloud | ~81 ms measured (Coval) | n/a | Elo ~1214 | WS | **Words + phonemes + visemes** | ~$10-15/M | — |
| OpenAI gpt-4o-mini-tts | Cloud | not independently measured | n/a | Outside arena top 20 | Audio out only (HTTP/SSE) | **No** | token-priced (~$12/M audio tokens) | — |
| Deepgram Aura-2 | Cloud | ~300 ms measured | n/a | Outside top 20 | WS | **No** | $30/M | — |
| Google Chirp 3 HD / Gemini TTS | Cloud | not measured | n/a | Gemini 3.8 Flash Elo ~1284 | Yes | SSML marks only (classic voices) | $16-30/M | — |

---

## 8. Gaps and what to measure next

- Nothing here was measured on the M4 Pro. Next: the two pip benchmarks in 1d (TTFA, RTF, peak RAM),
  then a Swift bench of FluidAudio Kokoro, PocketTTS and Phonon with first-load compile time reported
  separately.
- Apple VP on this Mac mini: does it work with the actual mic/speaker pair? Echo leak into Parakeet
  (does Morse's voice get transcribed?), mode-switch cost, ducking of Music, effect on `just eval`
  accuracy. This needs the mic and playback, so it's a hand test for Savi, not something an agent should
  run unprompted.
- Whether `isVoiceProcessingBypassed = true` also stops ducking.
- How the LiveKit WakeWord Swift package takes audio (its own engine or pushed buffers). That decides
  how easy the shared `AudioIO` is.
- FluidAudio: current TTS license (espeak or not), whether Kokoro's durations can be exposed as word
  timings, PocketTTS CoreML benchmarks.
- Listening tests: Apple Premium vs Kokoro vs PocketTTS vs Phonon for short spoken answers.
- Azure, Polly and Gemini TTS word-timing support not checked this pass.
