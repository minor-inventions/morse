---
status: superseded
superseded-by: [0078]
date: 2026-12-14
deciders: [Savi]
note: "Savi approved the design system direction on 2026-12-14 (relayed by the coordinator), after reviewing the design-system artifact with its audit and before/after drawings. ADR 0078 carries forward every rule except the typeface."
area: [ui, brand]
supersedes: []
extends: [0011, 0031, 0041]
related: [0004, 0007, 0028, 0032, 0036]
code: [App/Look.swift, App/LookParts.swift, scripts/guards.sh, scripts/design-literals.txt, Packages/MorseKit/Sources/MorseCore/PillMotion.swift, Packages/MorseKit/Sources/MorseOverlay/MarkStyle.swift, Packages/MorseKit/Sources/MorseOverlay/CanvasTheme.swift]
---

# 61. One design system: tokens and shared parts in Look, checked by just guards

**Context.** Each surface picked its own numbers. An audit of `main@420cf3a` (the "Morse
design system" artifact, its Audit section) counted 19 fixed font sizes (9 to 26 pt), 17
different stack spacings, 9 corner radii and three color sets: `Look`'s warm paper and ink
in the window, Apple's cool grays (`#1d1d1f`) on the board and canvas, and the marks' own
orange. Two text colors failed 4.5:1: the navy accent as text on dark paper (3.0:1) and
SwiftUI's `.red` for problems on light paper (3.4:1). Increase Contrast changed only
`Look.quiet`. ADR 0011 said "`App/Look.swift` is unchanged" and called New York the
window's display face, while the window has used the system face since `Look` was written.
ADR 0004 still says size changes take 120 ms; ADR 0031 replaced that with 180 to 240 ms.

**Decision.** `Look` is the single source for how the window looks, and `just guards`
holds code to it.

- **Color by role.** Views use roles, never a hex value or a SwiftUI named color:
  `surfacePage`, `surfacePaper`, `surfaceRaised`, `fillHover`, `fillSelected`, `ink`
  (text), `quiet` (secondary text), `separator`, `accent` (a fill, the one action that
  moves you forward), `accentText`, `danger`, `warning`, `success`, `capsule`. Each has a
  light, dark and Increase Contrast value; the values are in the artifact's tokens. The
  accent's dark fill is `#3f5a99`; as text it is `accentText` (`#9ab0e3` dark). Focus
  rings, selection and standard controls stay the system's colors.
- **The board and canvas move onto Morse's paper and ink.** Their card, text and muted text
  take `Look`'s values. `mark-ink` (`#f0542a`) stays the only orange, used only for
  pointing; on a card it is `signal`. The pill, mark labels and the pre-26 pill fallback
  share one `capsule`.
- **Type is macOS text styles only**, so Morse follows the system text size: `hero`
  (.largeTitle semibold), `display` (.title semibold), `pageTitle` (.title2 semibold),
  `section` (.title3 semibold), `reading` (.title3, 3 pt leading), `body`, `bodyStrong`
  (.headline), `label` (.callout semibold, secondary), `callout`, `meta` (.subheadline),
  `caption` (.caption semibold). The face is the system face; New York is only in the
  wordmark picture.
- **Spacing** is 2, 4, 6, 8, 12, 16, 20, 24 and 32. Menu-like rows are 28 pt with 10 pt
  side padding; rows with a subtitle are at least 44 pt.
- **Radii** are 3, 6, 10, 14 and 22, and the capsule. Nested shapes are concentric.
- **Elevation.** Nothing inside a window casts a shadow. Floating things use glass on macOS
  26, else `shadow-float` (the pill) or `shadow-panel` (board, mark labels).
- **Icons** are SF Symbols that take the style of the text beside them. Icon-only buttons
  have a 22 pt hit area, a tooltip and an accessibility label.
- **Motion tokens**, reviewed with `review-animations`: window navigation and anything a key
  starts don't animate; enter 200 ms, exit 150, a crossfade's old face 100, a shape changing
  in place 250 (`drawer` curve), settle 300 (the pill landing, the board growing to fit);
  color and opacity changes use the `ease` curve. This moves ADR 0031's contract (180 →
  150 ms) and morph (240 → 250 ms) and the marks' draw (260 → 250) and leave (160 → 150).
  ADR 0041's panel entry stays 220 ms.
- **Shared parts** (page title, section header, card, notice, empty state, key cap, stat,
  hairline, editing surface) live in `App/LookParts.swift` and take only tokens.
- **The check.** `just guards` counts design literals in each `App/` view: fixed font sizes,
  raw colors and SwiftUI named hues, numeric corner radii, and paddings or spacings off the
  scale. `scripts/design-literals.txt` holds each file's count today; a count may only go
  down, against origin/main's copy, and a file not listed may have none. A literal that must
  stay ends in `// guard-ok: <why>`. `Look.swift`, `LookParts.swift`, the snapshot driver and
  the pill film are exempt.

Surfaces move onto the system one small PR at a time, each with before and after snapshots.

**Consequences.** New work gets its numbers from one place, and a reviewer can see a new
literal in the guard's output instead of in a screenshot. Changing the look later means
changing a token, which moves every surface at once; that's the point, and also the risk,
so token changes get before and after snapshots of every surface. The overlay package can't
import `App/`, so the board's and marks' values live in `MorseOverlay` and must match `Look`
by hand until a shared palette in `MorseCore` is worth a module change. Revisit if the
guard's list stops shrinking, or if macOS changes its text styles enough that the scale
reads wrong.
