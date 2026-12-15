---
status: proposed
date: 2026-12-15
deciders: [Savi, coordinator]
area: [pipeline, permissions, dependencies, privacy, ui]
supersedes: []
extends: [0069]
related: [0025, 0043, 0055]
code: [Packages/MorseKit/Sources/MorseControl/, Packages/MorseKit/Package.swift, App/Control/, Tools/control-fixtures/]
---

# 71. Cua delivers Control actions and Morse checks the target

**Context.** Two ways to type, click or scroll meant two sets of key mappings,
target checks and tests. The choice also changed which commands worked.
We tried relying on the driver alone. In a Mac text view, changing the caret to
a six-character selection left Cua Driver 0.76.1's tree revision unchanged.
The driver could replace that selection. macOS reported the change to Morse.

**Decision.** Use the verified Cua helper for every action inside a window.
Keep the native Accessibility reads that locate the window and control, check
for protected fields, check focus and the exact selection, and verify results.
Bind the driver's token to that observation before delivery. If the checks
disagree, stop. Never retry input through another route.

Opening an installed app still uses the reviewed local application URL and
`NSWorkspace`. The next step needs the newly opened app in front. Cua's
background launch does not provide that guarantee.

Keep the consent, privacy and packaging rules in [ADR 0069](0069-morse-control-acts-in-a-visible-session.md).
There is no new service or permission. A development build needs
`just prepare-cua` before building to enable Control. Install and archive
already prepare the helper.

**Consequences.** Everyone gets the same set of commands and the bar has no
engine picker. Verify the helper before the first desktop observation for a
command, even for an app launch or a request to plan from control labels.
Verify it again immediately before launching the helper. A missing or
untrusted helper stops the command.
Dictation and Ask still work. If a future driver can report the exact
selection and identify the focused element across reads, repeat the text
view experiment before removing those native checks.
