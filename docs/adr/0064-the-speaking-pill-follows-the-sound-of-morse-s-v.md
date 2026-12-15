---
status: superseded
superseded-by: [0065]
date: 2026-12-14
deciders: [Savi]
note: "Savi asked to keep animated bars for both voices instead of the text face on 2026-12-14."
area: [ui, brand]
supersedes: [0063]
extends: [0031, 0061]
related: [0011, 0040]
code: [App/PillView.swift, App/PillPanel.swift, App/PillSurface.swift, App/AppModel/AppModel+Pill.swift, Packages/MorseKit/Sources/MorseVoice/Speaker.swift, App/Look.swift, App/LookParts.swift, App/HomeView.swift]
---

# 64. The speaking pill follows the sound of Morse’s voice

**Context.** The static speaking label lost the rhythm of the familiar listening bars.

**Decision.** Keep the window, history and glass decisions from
[ADR 0063](0063-a-quieter-history-window-and-a-distinct-speaking.md).
Replace the visible Speaking and Esc labels with the same seven bars used for listening.
A speaker symbol and the full rim distinguish the assistant. Keep the spoken accessibility
label and stop hint. Esc still ends the conversation.

**Consequences.** The pill samples the current spoken sentence every 50 ms. It needs
no additional microphone input, audio tap, storage or network call. The bars settle
during pauses. Reduce Motion removes interpolation and the solid surface keeps the symbol.
