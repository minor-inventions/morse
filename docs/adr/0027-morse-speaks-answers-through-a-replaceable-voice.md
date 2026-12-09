---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [speech, dependencies, privacy, performance]
supersedes: []
extends: [0012]
related: [0018, 0020, 0023, 0026]
code: [Packages/MorseKit/Sources/MorseVoice/, Packages/MorseKit/Sources/MorseSpeech/KokoroVoice.swift, docs/research/assistant.md, research/assistant/tts-apple/, research/assistant/bench_tts.py, research/assistant/notes/speech-out.md]
note: "Savi, 2026-12-09: Kokoro through FluidAudio with Apple's voice while it downloads; stop with the key, Esc or the wake word; duck other audio; no follow-up listening. Built in v1, except ducking (see Decided)."
---

# 27. Morse speaks answers through a replaceable voice, local by default, and stops the moment you interrupt

Status: **accepted** 2026-12-09; Savi's calls and what v1 built are under Decided. Research:
[`docs/research/assistant.md`](../research/assistant.md) §5;
`research/assistant/notes/speech-out.md` (sources, comparison table).

**Context.** Answers are spoken. What matters: the first word soon after the model's first
sentence, a voice people don't tire of, word timings so marks land with the words that
name them (ADR 0028), and stopping at once when the user wants to talk.

Measured here: Apple's `AVSpeechSynthesizer` rendered its first buffer in 27 ms (warm) and a
9.3 s answer in 70 ms, with word markers. Only the compact voices are installed on this
Mac; the better ones are a user download. Kokoro-82M (open weights, through mlx-audio) took 179 ms
to render a 6.4 s sentence, 0.028 of real time on a paragraph. FluidAudio, already a Morse
dependency, runs Kokoro and PocketTTS through Core ML (vendor: 36–54 ms for 3 s of audio on
an M5 Pro). Cloud voices (ElevenLabs, Cartesia, Inworld) measure 80–300 ms to first audio
(sourced) and send the answer's text to another company; the research found three TTS
vendors that shut down in the last 16 months.

Interrupting by voice means the mic is open while Morse talks, which needs echo
cancellation. Apple's voice processing is the practical one on macOS, and developers report
it ducks other apps' audio, changes the input format and gain, takes seconds to start, and
misbehaves when mic and speakers are different devices, which on a Mac mini they always
are. Users reported ChatGPT's Mac voice mode cutting itself off on speakers, hearing its own
voice.

**Decision.**

- **`TextToSpeech` protocol in `MorseVoice`**, mirroring `SpeechToText`: a sentence in,
  audio buffers and word times out (estimated from the text when the engine gives none).
  A `Speaker` queues sentences as the model streams them, keeps the playback clock the
  overlay follows, and stops within 100 ms.
- **Local by default.** Cloud voices are adapters in `MorseModels`, each behind an ADR 0008
  style row, off until picked.
- **v1 interrupts**: ⌥Space (or the assistant shortcut), Esc, or the wake word said again.
  The mic stays as it is today while Morse speaks: closed, or held by the wake listener
  (ADR 0020), which ignores Morse's own voice by pausing detection while it plays.
- **Voice interruption** ("stop", or just talking) comes in v3, with echo cancellation on
  only for the length of an answer, never for the all-day wake listener, and only after a
  hand test on the Mac mini's separate mic and speakers.
- **No follow-up listening window** after an answer in v1: a follow-up starts like any
  request. Audio and text spoken are never logged.

**Calls for Savi:**

1. **The default voice.**
   - Kokoro through FluidAudio (no new dependency; a model download of about 330 MB under
     ADR 0014), with Apple's voice while it downloads. *(recommended: much more natural than
     the built-in compact voices, local, fast)*
   - Apple's system voice only (no download; word timings built in; quality depends on
     which voices the user has installed).
   - A cloud voice the user picks.
2. **Talking over Morse to stop it** in v1.
   - No: key, Esc or the wake word in v1; voice in v3 after the echo test.
     *(recommended)*
   - Yes, headphones only.
3. **Ducking**: lower other audio (music, video) while Morse speaks.
   - Yes, as macOS does for Siri. *(recommended)*
   - No.
4. **Follow-up without the wake word** (the mic stays open a few seconds after an answer).
   - Not in v1; it widens when the mic is open, which ADR 0018 drew carefully.
     *(recommended)*
   - Yes, 5 s, with the listening state showing.

**Decided (2026-12-09).** Savi took the recommendations: Kokoro through FluidAudio (pinned
under ADR 0014, about 95 MB, not 330), Apple's best installed voice while it downloads; stop
with the key, Esc or the wake word; ducking; no follow-up listening. v1 builds all of that
except two things:

- **No ducking yet.** macOS has no public way to lower other apps' audio short of Apple's
  voice processing, which opens the mic. Opening the mic to duck is worse than not ducking;
  revisit with the v3 echo work.
- **The wake listener keeps listening while Morse speaks**, so saying the wake word stops the
  answer. Morse's own voice could in theory wake it; the cost is a stopped answer, never a
  paste. Pausing detection, as the decision first said, would take away the wake-word stop.

`TextToSpeech` lives in `MorseCore` (like `SpeechToText`'s shared types); word timings wait
for v2. `MorseVoice` splits the streamed answer into sentences and plays them in order.

**Consequences.** Speaking adds a playback path to an app that only recorded; the wake
listener and the speaker must agree on who holds the audio device (one owner, as ADR 0020
does for the mic). A voice download is another pinned model. Revisit when voice
interruption is hand-tested, or when FluidAudio exposes word timings for Kokoro.
