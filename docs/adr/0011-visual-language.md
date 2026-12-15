---
status: superseded
superseded-by: [0070]
date: 2026-12-07
deciders: [Savi]
area: [ui, brand]
related: [0004, 0007]
note: "Colour and type are now ADR 0061's tokens. The window's display face is the system face; New York is only in the wordmark picture."
code: [App/Mark.swift, App/Look.swift, App/AppIcon.icon, App/Assets.xcassets, scripts/brand.swift, docs/brand/]
---

# 11. One dot and one dash: Morse's mark, icon and menu bar states

Date: 2026-12-07. Status: accepted.

**Context.** Morse had no logo and no app icon. The menu bar showed four typed glyphs:
`·–` idle, `●` listening, `…` working, `·!` problem. Text sits lower and lighter than the
drawn icons beside it, and `●` repeated the orange dot macOS already shows while any app
records. The setup screen had a pen-drawn dot and dash, the only drawn mark Morse had.

A design round drew four directions on one board (the "Morse visual language" canvas):
A Two pieces (a ruled dot and dash, rearranged per state), B Pen (the setup screen's brush
mark, drawn for every state), C Capsule (the pill as the logo) and D Tape (the code punched
through a solid strip). Savi picked A.

**Decision.** The mark is one dot and one dash, drawn with a ruler: round dot, round-ended
dash, in a 22 × 16 pt box. Every state uses the same two pieces:

- idle: `·–`
- listening: the dash waves
- working: the dash breaks into three dots
- problem: the dash stands up over the dot, `!`

Each state is told by its shape, never by colour, and none of them is a lone dot. The box
stays 22 pt wide in every state, so nothing beside Morse in the menu bar moves. States
switch; they don't animate.

`scripts/brand.swift` (`just brand`) holds the geometry and writes everything made from it:
the menu bar images (vector template PDFs in `App/Assets.xcassets`, one per state, sharp at
@1x and @2x), the app icon and `docs/brand/`. Change the mark there, never by hand.

- **App icon**: the idle mark in paper (`Look.paper`) on the navy accent (a light gradient
  from a little above `Look.accent` to a little below it, as macOS icons are lit), in Icon
  Composer's format (`App/AppIcon.icon`, wired in `project.yml`). macOS 26 draws the shape,
  the glass and the dark and tinted versions; Xcode makes the older sizes for macOS 15.
- **Wordmark**: the mark, then "Morse" in New York regular, the window's display face. It's
  a picture in `docs/brand/` because New York can't be bundled in a vector file.
- **Window**: the mark sits above the setup heading, in ink, 28 pt tall. It replaces the
  pen-drawn mark.
- **Pill** (decision record 4): idle shows the mark, faint, in place of the plain line.
  Listening puts the mark's dot before the live voice bars, so the dash has come alive as in
  the menu bar. A problem leads with the `!` mark instead of an orange dot.
- **Colour and type**: `App/Look.swift` is unchanged. The navy accent gains one use outside
  the window, as the icon's ground; inside the window it still marks only the one action
  that moves you forward.

**Consequences.** Morse has a mark people can recognise, and a real icon in Finder, Settings
and the About box. The plain geometry is easy to imitate; the brand rests on the idea (the
name's dot and dash, rearranged), not on a hand-drawn detail. Revisit if a state is misread
in daily use, or if the wave reads as a voice-level meter that should move.
