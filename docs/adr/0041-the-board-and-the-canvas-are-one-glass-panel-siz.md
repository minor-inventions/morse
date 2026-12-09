---
status: accepted
date: 2026-12-09
deciders: [Savi]
note: "Savi picked direction B (canvas on glass) on 2026-12-09, asking for more glass and the panel sized to fit."
area: [ui]
supersedes: []
extends: [0036]
related: [0028, 0031]
code: [Packages/MorseKit/Sources/MorseOverlay/CanvasTheme.swift, Packages/MorseKit/Sources/MorseOverlay/GlassPanel.swift, Packages/MorseKit/Sources/MorseOverlay/BoardChrome.swift, Packages/MorseKit/Sources/MorseOverlay/BoardStyle.swift, Packages/MorseKit/Sources/MorseOverlay/BoardPainter.swift, Packages/MorseKit/Sources/MorseOverlay/OverlayBoard.swift, Packages/MorseKit/Sources/MorseOverlay/OverlayPage.swift, Packages/MorseKit/Sources/MorseOverlay/PageShell.swift, Packages/MorseKit/Sources/morse-marks/FilmGlass.swift, Packages/MorseKit/Sources/morse-marks/LiveShots.swift, docs/design/board.md]
---

# 41. The board and the canvas are one glass panel, sized to fit, in the system's light or dark

**Context.** ADR 0036 gave the board and the canvas the pill's near-black panel: 720 × 420,
always dark, the same size whatever was on it. Savi tried both and said they looked "like
another popover". He wanted them to look like a Figma canvas: glassy, light or dark with the
Mac, and part of the screen. Three directions were mocked over real wallpapers, each in both
appearances:

- A, a glass sheet where the panel sits today.
- B, canvas on glass: A's glass plus a dot grid, with the picture on a frame labelled like
  a Figma frame, a dashed frame while it loads, and Morse's cursor by the newest piece.
- C, a sheet docked inside the front window's edge. It covered the user's app and was too
  narrow for tables.

The mocks showed one real risk: see-through glass fails contrast on the worst wallpapers.
Light glass over black left secondary text at 2.7:1, and dark glass over white left the ink
at 1.8:1.

**Decision.** B, with more glass than the mock and the panel sized to fit.

- **Material.** `NSGlassEffectView` on macOS 26, with no tint, so the desktop shows through
  clearly. Before 26, the popover material. 26 pt corners, a soft shadow kept outside the
  glass, no title bar. The glass follows the system appearance on its own.
- **One look for both.** A dot grid on the glass. The title is small, with a dot of ink,
  above the frame. The picture sits on the frame, a near-solid card (97%). The board draws
  this with Core Graphics (`BoardChrome`); the canvas page draws the same thing in its CSS.
- **Contrast lives on the frame.** Text sits on the near-solid frame, so its contrast doesn't
  depend on the wallpaper. Colours are solid per mode. Light mode uses a deeper ink
  (`#C23610`) than dark mode (`#FF7046`), because `#F05429` is only 2.8:1 on white. Only the
  title sits on bare glass, in full-strength text.
- **Theme variables.** The canvas page's `:root` carries `--fg`, `--muted`, `--accent`,
  `--line`, `--surface` and `--bg` (transparent) for light and for dark, under
  `prefers-color-scheme`, which the web view updates live. Pages the brain writes use them
  and paint no background of their own. The old names (`--ink`, `--chalk`, `--dim`, `--box`)
  still work and point to the new ones.
- **Sized to fit.** The panel is always 744 pt wide and only as tall as what's on it plus
  its frame, from 156 to 520 pt. The picture area is 664 × 420 at most. The panel's top
  stays fixed and it grows down on the drawer curve (300 ms), so nothing already drawn
  moves. Its largest size is centred a little above the middle of the front window's
  display, as before. The canvas page reports its height after each change, and the window's
  glass follows. The board's camera fits the width top first, and its panel grows with the
  view. Past 420 pt the page scales down to 85% and is then cut; the board's camera steps
  back. Tables no longer keep room for five rows up front.
- **Motion.** The window fades in rising 10 pt (220 ms, ease-out) and leaves the same way
  (160 ms). With Reduce Motion it only fades and doesn't grow on a curve. Pieces and rows
  keep their own fades from ADR 0036.
- **Window rules unchanged** (ADR 0028): click-through, never key or main, on every Space,
  never in ⌘-Tab.

**Consequences.**

- The board and canvas match the Mac in either appearance.
- A short answer gets a short panel.
- Contrast holds on any wallpaper. A unit test checks 4.5:1 for text, labels and ink on the
  frame over pure white and pure black. On the real glass, captured on screen, the worst
  case was 4.9:1 for the ink and 5.5:1 for the title.
- The film can't record the real glass, because only the window server draws it. It draws a
  stand-in instead: the mock behind, blurred and tinted. `morse-marks <folder> --live`
  photographs the real panels instead. It needs Screen Recording, never asks for it, and
  skips itself when it isn't granted.
- Costs:
  - A web-view round trip per update to learn the page's height.
  - Pages written before this whose colours assume a dark panel may look wrong on light
    frames until the brain's prompt uses the variables.
- Revisit if Apple's glass gains a tint that keeps contrast by itself, or if Savi wants the
  panel to anchor to the front window rather than the display.
