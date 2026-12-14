---
status: proposed
date: 2026-12-14
deciders: [Savi, coordinator]
area: [ui, pipeline, privacy, network]
supersedes: [0036, 0038, 0039]
extends: [0025, 0028, 0032, 0040, 0041, 0042]
related: [0043]
code: [Packages/MorseKit/Sources/MorseAgent/, Packages/MorseKit/Sources/MorseOverlay/, Packages/MorseKit/Sources/MorseCore/Screen.swift, Packages/MorseKit/Sources/MorseCore/ScreenGesture.swift, Packages/MorseKit/Sources/MorseLocator/ScreenFocus.swift, Packages/MorseKit/Sources/MorseContext/ScreenReader.swift, Packages/MorseKit/Sources/MorseContext/ScreenPicture.swift, App/AppModel/AskPointer.swift, App/AppModel/AppModel+Assistant.swift]
---

# 55. Morse points and draws beside what you point at

**Context.** To explain a value in a chart Morse needs to know which value you mean. To
show how the value was calculated it needs to point at the original and draw beside it in
the same sentence. The old turn dropped whichever came second.

**Decision.** Keep the catalog, voice timing, capability registry, tool gates and page
sandbox of ADRs 0036, 0038 and 0039. Replace their rule that only one kind of drawing
may appear. An answer may pair screen marks with one board or one canvas. Every mark
still goes through the locator and privacy checks. Make room for the mark on its display
and keep the picture still when the next mark is already clear. The user can revisit
the stages of an explanation through Morse's controls. Model HTML remains inert.

During a screen-aware Ask, the user can point to an item, select text before asking
or trace a circle with the mouse. Read only a bounded selection in the focused window
through Accessibility. An intentional loop wins over the selection, then the resting
pointer. The gesture belongs to that question. Only the selected text, resulting region
and references to visible items can accompany the front window to the chosen assistant.
Skip the screenshot if multiple windows match the frame. With pictures enabled,
mark the region on the copy going to the model. Keep the original clean for recognition.
Never send a path, include another window, or collect gestures during ordinary dictation.
Skip private screens and regions near password fields. No new permission or service.
A follow-up can omit the screen only if its description and its sent picture both match.
Compare fingerprints in memory and discard them at the end of the conversation.

**Consequences.** A new video frame or changed selection can cost another picture on a
follow-up. Screens, gestures and fingerprints stay out of history and logs. The optional
local debug snapshots described in ADR 0032 can include the marked copy.
