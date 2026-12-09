---
status: accepted
date: 2026-12-08
note: "Savi, 2026-12-08: Apple's voice isn't good enough; OpenAI and ElevenLabs first, then voices he picks; LiveKit compatible (ADR 0029); Morse picks the default voice; talking over Morse comes from voice models that handle it."
deciders: [Savi]
area: [speech, dependencies, privacy, network, performance]
supersedes: []
extends: [0012]
related: [0008, 0018, 0020, 0023, 0026, 0029]
code: [docs/research/assistant.md, research/assistant/tts-apple/, research/assistant/bench_tts.py, research/assistant/notes/speech-out.md]
---

# 27. Morse speaks answers through a replaceable voice: OpenAI and ElevenLabs first, never Apple's by default

Status: **accepted** (Savi, 2026-12-08). Research:
[`docs/research/assistant.md`](../research/assistant.md) §5;
`research/assistant/notes/speech-out.md` (sources, comparison table).

**Context.** Answers are spoken. What matters: the first word soon after the model's first
sentence, a voice people don't tire of, word timings so marks land with the words that
name them (ADR 0028), and stopping when the user wants to talk.

Measured here: Apple's `AVSpeechSynthesizer` rendered its first buffer in 27 ms (warm) and a
9.3 s answer in 70 ms, with word markers. Kokoro-82M (open weights, through mlx-audio) took
179 ms to render a 6.4 s sentence, 0.028 of real time on a paragraph; FluidAudio, already a
Morse dependency, runs it through Core ML. Cloud voices measure 80–300 ms to first audio
(sourced) and send the answer's text to another company. ElevenLabs streams character
timings with its audio; OpenAI's speech endpoint returns audio only.

Savi ruled Apple's voices out ("the voice that Apple provides out of the box really
sucks"). He wants OpenAI and ElevenLabs first, other voices he rates later, and LiveKit
compatibility (ADR 0029).

Talking over Morse means the mic is open while it speaks. Voice models and frameworks decide
when to stop (LiveKit's adaptive interruption, OpenAI Realtime), but the Mac still has to
take Morse's own voice out of the mic first, or the model hears itself. Apple's voice
processing is the built-in echo canceller, and developers report it ducks other audio,
changes the input format and misbehaves when mic and speakers are separate devices, as on a
Mac mini. Users reported ChatGPT's Mac voice mode cutting itself off on speakers.

**Decision.**

- **`TextToSpeech` protocol in `MorseVoice`**, mirroring `SpeechToText`: a sentence in,
  audio buffers and word times out (estimated from the text when the engine gives none). A
  `Speaker` queues sentences as the model streams them, keeps the playback clock the overlay
  follows, and stops within 100 ms.
- **First adapters: OpenAI and ElevenLabs**, in `MorseModels`, with the user's keys in the
  Keychain. Each is an ADR 0008-style row: the answer's text goes to that provider, nothing
  else. Kokoro through FluidAudio is the local adapter, for people without a key. Apple's
  voice is never the default; it's only the last fallback when nothing else can speak.
- **The default voice is Morse's choice**, not a setting at first: OpenAI when an OpenAI key
  is in the Keychain (the cleanup setup already stores one), otherwise Kokoro. The exact
  voice is picked by ear while building v1 and written into this ADR's note. Choosing
  another voice comes later.
- **Interrupting.** On Morse's own path: the key, Esc or the wake word stops speech within
  100 ms. Talking over Morse comes with the LiveKit path (ADR 0029: adaptive interruption
  and WebRTC's echo cancellation) or a realtime model, not from code Morse writes itself.
- While Morse speaks on its own path, the wake listener (ADR 0020) pauses detection so
  Morse's voice can't wake it. Other audio is ducked, as macOS does for Siri. No follow-up
  listening window after an answer. Text spoken and audio are never logged.

**Consequences.** Good-sounding answers from day one for anyone with an OpenAI key, and a
local voice for everyone else. The answer's text leaves the Mac to the voice provider, a new
kind of call (network guard). On OpenAI's voice, marks are timed from estimated word times;
ElevenLabs gives real ones. Revisit when Savi names more voices, or when the LiveKit path
lands and talking over Morse works.
