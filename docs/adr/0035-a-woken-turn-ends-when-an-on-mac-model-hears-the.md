---
status: accepted
date: 2026-12-08
deciders: [Savi]
note: "Savi hand-tested and accepted on 2026-12-09. 2026-12-10: Savi turned the speculative start on by default (decision 6), through the Chief session, after docs/research/assistant-latency.md measured about 0.3 s saved and about $0.0004 per cancelled request; `defaults write fyi.savi.morse assistantEarlyQuestions -bool NO` turns it off. Bar for the next two weeks: median wait ≤ 1.4 s and p90 ≤ 2.2 s on his own turns (`just turn-times`) by 2026-12-24. Tuned on 2026-12-10 on Savi's own 40 recorded questions (research/turn-taking `mine`): Smart Turn's threshold 0.7 → 0.9 (`SmartTurn.defaultThreshold`), and talking counts from 0.004 instead of 0.01 (`DictationEnd.speakingFloor`; twice the room still wins), because his quiet last words were heard as the pause and 5 of 29 finished questions lost them. Now 27 of 29 end at 0.6 s, none lose words, 2 of 10 thinking pauses are cut (was 1). The quick pause stays 0.6 s. Estimated wait with the early start: 1.38 s median and p90."
area: [speech, performance, dependencies, network, privacy, pipeline]
extends: [0018, 0020, 0024, 0025, 0026, 0027]
related: [0006, 0016, 0023, 0031]
code: [Packages/MorseKit/Sources/MorseWake/DictationEnd.swift, Packages/MorseKit/Sources/MorseWake/SmartTurn.swift, Packages/MorseKit/Sources/MorseWake/WhisperFeatures.swift, Packages/MorseKit/Sources/MorseWake/OpenEnd.swift, Packages/MorseKit/Sources/MorseWake/Resources/TurnEnd/, Packages/MorseKit/Sources/MorseModels/Warmup.swift, Packages/MorseKit/Sources/MorseModels/EarlyAnswer.swift, Packages/MorseKit/Sources/MorseCore/TurnTimeline.swift, Packages/MorseKit/Sources/MorseVoice/Sentences.swift, App/AppModel/AppModel+Wake.swift, App/AppModel/AppModel+Assistant.swift, research/turn-taking/]
---

# 35. A woken turn ends when an on-Mac model hears the user finish, and the answer starts while they talk

