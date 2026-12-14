---
status: proposed
date: 2026-12-14
deciders: [Savi, coordinator]
area: [ui, pipeline, privacy, network]
supersedes: []
extends: [0025, 0026, 0037, 0040, 0055]
related: [0043]
code: [Packages/MorseKit/Sources/MorseAgent/, App/AppModel/, App/GuidancePanel.swift]
---

# 56. Walkthroughs check one step at a time

**Context.** Eight seconds is often enough to ask another question. Following directions
can take much longer. Each step needs fresh evidence that the previous one worked.

**Decision.** An ordinary question keeps its single look and short follow-up window. A
walkthrough is an explicit, visible session. A model can offer guidance but cannot authorize
another look. The user can request a check or opt into one check after their next click
in the guided window. Each check uses the existing privacy rules, one fresh front window,
the chosen assistant and the existing picture preference. No audio is required to check a
step. A click is a reason to check, never proof of completion. Give a correction or ask
for more evidence when the expected result is missing. Keep tool calls off during checks.

Keep the original goal in memory across steps. Suspend checks when the user leaves
the focused Accessibility window, even within the same app. Continuing in a different
window requires an explicit choice. Don't send a check when the screen didn't change
or the picture disappeared without new text. End on stop, Escape, a private screen,
a provider change, five minutes idle or 20 exchanges. A pinned guide closes normal
follow-up listening. No background screen stream or new permission.

**Consequences.** Checks can use provider credits just like questions. Keep the controls
separate from model drawings so text in the window cannot approve one. Keep screen content
and click positions out of logs and history.
