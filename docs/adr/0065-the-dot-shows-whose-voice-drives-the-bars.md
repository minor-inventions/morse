---
status: superseded
superseded-by: [0066]
date: 2026-12-14
deciders: [Savi]
note: "Savi chose the left dot for input and right dot for Morse after reviewing the timer-free hover design."
area: [ui, brand]
supersedes: [0004, 0064]
extends: [0011, 0031, 0061]
related: [0037, 0040]
code: [App/PillView.swift, App/VoiceFace.swift, App/PillPanel.swift, App/PillSurface.swift, App/AppModel/AppModel+Pill.swift, Packages/MorseKit/Sources/MorseCore/Pill.swift, Packages/MorseKit/Sources/MorseCore/PillMotion.swift, Packages/MorseKit/Sources/MorseVoice/Speaker.swift, App/Look.swift, App/LookParts.swift, App/HomeView.swift, docs/design/system.md]
---

# 65. The dot shows whose voice drives the bars

**Context.** The timer and round finish button made hands-free look like a recorder.
The speaker glyph looked like a button. A steady halo alone cannot distinguish
voices when transparency is off.

**Decision.** Keep the placement, nonactivating panel, idle shortcut and paste
behavior from [ADR 0004](0004-bottom-pill.md). Keep the window and history rules,
playback levels and speaking-only halo from
[ADR 0064](0064-the-speaking-pill-follows-the-sound-of-morse-s-v.md).
Use the mark’s dash as seven overlapping pieces that open into the meter. Place the
dot before the bars for input and after them for output. Keep the extra question
cue. No permanent timer, finish circle or speaker symbol. Follow the state table in
[the design system](../design/system.md#voice-and-glow-adr-0065).

**Consequences.** Holding and hands-free look alike until hover. The entire
hands-free capsule finishes the take. Hover reveals Finish in place, and VoiceOver
can reach it throughout. Waiting and playback let clicks reach the app below.
Esc still ends the answer. The menu bar images and audio pipeline stay unchanged.
