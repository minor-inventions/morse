---
status: accepted
date: 2026-12-10
deciders: [Savi]
area: [performance, privacy, storage]
supersedes: []
extends: [0006, 0013, 0035]
related: []
note: "Savi accepted on 2026-12-10, through the Chief session: \"accept 0046\"."
code: [Packages/MorseKit/Sources/MorseCore/TurnTimes.swift, Packages/MorseKit/Sources/MorseCore/TurnTimeline.swift, Packages/MorseKit/Sources/morse-turns/, App/AppModel/AppModel+Assistant.swift, App/AppModel/AppModel+History.swift]
---

# 46. The assistant's turn timings are kept on the Mac while history is

**Context.** ADR 0035 logs one timing line per assistant turn (`TurnTimeline`), at info
level. macOS drops info-level lines within hours, so none of Savi's real turns could be
looked at afterwards: the only numbers for the assistant's wait came from a bench with a
stand-in brain. Making the assistant feel instant (median wait under 1.2 s, slowest 10%
under 2 s) needs his own turns, step by step.

**Decision.**

- The turn's line is logged at **notice** level, which macOS keeps. It now also says how
  the turn ended: "turn: wait 2014 ms, ended by Smart Turn | …".
- The same numbers go to **`~/Library/Application Support/Morse/turns.jsonl`**, one line per
  answered or attempted turn: the date and time, each stage in milliseconds after the last
  word, how the turn ended (Smart Turn, the 2 s pause, the key), whether the answer came
  from a question sent early and how many early questions were cancelled, and the brain's
  model id and the voice's name. **No words, no screen, nothing about the question.**
- The file follows history's rules (ADR 0013): written only while "Keep the last 7 days"
  is on, deleted by Clear History and by turning that switch off, owner-only (0600), never
  synced or sent. It holds the newest 1,000 turns.
- `just turn-times [N]` prints, for the last N turns (default 20), each step's median and
  slowest 10% (waiting to be sure you'd finished, getting the question out, the brain's
  first words, until a piece to speak, the voice), the wait, and how the turns ended.

**Consequences.** Savi can ask 15–20 questions and see where his time went, on his voice,
mic and network. The file says when he used the assistant and with which brain, which is
why it goes with history rather than living on its own. Writing it is a few milliseconds
after the answer has started, off the main thread. Revisit if the timings need to survive
history being off, or if testers' numbers are wanted (that would be a network call, and a
new ADR).
