---
status: proposed
date: 2026-12-15
deciders: [Savi]
area: [ui, brand]
supersedes: [0072]
extends: [0031, 0061]
related: [0066]
code: [App/VoiceFace.swift, App/Look.swift, App/AppModel/AppModel+Pill.swift, App/PillPanel.swift, App/PillView.swift, Packages/MorseKit/Sources/MorseCore/PillMotion.swift, docs/design/pill-motion.md, docs/design/system.md]
---

# 75. The companion stays beside the voice cues

**Context.** The companion disappeared when the pill opened. Keeping its face
on the right leaves room for the symbol on the left to show whose turn it is.

**Decision.** Keep [ADR 0072](0072-morse-uses-the-companion-across-its-icons.md)
except for the voice pill. The idle dot becomes the middle of seven live
listening bars. Three bars open on either side of it. Hovering hands-free
replaces the bars with Finish. When Morse speaks, a chat bubble takes the
dot’s place and the pill keeps its blue halo. The face stays on the right
throughout. Reduce Motion switches layouts immediately.

**Consequences.** The chat bubble distinguishes a spoken answer from listening
even when the halo is off. Three bars cut through the bubble follow the
volume of the current spoken sentence. They settle into dots during pauses.
A follow-up or interruption brings the microphone bars back.
