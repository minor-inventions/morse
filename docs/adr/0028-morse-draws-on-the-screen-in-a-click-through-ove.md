---
status: accepted
date: 2026-12-08
note: "Savi, 2026-12-08: drawing over the screen for now, and a way to save what Morse drew while it's on screen."
deciders: [Savi]
area: [ui, brand, privacy, storage]
supersedes: []
extends: [0004, 0011]
related: [0023, 0025, 0027]
code: [docs/research/assistant.md, research/assistant/overlay/]
---

# 28. Morse draws on the screen in a click-through overlay, from a small drawing protocol

Status: **accepted** (Savi, 2026-12-08). Research and a working prototype:
[`docs/research/assistant.md`](../research/assistant.md) §6; `research/assistant/overlay/`.

**Context.** Savi wants Morse to point, circle, highlight and annotate the real screen as
it talks, and to sketch a diagram for a concept, "the way a person explains at a
whiteboard". `AGENTS.md` allows three surfaces (the menu bar mark, the pill, one popover);
drawing over other apps is a fourth.

No major Mac assistant draws on the real screen as of December 2026. Copilot's Highlights
(one Windows app, step by step) and the open-source Clicky (a pointer that flies to a point
a model read off a screenshot) are the nearest. The complaints about both: pointing at the
wrong control, or at a screen that moved since the screenshot, and "creepy" when it
appears uninvited. People point about 300–400 ms before they name a thing.

The prototype (`research/assistant/overlay/`) draws a hand-drawn circle, an arrow with a
label, a highlight and a five-box diagram from a JSON plan, in a borderless, transparent,
click-through panel per display, above full-screen apps and on every Space, with no
permission. Rendered offscreen for review:
`research/assistant/overlay/examples/*.png`.

**Decision.**

- **A new surface: the overlay.** Invisible and empty except while Morse is answering.
  It never takes clicks or focus, and it is never used to act (no clicking, no typing;
  VISION's stage 3 is a separate decision).
- **The drawing protocol** (ADR 0023): marks inline in the answer's text, each just
  before the words it goes with:
  - `[[point 13]]`, `[[circle 21]]`, `[[highlight 18]]`, `[[underline 18]]`
  - `[[arrow 12 "then Export"]]`, `[[label 21 "PDF or Word"]]`
  - `[[clear]]`
  - for a whiteboard: `[[node t "Tokens"]]`, `[[edge t n "split"]]`

  A target is an element number from what Morse saw, or `@x,y` in the image Morse sent
  when no element fits. Morse lays the whiteboard out itself; the model only names boxes
  and links.
- **Timing**: each mark starts 300 ms before the speaker reaches its words, on the
  speaker's clock (ADR 0027).
- **Restraint**: at most one mark per sentence; a new mark fades the last; everything
  fades 3 s after Morse stops speaking; Esc, the key or the wake word clears at once.
- **Truth**: just before drawing, Morse re-reads the element's frame; if it moved, the mark
  follows; if it's gone or off screen, the mark is dropped. A mark is never drawn on
  coordinates older than the current turn.
- **Visible to the user's screenshots and screen sharing**, so it's never hidden from
  anyone watching; left out of Morse's own screenshots.
- **The whiteboard is drawn over the screen** too: a board that slides over the middle of
  the screen, dimming what's behind, gone when the answer ends. Nothing to close.
- **Marks go away** 3 s after speaking ends. Pointing falls back to pixels (`@x,y` in the
  window's screenshot, ADR 0025) only when no element fits, never in a password manager.
- **Saving a drawing.** While marks or a board are up, the pill shows **Save**; "Hey Morse,
  save that" does the same. The last drawing stays in memory until the next answer starts,
  so Save still works after it fades. A screen drawing saves as one PNG of the front window
  with the marks on it (the window screenshot ADR 0025 already takes, with the marks drawn
  in); a whiteboard saves as the board alone. Files go to `~/Pictures/Morse/`, named by date
  and time, and are never sent anywhere. Saving as a video of the whole answer is later.
- **Motion**: strokes draw on like a pen with an ease-out under 450 ms; fills fade in
  under 200 ms; Reduce Motion makes marks appear without drawing. Reviewed with
  `review-animations` before it ships.

**Still open:** the look (hand-drawn as in the prototype, or ruled like the mark; one ink
colour; whether a pointer flies between marks) goes through `concept-loop` before v2.

**Consequences.** A new surface means the rule in `AGENTS.md` grows by one line, and Save adds a button to the pill and writes files to the user's Pictures folder. The overlay
adds a window per display and a few Core Animation layers while drawing, nothing at rest.
Geometry across displays (points, pixels, top-left vs bottom-left origins, different
scales) is where bugs will hide; one tested `ScreenGeometry` type owns it. Revisit if
people find marks distracting in daily use, or if Apple adds a system API for pointing at
another app's UI.
