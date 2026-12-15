---
status: proposed
date: 2026-12-14
deciders: [Savi, coordinator]
area: [pipeline, privacy, permissions, dependencies, network, ui]
supersedes: []
extends: [0025, 0037, 0043, 0055, 0056, 0058]
related: [0004, 0011, 0016, 0052]
code: [App/Control/, Packages/MorseKit/Sources/MorseControl/]
---

# 61. Control reviews each step in the active window

**Context.** A walkthrough can point out a checkbox. Someone who asks Morse to
change it needs to see which box, be able to interrupt and hear or see the actual
result. In a test with similar names, the pointing locator marked a different
control in 9 of 12 deliberately missing cases. For example, it marked Save for
Save As. A point is never authority to press.

**Decision.** Give Control its own explicit entry and lifetime. Dictation and Ask
keep their existing keys and rules. Nothing on screen can start a task. Audio
goes to the picked speech engine on this Mac only during a recording. The visible
bar shows the target app and what will happen. Approving a step means that exact
step, once. A correction, cancel or different window invalidates it. Keep a
short-lived handle to the window. Only a click on Run or a deliberate ⌘Return
can approve a step. Numbered targets resolve ambiguity, and a request to point
cannot press the control. Check for secure input and protected apps.
Recheck before delivery, including the cursor or range a typing request would
replace. Read back a change when possible. Never retry an uncertain action.
After a click, scroll or shortcut without a verifiable result, the person
can confirm the result and request the next review. Bind that confirmation
to what is now in front. A different app or another change cancels it.

A separate MorseControl target owns commands and runs the same checks regardless
of the planner or driver. Use local commands first. On macOS 26 or later,
Foundation Models can pick an index from local suggestions or decline. It gets
no execution tools and cannot generate arbitrary commands. The user opts in
with Suggest for one request or in the bar's menu for unfamiliar commands.

Share & plan sends the goal, app name, available control labels, roles, temporary
numbers, focus and switch states to the selected assistant. Labels may contain
personal information. Recheck window identity before sending. Run & plan includes
the prior steps and asks for a new step only after a verified change. When
human verification is needed, Next & plan explicitly shares the current
window's controls and the confirmed step with the named assistant. Stop at
six suggestions. The existing assistant transport carries just a text request,
with no tools, prior conversations, screenshots, audio, documents or field values.
Keep this exchange out of Morse history and logs. Provider retention and charges
can apply. Keep the permission and model gates on autonomous Ask actions intact.

Use macOS Accessibility by default. A developer can prepare Cua Driver 0.76.1
for a Debug build. Check the archive, executable and notices against SHA-256
pins, verify the upstream signature and include the notices. Release builds
omit it. Check the binary again before starting the child. Use text-only mode
over standard I/O in a private temporary folder with updates and telemetry
disabled. Cua can read local window text as part of the Accessibility tree.
It gets one approved click on a matching control with a current snapshot token.
Morse verifies the result independently. No global helper or Screen Recording
permission is required for this path.

Give the command its own nonactivating bar. The dot and dash borrow the menu
mark's shapes. The dot becomes three strokes while listening, a thought bubble
while working and a sparkle when pointing. A smile and heart belong to a
known result. Keep the text visible for each state. The waveform and glow
respond to audio only during a take. Keep the primary action softly lit at rest
and skip movement with Reduce Motion.
Use a single Liquid Glass surface on macOS 26, regular material on older Macs
and an opaque treatment with increased contrast or reduced transparency.

**Consequences.** Apps exposing unnamed or custom controls may need the user to
finish. Reviewing input adds a pause, especially on a long task. It keeps the
decision to act with the person using the Mac. Revisit automatic execution only
after measuring unintended actions separately for each model and effect.
