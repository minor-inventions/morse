---
status: superseded
superseded-by: [0065]
date: 2026-11-24
deciders: [Savi]
note: "The 120 ms size change below is out of date: ADR 0031 set 200 ms to grow, 240 to change shape and 180 to shrink, and ADR 0061 moves those to 200, 250 and 150."
area: [ui]
code: [App/PillPanel.swift, App/AppModel/AppModel+Pill.swift, Packages/MorseKit/Sources/MorseCore/Pill.swift]
---

# 4. A pill at the bottom of the screen, always there

Date: 2026-11-24. Status: superseded by ADR 0065.

**Context.** Morse showed what it was doing only in the menu bar: `·–`, `●`, `…`, `·!`.
Full-screen apps and "Automatically hide the menu bar" hide the menu bar, so people
dictating into a full-screen terminal or editor couldn't see whether Morse was listening.
The design loop (concept-loop, board "Morse UI concept loop") drew five ways to fix this:
everything in the menu bar, a pill under the text caret, a capsule at the top, a review
panel before each paste, and a dot on the mouse pointer. Savi picked a variant of the top
capsule: a pill at the bottom center that stays on screen, faint when idle.

**Decision.** Morse shows a pill at the bottom center of the screen with keyboard focus,
just above the Dock, or near the bottom edge when the Dock is hidden or on the side or an
app is full screen. It's always there:

- idle: a faint short line; with the pointer over it, it grows and shows the key, and a
  click starts hands-free listening (#27);
- listening: the live voice level, nothing else; hands-free adds a timer and a finish
  button (#27);
- working: three dots until the paste.

It's a borderless panel that floats over every app and Space and never becomes key, so
the paste still lands in the app you were in. The menu bar mark stays, for Settings and
Quit, and keeps showing the same states. Fixing a word stays in the menu bar popover.
Later milestones put problems and first-run progress in the pill.

Since decision record 11, the idle line is Morse's mark, faint, and listening shows the
mark's dot before the voice level.

**Consequences.** Something from Morse is always on screen, even if faint. That's a change
to the "Minimal UI" rule, which now reads: the menu bar mark, the pill, and one small popover.
The pill reads the mic level only from audio Morse is already recording while listening;
nothing new is stored or sent. To know when the pointer is over the pill, Morse watches
the pointer's position as it moves over any app (no permission needed, nothing kept); the
panel takes clicks only on the drawn pill, and only when there's something to click. Size changes take 120 ms, ease-out, and none with Reduce
Motion. Revisit if the idle line gets in the way in daily use or in screen recordings.