**Context.** Savi asked for assistant turns that feel like talking to a person. After
"Hey Jarvis, ask …" the answer started 3.5–5 s after he stopped talking; the target is
1–1.5 s, all on the Mac. `research/turn-taking/` (`turn-bench`) replays prerecorded clips
(`say` in 8 voices over a real room's hum, and 300 LibriSpeech passages; no mic) through the
real wake word, `DictationEnd`, Smart Turn, Parakeet, `Route`, the sentence cutter, Kokoro
and a muted speaker. The brain and the screen read are stand-ins from measured numbers:
first token 800 ms on a warm connection (OpenAI, cleanup logs 750–850 ms), then 240
characters a second; screen read 200 ms (Accessibility plus a picture); a cold connection
adds 166 ms (`turn-bench connect`: 195 ms cold, 28 ms warm, median of 10).

Today, in ms after the last word (median of 48 woken questions): the 2 s pause ends the
turn at 2000, the transcript is ready at 2045, the screen read at 2245, the first token at
3211, the first whole sentence at 3552, the first sound at **3845** (p90 4070). Everything
after the pause ran one step after another: transcription after the end, the screen read
after routing (a woken request only learns it's a question from its transcript), a cold
connection, and the voice waited for the first whole sentence. ADR 0024 had proposed a plain
1.0 s pause for questions; it wasn't built.

**Decision.**

1. **A woken question ends on Smart Turn's word, not a fixed pause.** With an assistant
   picked, `DictationEnd` asks an end-of-turn model at every pause of 0.2 s (`judge`). If
   the model's score is at least 0.7, the transcript made in the same pause is a question
   (`Route`), and that transcript doesn't stop on an open word ("and", "um", "to", "the",
   "between": `OpenEnd`), the turn ends at a 0.6 s pause. Otherwise today's rule stands: a
   2 s pause, "done" and a short pause, or the key. Dictation (no "ask") keeps today's rule:
   the model wasn't measured on long dictations. With the model missing or failing, every
   turn falls back to today's rule.
   - **The model: Pipecat's Smart Turn v3.2, CPU build** (`smart-turn-v3.2-cpu.onnx`,
     BSD-2-Clause, Daily; huggingface.co/pipecat-ai/smart-turn-v3 at commit f766f81d,
     SHA-256 2bb02631…967e4f; 8.7 MB, in the app like the wake word's model). Whisper Tiny's
     encoder and a small head, about 8M weights, int8. It hears the last 8 s of audio: the
     words and how they were said. It runs on the ONNX Runtime ADR 0020 already ships, on
     one thread: 34 ms median, 41 ms p90, here. Its features (Whisper's log-mel) are
     computed in Swift (`WhisperFeatures`).
   - **Measured** (`turn-bench detect`: 128 finished questions; 148 questions with a 0.8 or
     1.4 s pause in the middle, such as "ask how do I … export this"; 300 LibriSpeech
     passages read by real people):

     | Ending | Finished question ends after the last word (median) | Paused questions cut off | LibriSpeech passages ended at an inner pause |
     |---|---|---|---|
     | 2 s pause (today) | 2000 ms | 0 / 148 | 0 / 300 |
     | Plain 1.0 s pause, no model (ADR 0024's proposal) | 1000 ms | 74 / 148 | 10 / 300 |
     | Plain 0.5 s pause, no model | 500 ms | 148 / 148 | 91 / 300 |
     | Smart Turn ≥ 0.5 alone, end at 0.5 s | 500 ms | 45 / 148 | 75 / 300 |
     | Smart Turn ≥ 0.7 + open-end words, end at 0.5 s | 500 ms | 7 / 148 | 68 / 300 |
     | **Smart Turn ≥ 0.7 + open-end words, end at 0.6 s** | **600 ms** | **7 / 148** | **43 / 300** |
     | Smart Turn ≥ 0.7 + open-end words, end at 0.7 s | 700 ms | 7 / 148 | 24 / 300 |

     The words matter more than the threshold: `say` drops its pitch at every pause, so
     a fragment like "what's the difference between" sounds finished, and the transcript is
     what catches it. The 7 left are three phrases in three voices ("ask, um, …" where the
     "um" isn't transcribed, "is it better to", "explain this chart and"). LibriSpeech
     passages hold several sentences, so some of its "inner pause" endings fall between
     whole sentences, where a person would take a turn too. 0.6 s halves those against 0.5 s
     for 100 ms.
2. **Start what can start while the user talks.** One second into a woken turn (`peek`), and
   at every judged pause, what's been said so far is transcribed on the Mac. Once it reads as
   a question, Morse starts the screen read (ADR 0025's rules and ADR 0016's checks; `ask`
   checks again before anything is sent) and opens the connection to the brain (below). The
   assistant key does both at key-down. The transcript made in the final pause is the one
   used, unless the user spoke after it, so nothing is transcribed after the end. It's made
   with 0.3 s of silence after it (`Pipeline.pausePadding`): over the eval sets' sentences
   (195 clips, 1,764 words) it had 459 word errors against 462 transcribed at the end, and
   470 without the padding.
3. **The answer is spoken from its first natural break.** The first piece goes to the voice
   at the first comma, semicolon, colon or dash after five words, not only at the end of the
   first sentence (`Sentences(firstClause:)`). The brain's prompt asks for a short first
   sentence (not measured: that needs a real brain).
4. **One timing line per turn** (`TurnTimeline`, ADR 0006's rule: names and milliseconds,
   never text): wake, last speech, end, transcribed, routed, screen, sent, first token, first
   sentence, first audio, and the wait (last speech → first audio).
5. **No new sound for the acknowledgement.** The pill already turns to its working face the
   moment the end is decided (ADR 0031), which is now 0.6 s after the last word instead of
   2 s. A chime on every question would be one more thing to hear.
6. **Speculative start, built but off** (hidden switch `assistantEarlyQuestions`; Savi
   decides). On, the question goes to the brain as soon as Smart Turn and the words say
   "finished" (about 0.3 s into the pause), the answer is held (`EarlyAnswer`), and it's
   used only if the turn then ends with exactly that question; if the user talks on, the
   request is cancelled and its answer thrown away. It saves 273 ms median. The cost: a
   cancelled request each time the user talks on after a "finished" pause, which the
   provider bills and which carries the unfinished question (to the same provider the
   finished one goes to). In the bench: none of the 128 finished questions, and 168 over
   300 long read passages, which have far more pauses than a question does.

**After**, in the same bench (median ms after the last word; each row adds one change):

| Change | End | Transcribed | Sent | First token | First piece | **First audio** | p90 | Saved |
|---|---|---|---|---|---|---|---|---|
| Today | 2000 | 2045 | 2245 | 3211 | 3552 | **3845** | 4070 | |
| + Smart Turn | 600 | 644 | 844 | 1810 | 2156 | **2450** | 3719 | 1395 |
| + transcript made in the pause | 600 | 600 | 800 | 1766 | 2112 | **2406** | 3665 | 44 |
| + look and warm up once "ask" is heard | 600 | 600 | 600 | 1400 | 1746 | **2039** | 3298 | 367 |
| + speak the first clause | 600 | 600 | 600 | 1400 | 1583 | **1717** | 3034 | 322 |
| + speculative start (switch on) | 600 | 600 | 300 | 1100 | 1285 | **1444** | 3034 | 273 |

Kokoro took 169 ms (median) for a first piece; opening the speaker 18 ms, so it isn't warmed
early. The p90 stays near 3 s: those are questions Smart Turn didn't hear as finished, which
fall back to the 2 s rule. What's left is mostly the brain's first token.

**Network.** One new request, the warm-up: a `HEAD` to the root of the cloud brain the user
picked (`https://api.openai.com/` or `https://api.anthropic.com/`), through the same
no-redirect, no-cookie session as the question, once Morse knows a question is coming. It
carries no key, no question and no screen; the reply is thrown away. Never for a local
brain, never over plain http. The provider learns only that a question may follow. With the
speculative switch on, the question itself can go out up to 0.3 s before the turn ends, and
is cancelled if the user talks on. Nothing else leaves the Mac: Smart Turn, the transcripts
made in pauses and the early screen read stay here, and the logs hold scores and times only.

**Considered.**
- *LiveKit's turn detector.* Its models (the text one, now deprecated, and the audio
  v1/v1.1-mini) are under the LiveKit Model License, which allows them only inside LiveKit
  Agents: "You cannot use the LiveKit models on a standalone basis or with any other
  frameworks." Morse can't ship it, and running it standalone to measure it would break the
  same license, so it wasn't measured.
- *Other on-device models:* NVIDIA's Parakeet realtime EOU (a 120M streaming speech model
  with an end token; it would replace Parakeet, not sit beside it), Vogent-Turn-80M (its
  license bars it as a platform default; gated), p99lab turn-1-mini (tiny, Apache-2.0,
  self-reported numbers only). Worth a look if Smart Turn falls short on Savi's voice.
- *Streaming transcription* (Parakeet's streaming mode, or re-running on chunks while the
  user talks). Not needed: the transcript made in the pause is ready before the end and
  scores the same.
- *Speech-to-speech cloud models* (OpenAI's gpt-realtime, Gemini Live). They decide turns on
  their servers and answer fastest, but the voice itself leaves the Mac. Not built: a
  possible opt-in for Savi to decide later, behind its own ADR (ADR 0026 lists them).

**Consequences.**
- Median wait in the bench: 3845 → 1717 ms, or 1444 ms with the speculative switch on.
  Savi's hand tests on his voice and mic decide whether 0.6 s and 0.7 hold; both are
  constants (`DictationEnd.quickPause`, `SmartTurn` threshold).
- The app grows 8.7 MB. A woken question runs Smart Turn (~35 ms) and Parakeet (~0.1 s) at
  each pause of 0.2 s or more: a few runs per question, nothing while Morse isn't asked.
- A question cut off early is the failure to watch: the "um … what's this error" hand test
  must not end early. `OpenEnd`'s words lean towards waiting; a word wrongly listed costs a
  2 s wait, never a cut.
- Revisit if Smart Turn gets a newer version, if Savi's own clips show cut-offs, or for
  dictation once it's measured on long dictations.
