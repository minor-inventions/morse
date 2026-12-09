---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [privacy, permissions, network, ui]
supersedes: []
extends: [0013, 0016, 0017]
related: [0011, 0023, 0024, 0026]
code: [Packages/MorseKit/Sources/MorseContext/ScreenReader.swift, Packages/MorseKit/Sources/MorseContext/ScreenPrivacy.swift, Packages/MorseKit/Sources/MorseContext/ScreenPicture.swift, Packages/MorseKit/Sources/MorseCore/Screen.swift, docs/research/assistant.md, research/assistant/ax-walk/, research/assistant/ocr/, research/assistant/notes/screen-and-overlay.md]
note: "Savi, 2026-12-09: calls 1-3 as recommended (text on screen by default, a picture only when turned on; the front window; the screen with every question). Built in v1; the looking state reuses the pill and mark until the concept-loop."
---

# 25. Morse looks at the screen only when asked, Accessibility first and one screenshot when allowed

Status: **accepted** 2026-12-09; Savi's calls and what v1 built are under Decided. Research:
[`docs/research/assistant.md`](../research/assistant.md) §3 and §7.

**Context.** To answer "what's on the screen?" and to point at things, Morse needs what is
on screen and where. Two sources:

- **Accessibility**, which Morse already holds for pasting. No new permission. On this Mac
  a walk of each app's front window took 2–106 ms per app on a second pass and gave every
  element a frame; Chrome gave 265 elements, Notes 64. Electron apps give little until
  asked (the Claude app: 15 elements), and cold walks can be slow (Xcode took 2.3 s the
  first time, 80 ms the second), so the walk needs a time limit. Canvases, games and remote desktops give
  nothing.
- **A screenshot** (ScreenCaptureKit). Needs the Screen Recording permission, which macOS
  15 asks again for periodically (monthly when it shipped; the cadence since is reported
  inconsistently) and shows a recording indicator for; the entitlement that
  skips the re-prompt is only for remote-desktop products. 90–230 ms per frame (sourced).
  On-device OCR (Vision) on a 2880 × 1800 screenshot took 171 ms here, with boxes within a
  few points of the real frames.

`AGENTS.md` already says "the mic and screen are used only while the user has asked".
Prior art splits the same way: the screen products people accept look on request with a
visible indicator (ChatGPT's "take a look", Gemini in Chrome's glowing edge); the ones that
captured continuously (Recall, Rewind) met a backlash.

**Decision.**

- **One look per assistant request**, started at key-down or wake so it's ready when the
  question is: the front window's Accessibility elements (time-limited to 150 ms, then
  whatever was read), and a screenshot of that window only if the user has turned pictures
  on. Never a stream, never in the background, never for dictation.
- **Morse doesn't look** when the app in front holds secure input (ADR 0016), a password
  field is focused, or the front app is a password manager (1Password, Bitwarden, Keychain
  Access, Passwords). Secure text fields' values are never read, anywhere in the tree.
- **Nothing seen is kept or logged.** Screenshots and screen text live in memory for the
  one turn. History (ADR 0013) keeps the question and the answer, not the screen.
- **A "looking" state** in the menu bar mark and the pill (ADR 0011) for as long as Morse
  holds what it saw, distinct from listening and working. Shape, not colour.
- **What leaves the Mac** (see ADR 0026): with a cloud model, the element list, the window
  text and (if allowed) the one screenshot go to that provider with the question. That's
  a new kind of data leaving, which this ADR and 0026 record.
- Morse's own overlay is left out of its screenshots (excluded in the capture filter).

**Calls for Savi:**

1. **Pictures.** Settings → "Let the assistant see": Off / Text on screen / Text and a
   picture.
   - Default **Text on screen**; the picture asked for (and Screen Recording requested) the
     first time the user picks it. *(recommended: answers most questions with no new
     permission and no monthly prompt; the picture is needed for charts, images and apps
     that expose nothing)*
   - Default Text and a picture (asks for Screen Recording at first use).
   - Default Off.
2. **What one look covers.**
   - The front window. *(recommended: what "this" usually means, and the smallest amount
     sent)*
   - Every window on the front display.
3. **Sending the screen with every assistant question**, or only when the model asks.
   - Every question, while the setting is on; the looking state shows it. *(recommended:
     screen questions are the main use, and asking first adds a model round trip, about
     0.5–1.5 s)*
   - Only when the model calls a `look` tool.
4. **The looking state's shape**: through `concept-loop`, with the overlay (ADR 0028).

**Decided (2026-12-09).** Savi took calls 1–3 as recommended: the front window's
Accessibility text by default (no new permission), a screenshot only when "Also send a
picture of the window" is turned on (off by default; Screen Recording is asked for only when the user
turns it on), sent with every question while on. v1 reads at most 300 elements, 12,000
characters and 150 ms of walking; password fields are named but never read; with secure input
on or a password manager in front (ADR 0016) Morse says so and reads and sends nothing. The
looking state is the pill's and the mark's working look until the concept-loop on the overlay.

**Consequences.** v1 needs no new permission. Pointing works where Accessibility does,
which covers native apps, Safari, Chrome and terminals; Electron apps need Morse to switch
their accessibility on (and off after), which can slow them; the rest needs the picture.
The monthly Screen Recording re-prompt is a cost only for people who chose pictures.
Revisit if Apple ships an assistant-friendly capture permission, or if the route eval shows
questions that need pictures far more often than expected.
