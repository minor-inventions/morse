---
status: superseded
superseded-by: [0072, 0074]
date: 2026-12-14
deciders: [Savi]
note: "Savi asked to remove the second question dot after seeing it on a woken take."
area: [ui, brand]
supersedes: [0037, 0065]
extends: [0011, 0031, 0061]
related: [0040]
code: [Packages/MorseKit/Sources/MorsePipeline/Route.swift, Packages/MorseKit/Sources/MorseKeys/, App/KeyMonitor.swift, App/KeysSettings.swift, App/AppModel/AppModel+Wake.swift, App/AppModel/AppModel+Keys.swift, docs/research/invocation.md, App/PillView.swift, App/VoiceFace.swift, App/PillPanel.swift, App/PillSurface.swift, App/AppModel/AppModel+Pill.swift, Packages/MorseKit/Sources/MorseCore/Pill.swift, Packages/MorseKit/Sources/MorseCore/PillMotion.swift, Packages/MorseKit/Sources/MorseVoice/Speaker.swift, App/Look.swift, App/LookParts.swift, App/HomeView.swift, docs/design/system.md]
---

# 66. One dot for every listening mode

**Context.** Saying “Hey Jarvis” added a second dot next to the input meter.
Savi read it as a drawing error. A second dot did not explain the difference
between a question and a dictation.

**Decision.** Keep all decisions in [ADR 0037](0037-the-wake-word-is-the-assistant-s-and-each-action.md)
and [ADR 0065](0065-the-dot-shows-whose-voice-drives-the-bars.md) except the extra
question dot. Every listening meter has one dot on the left. This includes
holding, tapping, asking by shortcut, waking by voice and listening for a follow-up.
Playback has one dot on the right and keeps its existing halo and solid fallback.

**Consequences.** The meter tells you whose voice it follows. Switching between
asking and dictating leaves the drawing alone. VoiceOver still names the action,
the wake tone still plays and routing is unchanged.
