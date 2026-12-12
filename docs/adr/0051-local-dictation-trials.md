---
status: proposed
date: 2026-12-11
deciders: [Savi]
area: [pipeline, privacy, speech]
supersedes: []
extends: [0037]
related: [0004, 0013, 0016, 0050]
code: [Packages/MorseKit/Sources/MorseKeys/Trigger.swift, Packages/MorseKit/Sources/MorsePipeline/TakeQueue.swift, Packages/MorseKit/Sources/MorsePipeline/PauseDictation.swift, Packages/MorseKit/Sources/MorsePipeline/PauseStop.swift, App/AppModel/AppModel+Takes.swift]
---

# 51. Keep dictation trials local and deliver takes in order

**Context.** A click can end a lone modifier hold. A long dictation can leave
the user waiting to start the next one. Starting work earlier risks sending
unfinished speech or mixing the destinations of two takes.

**Decision.** Keep the routes in ADR 0037. After a one-second hold of a lone
dictation modifier, a click can keep the recording going. Esc still cancels.
Propose three independent launch options, all off by default.

- `MORSE_LONG_PROMPTS` may transcribe a prefix at a pause in an ordinary
  dictation. Fall back to the full recording if the join is uncertain.
- `MORSE_STOP_PHRASE` may end a tapped dictation after a pause and two local
  checks of “stop dictation” as a separate final sentence. Neither speech
  trial runs on a private take or a question. Only Parakeet and Cohere Nano
  may hear unfinished audio. Cleanup waits for release.
- `MORSE_OVERLAP` admits one more dictation while a complete dictation finishes.
  Keep each destination, privacy decision and result separate. Deliver in release
  order. Exclude microphone drain, interrupted recovery and direct assistant
  starts. Switching a second take to Ask defers assistant work until its turn.

**Consequences.** Extra recognition can cost time and energy even if the prefix
is discarded. A busy microphone can reject a start. A later paste may displace
an earlier copy, in which case the notice points to History. No automatic
spacing, saved setting or new provider is part of these trials.
