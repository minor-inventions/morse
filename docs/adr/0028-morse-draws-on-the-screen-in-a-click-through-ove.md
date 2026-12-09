---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [ui, brand, privacy]
supersedes: []
extends: [0004, 0011]
related: [0023, 0025, 0027]
code: [Packages/MorseKit/Sources/MorseOverlay/, Packages/MorseKit/Sources/MorseAgent/MarkedSentences.swift, Packages/MorseKit/Sources/MorseAgent/AssistantTurn.swift, Packages/MorseKit/Sources/morse-marks/, App/AppModel/AppModel+Assistant.swift, docs/design/marks.md, docs/research/assistant.md, research/assistant/overlay/]
note: "Accepted for v2 (pointing) on 2026-12-09: Savi took calls 3 and 4 as recommended and left the look to the CTO. The whiteboard's details stay open for v3."
---

# 28. Morse draws on the screen in a click-through overlay, from a small drawing protocol

Status: **accepted for v2** 2026-12-09; what v2 built is under Decided. The whiteboard
(call 2, `node`/`edge`) stays proposed for v3. Research and a working prototype:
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

**Decision (proposed).**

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
- **Motion**: strokes draw on like a pen with an ease-out under 450 ms; fills fade in
  under 200 ms; Reduce Motion makes marks appear without drawing. Reviewed with
  `review-animations` before it ships.

**Calls for Savi:**

1. **The look**, through `concept-loop`: hand-drawn (as in the prototype) or ruled like the
   mark (ADR 0011); one ink colour (the prototype uses a red-orange) or the navy accent;
   whether a pointer (Clicky's "cursor buddy") flies between marks.
2. **The whiteboard's place.**
   - A board that slides over the middle of the screen, dimming what's behind, gone when
     the answer ends. *(recommended: the prototype; nothing to close)*
   - A separate window that stays until closed, that the user can keep.
3. **When marks go away.**
   - 3 s after speaking ends. *(recommended)*
   - When the user does anything (moves the mouse, types).
4. **Pointing in v2 from pixels** (a model's coordinates) when there is no element, or only
   at elements Accessibility or OCR found.
   - Both, pixels only as the fallback, never in a password manager. *(recommended: the
     local 4B model hit 8 of 8 from pixels on the mock screen; real screens are harder)*
   - Elements only.

**Consequences.** A new surface means the rule in `AGENTS.md` grows by one line. The overlay
adds a window per display and a few Core Animation layers while drawing, nothing at rest.
Geometry across displays (points, pixels, top-left vs bottom-left origins, different
scales) is where bugs will hide; one tested `ScreenGeometry` type owns it. Revisit if
people find marks distracting in daily use, or if Apple adds a system API for pointing at
another app's UI.

**Decided (2026-12-09), and built in v2.** Savi took the recommendations: marks leave 3 s
after speaking ends (call 3), and pointing from pixels is only the fallback, only when the
user turned on "Also send a picture of the window", never in a password manager (call 4). He
left the look (call 1) to the CTO; the options and the pick are in
[`docs/design/marks.md`](../design/marks.md): ruled like the mark, one warm ink with a white
edge, words in the pill's capsule, no pointer flying between marks. What v2 does, and where
it differs from the proposal above:

- **A new target, `MorseOverlay`**, behind two protocols: `Drawing` (what the assistant turn
  talks to: show a sentence's marks, finish, clear) and `Canvas` (what draws). v3's
  whiteboard is another `Canvas` or `Drawing`. `ScreenGeometry` owns the coordinates;
  `Placement` checks every mark.
- **The protocol** is the one above minus the whiteboard: `point`, `circle`, `highlight`,
  `underline`, `arrow`, `label`, `clear`, with an element number or `@x,y` in the picture's
  pixels. `node` and `edge` are read and dropped until v3. A mark is parsed out of the stream
  before anything is cut into sentences, so the voice never says one; anything that opens
  with `[[` and isn't a valid mark (unknown kind, bad number, no `]]` before a line break or
  160 characters, the answer ending) is dropped, not spoken. The system prompt teaches the
  marks and asks for one or two an answer, never two in a sentence.
- **Checks**: a number Morse didn't show, an element with no size or outside the window, a
  password field or anything within 48 pt of one, and pixels without a picture or outside it
  are all dropped. `highlight` and `underline` need an element's edges, so never pixels.
- **Timing is per sentence, not per word**: a mark shows when the voice starts its sentence
  (`AudioOutput.play(_:started:)`), since Kokoro gives no word timings. The thing is usually
  named mid-sentence, so the mark still leads the word. At most one mark per sentence; a new
  one replaces the last; all leave 3 s after speaking; a stop clears at once.
- **Truth**: Morse re-reads the window's frame before each mark (one Accessibility call). If
  it moved, the mark follows; if it changed size, closed, or another app or a password came
  to the front, nothing more is drawn. Re-reading each element's own frame would mean
  holding Accessibility elements for the whole turn; not done.
- **Motion** is shorter than proposed, to match ADR 0031: strokes draw on in 260 ms, fills
  and capsules fade in from 96% in 200 ms, everything leaves the way it came in 160 ms, all
  ease-out; Reduce Motion fades only.
- **The window**: one borderless, non-activating panel per display, created on the first
  mark and ordered out when empty. It ignores the mouse, can't become key or main, sits at
  the pill's level (above full-screen apps, below menus), joins every Space and is left out
  of ⌘-Tab and Mission Control. Visible to the user's screenshots and screen sharing.
- **Logs** get counts only: marks drawn and dropped.
- **No new network call**: the marks ride in the same reply.
