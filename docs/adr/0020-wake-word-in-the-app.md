---
status: accepted
date: 2026-12-08
note: "Savi accepted on 2026-12-09: ONNX Runtime as a dependency and the app growing from 32 MB to 70 MB. 2026-12-10: after the wake phrase, quiet now means below 0.004 (was `Audio.quiet`, 0.01) or twice the room's level, whichever is higher (`DictationEnd.speakingFloor`): on Savi's mic his last words came in under 0.01 and were heard as the pause (ADR 0035's note, research/turn-taking `mine`). After the key, with no room measured, it stays `Audio.quiet`."
deciders: [coordinator, Savi]
area: [privacy, speech, permissions, performance]
extends: [0018]
related: [0005, 0011, 0013, 0014]
code: [Packages/MorseKit/Sources/MorseWake/, App/AppModel/AppModel+Wake.swift, App/KeysSettings.swift, research/wake-word/livekit/]
---

# 20. The wake word runs in the app on LiveKit WakeWord, with its model inside the app

**Context.** ADR 0018 settled what the wake word is (off by default, "Hey Morse", ends on a
2 s pause, "done" or the key) and which detector (LiveKit WakeWord, trained on "hey Morse").
Building it needs a few more calls the ADR left open: how the detector gets into the app,
where its model comes from, who owns the mic while it listens, and what audio is held.

**Decision.**

- **A new target, `MorseWake`**, holds all of it, testable without the app: the detector
  behind a `WakeDetector` protocol (`LiveKitDetector` today), `WakeListener` (mic, rolling
  buffer, hand-over), `DictationEnd` (when a woken dictation is over) and `WakeModel` (the
  bundled model). The app adds one file, `AppModel+Wake.swift`, and a section on the Keys page.
  The step that cuts the phrase and a closing "done" (`SpokenEdges`) is in `MorseCore`, so
  the pipeline and `just eval` don't link ONNX Runtime. It runs on the transcript before
  ADR 0005's stages and isn't one of them: it trims the clip's edges (words that were never
  part of the dictation), as cutting the audio would, so it records no `Change`.
- **LiveKit's runtime, copied in; ONNX Runtime as the one new dependency.** LiveKit's Swift
  package runs ONNX Runtime with its defaults (a thread per core that spins between steps)
  and offers no way to change them: the listener used 35% of a core and about 520 mW in real
  time. Its streaming runtime is ~300 lines (Apache-2.0), so it's copied into
  `MorseWake/LiveKit/` with one change, one thread and no spinning, and its `LICENSE` and
  `NOTICE` ship next to the model. The one new package, pinned in `Package.resolved`, is
  ONNX Runtime's Swift package (`tryAGI/onnxruntime-swift-package-manager`, exact 1.24.2,
  MIT), linked statically. It's an archival mirror: Microsoft's own SwiftPM repo is gone, and
  the mirror serves the same ZIPs Microsoft published, checked by SHA-256 in its manifest
  (`f7100a99…` for the runtime). CPU provider only: no Core ML compile step on first use,
  and no cache written.
- **The model ships inside the app** (`MorseWake/Resources/WakeWord/`), 7.4 MB. No download,
  so ADR 0014's pinning doesn't apply; the app's signature covers it. Until "hey Morse" is
  trained (`research/wake-word/livekit/train.sh`, Savi's LiveKit account, ADR 0018), the
  bundled model is LiveKit's own "hey Jarvis" (Apache-2.0), so the stage can be built and
  tested end to end.
- **No network at runtime.** Neither package makes a call; LiveKit's account is used once,
  at training time, by Savi.
- **One mic.** While the setting is on, `WakeListener` keeps the mic open. A dictation
  (woken or keyed) doesn't open it again: `Recorder` records from the listener's hand-over,
  which replays the buffer from 1.5 s before the moment the phrase was heard, then passes
  live audio. That takes in the whole phrase, which Parakeet writes out and `SpokenEdges`
  cuts: on `say` voices, the word said straight after the phrase survived 97% of the time
  this way, against 67% when the recording started at the wake. The detector rests until
  the dictation ends. If no audio arrives for 3 s (the input device changed), the listener
  reopens the mic. Turning the setting off mid-dictation lets that dictation finish first.
- **What's held before the phrase**: the last 3 s of mic audio, in memory, oldest dropped
  first. ADR 0018 said about 2 s; the extra second is slack behind the 1.5 s replay, so a
  late detection or a busy main thread can't cost the word after the phrase; emptied when listening stops and after every dictation. Nothing is written, logged
  or sent. The log gets a line per wake with its score, never audio or words. The one way
  held audio goes further: a woken dictation starts 1.5 s back, so it can take in up to
  about a second said just before the phrase. When Parakeet writes the phrase out,
  `SpokenEdges` cuts it and everything before it; when it mishears the phrase badly, those
  words stay in the text, which then goes where any dictation goes (paste, history,
  cleanup if on). Word timings from the speech model would let this cut by time instead.
- **Ending.** `DictationEnd`: 2 s of quiet after talking; or "done" said on its own (a
  burst of speech under 1.2 s, after a gap of at least 0.3 s) followed by a 0.7 s pause, the
  burst transcribed on the Mac and found to be that one word; or 4 s with nothing said after
  the phrase (a false wake, or a change of mind). The first 0.3 s don't count as talking:
  that's the replayed tail of the phrase. "The build is done" said in one breath doesn't end
  early; it waits for the 2 s pause and keeps its "done". Quiet means below `Audio.quiet` or
  twice the room's level before the phrase, whichever is higher. The key, the pill and Esc
  work as in hands-free. A dictation that "done" ended drops that "done"; one ended by the
  2 s pause or the key keeps it. The check shares the speech model with the dictation; the
  model is an actor, so the two never run at once, and the dictation can wait at most for
  one ~1 s clip. A key dictation in progress keeps its own mic: turning the setting on then
  starts listening when it ends.
- **Behind a test switch.** The setting shows only with
  `defaults write fyi.savi.morse wakeWordTesting -bool YES`, until Savi's voice test passes
  (fewer than 1 in 10 missed, fewer than one false wake a day: ADR 0018's bar).

**Consequences.**

- The mic's orange dot is on whenever the setting is on. The menu bar mark and pill don't
  yet show "listening for the wake word" apart from idle (ADR 0018 asks for that, through
  `concept-loop`); while it's behind the test switch, the dot is the only sign.
- Costs, measured with the stand-in model on prerecorded audio (`research/wake-word/stage`):
  see `docs/research/wake-word.md`, "The stage in the app": about 2% CPU and 20-27 mW
  while listening. The app grows from 32 MB to 70 MB: ~30 MB of ONNX Runtime and the 7.4 MB
  model. A trimmed ONNX Runtime build (only the operators the model uses) could cut most of
  the 30 MB; not done here.
- A false wake starts a dictation like a stray tap of the key: what's said next is pasted.
  The 4 s rule ends it if nobody speaks.
- Revisit if: the trained model misses hand test 1's bar; LiveKit or the ONNX Runtime mirror
  change license or disappear (the mirror is the weaker link: moving to another ONNX Runtime
  build is a package swap behind `WakeDetector`); LiveKit's runtime changes in a way worth
  taking (the copy is pinned to v2.1.4, `MorseWake/LiveKit/README.md`); or Apple ships a
  keyword-spotting API.
