---
status: accepted
date: 2026-12-08
note: "Savi tried it on his Mac and approved it on 2026-12-09."
deciders: [Savi]
area: [ui]
supersedes: []
extends: [0004]
related: [0011]
code: [App/PillView.swift, App/PillPanel.swift, Packages/MorseKit/Sources/MorseCore/PillMotion.swift, docs/design/pill-motion.md]
---

# 31. The pill is one shape that grows, changes and shrinks between states

**Context.** Decision record 4 put the pill at the bottom of the screen and said its size
changes take 120 ms, ease-out, and none with Reduce Motion. Each state drew its own
capsule, so a change swapped one capsule for another: the capsules' sizes eased, but what
was inside them jumped, and after a paste the pill dropped straight to the faint mark,
exactly as it does when you cancel or nothing was heard. Savi asked for the pill to expand
smoothly when the key goes down or the wake word is heard, contract smoothly when it's done,
and for every other change to feel as natural. The assistant (decision records 23 to 28)
is about to add four more states.

**Decision.** The pill is one capsule that changes size and fill, with the content for each
state fading over inside it. The rules are in `docs/design/pill-motion.md`, and the parts
that can be checked are in `PillMotionTests`:

- It grows out of the idle mark (ease-out, 200 ms), changes shape between active states
  (iOS's drawer curve, 240 ms), and shrinks back into the mark (ease-out, 180 ms). Nothing
  takes longer than 300 ms, nothing eases in, nothing bounces, and nothing appears from
  zero size (faces start at 96% with a light blur).
- States that are close share a face, so their content stays put: holding and hands-free
  share the voice bars, transcribing and a slow cleanup share the dots.
- After a paste, the capsule comes back to the mark's size but stays dark with the mark
  bright for 450 ms, then dims. A cancel, or nothing heard, goes straight to faint.
- Every change can be interrupted: a new state starts from wherever the last one had got to.
- With Reduce Motion, sizes and fills change at once and only the content fades.
- A new state (the assistant's) is a line mapping it to a face; the motion follows.

This replaces the sentence in decision record 4 about size changes; the rest of 4 stands.

**Consequences.** The pill feels like one object, and a paste is now visibly different from
a cancel. Motion still doesn't delay anything: the mic records from key-down and the voice
bars are live from the first frame. The window never resizes, only the shape drawn in it.
Debug builds can film every transition (`MORSE_SNAPSHOT_FILM`, `scripts/pill-film.sh`) for
review without Screen Recording permission. Revisit if the pasted beat is noticed as
noise in daily use, or if 200 ms feels slow under the key.
