# Design system

Morse's look is one set of tokens in `App/Look.swift` and a few shared parts in
`App/LookParts.swift` (ADR 0061). The reference, with every token's light, dark and Increase
Contrast value, the components, the December 2026 audit and each surface drawn before and
after, is the "Morse design system" artifact:
https://claude.ai/artifact/GuM6SvHoYzdEvr34btmqF7 (private to Savi; ask him for access).

## Using it

- **Color**: `Look.ink` for text, `Look.quiet` for everything around it, `Look.paper2` for an
  object on the page, `Look.rule` for edges, `Look.hover` and `Look.selected` for rows.
  `Look.accent` is a fill for the one action that moves you forward; as text it's
  `Look.accentText`. Problems are `Look.danger`, attention `Look.warning`, passed checks
  `Look.success`. Never a hex value or `.red`.
- **Type**: `Look.hero`, `display`, `pageTitle`, `section`, `reading`, `body`, `bodyStrong`,
  `label`, `callout`, `meta`, `caption`, `code`. All are macOS text styles; never
  `.system(size:)`.
- **Space**: `Look.Space.x2` … `x32` (2, 4, 6, 8, 12, 16, 20, 24, 32). Menu-like rows use
  `Look.Row.inset` (10) and `Look.Row.compact` (28); rows with a subtitle
  `Look.Row.regular` (44).
- **Corners**: `Look.Radius.xs` 3, `sm` 6, `md` 10, `lg` 14, `xl` 22, or a capsule.
- **Symbols** take the font of the text beside them. Icon-only buttons get
  `Look.hitTarget` (22), `.help(…)` and an accessibility label.
- **Motion**: enter 200 ms, exit 150, a crossfade's old face 100, shape changes 250 on the
  drawer curve, settle 300; nothing in the window animates on navigation. The pill and marks
move to these values in their own migration. The values live in
  `Pill.Timing` (MorseCore) and `MarkMotion` (MorseOverlay).

The board, canvas and marks are drawn in `MorseOverlay`, which can't import `App/`; their
colors in `CanvasTheme` and `MarkStyle` copy `Look`'s by hand, so change both together.

## The check

`just guards` counts design literals per `App/` file: fixed font sizes, raw colors and named
hues, numeric corner radii, and paddings or spacings off the scale.
`scripts/design-literals.txt` lists what each file still has; counts only go down. After a
migration, `scripts/guards.sh --update-design` lowers them. A literal that has to stay ends
in `// guard-ok: <why>`.
