---
status: proposed
date: 2026-12-11
deciders: [Savi]
area: [privacy, storage, pipeline]
supersedes: []
extends: [0013, 0016]
related: [0025, 0026, 0037, 0046]
code: [Packages/MorseKit/Sources/MorseInsert/, Packages/MorseKit/Sources/MorsePipeline/InterruptedDictation.swift, Packages/MorseKit/Sources/MorsePipeline/TakeQueue.swift, App/AppModel/AppModel+Interruption.swift, App/AppModel/AppModel+Paste.swift, App/AppModel/AppModel+Takes.swift, App/AppModel/AppModel+Assistant.swift]
---

# 50. Keep interrupted dictation on this Mac

**Context.** A gap in microphone delivery can leave a plausible but incomplete
command. Switching apps while Morse is listening or finishing can change both
the destination and whether the words are private.

**Decision.** Propose these limits on the clipboard and history rules.

- Keep the process ID from the key press. For a modifier alone, abandon the
  start if the process is unknown or changes before the gesture resolves.
  Check the foreground process before preparing a paste and again before sending
  ⌘V to that process. If either check fails or Accessibility is unavailable,
  copy a complete ordinary dictation and explain why. Normal history rules apply.
- Treat a password field or secure input attributed to either the starting or
  current app as private. Once detected, keep that decision for the take.
  A different or unknown process during a private take rules out paste even
  after a return to the starting app. Withhold private input from cleanup,
  the assistant and history. For Ask, a password manager at any check also
  rules out screen reads and requests for the rest of the take (ADR 0025).
  Discard a blocked private paste. If Morse already offered the concealed item, take
  it back immediately. Both rollback and normal timed restoration prepare the
  old contents for this Mac only. Clear a previously concealed item instead
  and leave newer clipboard contents alone.
- For an interrupted ordinary dictation, try local recovery with Parakeet or
  Cohere Nano. Check cancellation and privacy again before copying a nonempty
  fragment. Tell the user whether it was copied. Never paste it, send it to a
  provider, log the words or save it in history. Keep the transient and
  auto-generated markers and `currentHostOnly` on recovered text, as on
  complete dictation. An explicit copy of an edited brief also stays local
  and leaves the original entry intact.

**Consequences.** Recovery can replace the previous clipboard. Restoring an
unrelated item after a private paste also keeps it on this Mac. The process
check cannot distinguish fields, tabs or windows in the same process, or
confirm that the destination read the paste.
