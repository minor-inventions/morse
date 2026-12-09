---
status: accepted
date: 2026-12-08
note: "Savi, 2026-12-08: the assistant should see everything on screen, text and pictures; the front window to start; Morse judges whether a question needs the screen, and always looks when the user asks about it."
deciders: [Savi]
area: [privacy, permissions, network, ui]
supersedes: []
extends: [0013, 0016, 0017]
related: [0011, 0023, 0024, 0026, 0028]
code: [docs/research/assistant.md, research/assistant/ax-walk/, research/assistant/ocr/, research/assistant/notes/screen-and-overlay.md]
---

# 25. The assistant sees the front window, text and picture, and sends it only when the question needs it

Status: **accepted** (Savi, 2026-12-08). Research:
[`docs/research/assistant.md`](../research/assistant.md) §3 and §7.

**Context.** To answer "what's on the screen?" and to point at things, Morse needs what is
on screen and where. Two sources:

- **Accessibility**, which Morse already holds for pasting. No new permission. On this Mac
  a walk of each app's front window took 2–106 ms per app on a second pass and gave every
  element a frame; Chrome gave 265 elements, Notes 64. Electron apps give little until
  asked (the Claude app: 15 elements), and cold walks can be slow (Xcode took 2.3 s the
  first time, 80 ms the second), so the walk needs a time limit. Canvases, games, images and
  remote desktops give nothing.
- **A screenshot** (ScreenCaptureKit). Needs the Screen Recording permission, which macOS
  15 asks again for periodically (monthly when it shipped; the cadence since is reported
  inconsistently) and shows a recording indicator for; the entitlement that skips the
  re-prompt is only for remote-desktop products. 90–230 ms per frame (sourced). On-device
  OCR (Vision) on a 2880 × 1800 screenshot took 171 ms here, with boxes within a few
  points of the real frames.

Savi wants the assistant to see "pretty much everything that's on the user's screen",
pictures included, starting with the window in focus. Not every question is about the
screen ("what's 15% of 80?"), and sending the screen with those costs time, tokens and
privacy for nothing. When the user plainly asks about the screen, Morse should look without
thinking about it.

**Decision.**

- **What one look covers: the front window.** Its Accessibility elements (with frames, for
  pointing) and a screenshot of that window. Other windows and displays come later.
- **Pictures are on.** The first assistant request asks for Screen Recording, with one line
  saying why. Without it, Morse still answers from the window's text and says once that it
  can't see pictures.
- **Morse reads at the start of every assistant request, and keeps it in memory.** The
  window is read when the request starts (key-down or wake, in parallel with listening,
  150 ms limit on the Accessibility walk), so it's ready when the question is. Never a
  stream, never in the background, never for dictation.
- **What's sent depends on the question:**
  - **The user points at the screen** ("this", "here", "that error", "on my screen",
    "what am I looking at", "read me…"): the window goes with the question at once. A word
    list in the Route stage decides, scored by an eval of labelled questions.
  - **Anything else**: the question goes alone, with a `look` tool the model can call;
    Morse answers the call from memory with what it already read. A call costs one model
    round trip (about 0.5–1.5 s), paid only by questions that needed the screen after all.
  - Questions the word list gets wrong both ways go into the eval; if the `look` round trip
    turns out common, the word list grows.
- **Morse doesn't look** when the app in front holds secure input (ADR 0016), a password
  field is focused, or the front app is a password manager (1Password, Bitwarden, Keychain
  Access, Passwords). Secure text fields' values are never read, anywhere in the tree.
- **Nothing seen is kept or logged.** Screenshots and screen text live in memory for the
  one turn and are dropped when it ends. History (ADR 0013) keeps the question and the
  answer, not the screen.
- **A "looking" state** in the menu bar mark and the pill (ADR 0011) while Morse holds what
  it read, distinct from listening and working. Shape, not colour; drawn through
  `concept-loop` with the overlay (ADR 0028).
- **What leaves the Mac** (ADR 0026): when the window is sent, its element list, its text
  and its screenshot go to the model provider the user picked, with the question.
- Morse's own overlay is left out of its screenshots (excluded in the capture filter).

**Consequences.** The assistant can answer about charts, images and apps that expose no
text, which Accessibility alone couldn't. The price is one more permission, its monthly
re-prompt, and the recording indicator during each look. Questions that don't need the
screen send nothing from it; questions the word list misses pay one extra round trip.
Electron apps need Morse to switch their accessibility on (and off after), which can slow
them. Revisit when the eval shows how often the `look` tool gets called, if Apple ships an
assistant-friendly capture permission, or when looks should cover more than the front
window.
