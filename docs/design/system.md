# Design system

Morse's look is one set of tokens in `App/Look.swift` and a few shared parts in
`App/LookParts.swift` (ADR 0061), on one flat window surface (ADRs 0062 and 0063). The reference, with every token's light, dark and Increase
Contrast value, the components, the December 2026 audit and each surface drawn before and
after, is the "Morse design system" artifact:
https://claude.ai/artifact/GuM6SvHoYzdEvr34btmqF7 (private to Savi; ask him for access).

## Using it

- **Color**: `Look.ink` for text, `Look.quiet` for everything around it, `Look.paper2` for an
  object on the page, `Look.rule` for edges, `Look.hover` and `Look.selected` for rows.
  `Look.accent` is a fill for the one action that moves you forward; as text it's
  `Look.accentText`. Problems are `Look.danger`, attention `Look.warning`, passed checks
  `Look.success`. Never a hex value or `.red`.
- **Type**: `Look.hero` (Setup only), `display`, `pageTitle`, `section`, `reading`, `body`,
  `bodyStrong`, `barTitle` (the window's top row), `label`, `sectionLabel`, `callout`, `meta`,
  `caption`, `code`. All are macOS text styles; never `.system(size:)`.
- **Windows**: `SidebarLayout` gives a window its flush 200 pt sidebar, the hairline and the
  52 pt top row for the window controls and page title. The Morse mark and name sit
  together below the controls, 20 pt from the left edge. Sidebar buttons have a 34 pt
  minimum height (`Look.Row.navigation`), 4 pt gaps and 12 pt outer margins.
  History titles follow the same 20 or 32 pt inset as their content. Home and Assistant draw their controls in
  `PageBar` and use `ToolbarSteady()` to keep the same row height as Dictionary.
  Neither page has text search. The app filter shows its selection in the menu label.
  Use `SectionLabel` for list headings and `VerticalHairline` before a side panel
  of width `Look.panelWidth`.
- **Forms**: Settings and Dictionary write `Form` and `Section` with `.formStyle(.hairline)`
  (`App/HairlineForm.swift`): small gray headers, rows on the page with hairlines between,
  footers as notes. A labeled row is `LabeledContent`; a switch row is `SwitchRow`, which
  uses AppKit's `NSSwitch` because SwiftUI's own switch outside a grouped form takes no
  keyboard focus. `just snapshots` draws each window in light, dark and both with Increase
  Contrast (`-contrast`, `-contrast-dark`).
- **Space**: `Look.Space.x2` … `x32` (2, 4, 6, 8, 12, 16, 20, 24, 32). Menu-like rows use
  `Look.Row.inset` (10) and `Look.Row.compact` (28); rows with a subtitle
  `Look.Row.regular` (44).
- **Corners**: `Look.Radius.xs` 3, `sm` 6, `md` 10, `lg` 14, `xl` 22, or a capsule.
- **Symbols** take the font of the text beside them. Icon-only buttons get
  `Look.hitTarget` (22), `.help(…)` and an accessibility label.
- **Motion**: enter 200 ms, exit 150, a crossfade's old face 100, shape changes 250 on the
  drawer curve, settle 300; nothing in the window animates on navigation. The values live
  in `MotionDuration` (MorseCore), which the pill, `MarkMotion` and `BoardMotion` use.

## Feedback and overlays

- Rows name their copy action. Assistant prefers an available answer and offers
  Copy question separately. Keep failed edits and their error together in Dictionary.
- Use one physical pixel of `Look.rule` for sidebar and section separators. Disable
  implicit animation on that fill. Increase Contrast uses the stronger token pair.
- Reserve `Look.voiceGlow` for the full rim of the speaking capsule. A soft outer
  stroke and a tighter inner stroke follow the same shape. Keep the center legible.
  Use the same seven live bars for both voices. A speaker symbol identifies playback
  without color. VoiceOver announces the state and Escape hint.
  Increase Contrast and Reduce Transparency use the solid surface without a halo.
  Reduce Motion keeps the face fade and skips the resize. No looping pulse.

The board, canvas and marks are drawn in `MorseOverlay`, which can't import `App/`; their
colors in `CanvasTheme` and `MarkStyle` copy `Look`'s by hand, so change both together.

## The check

`just guards` counts design literals per `App/` file: fixed font sizes, raw colors and named
hues, numeric corner radii, and paddings or spacings off the scale.
`scripts/design-literals.txt` lists what each file still has; counts only go down. After a
migration, `scripts/guards.sh --update-design` lowers them. A literal that has to stay ends
in `// guard-ok: <why>`.
