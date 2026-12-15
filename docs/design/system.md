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
  `Look.success`. On Control’s translucent bar, use `Look.controlHint` for secondary
  text. Reserve `Look.recording` for the voice strokes and microphone control.
  Never a hex value or `.red`.
- **Type**: `Look.hero` (Setup only), `display`, `pageTitle`, `section`, `reading`, `body`,
  `bodyStrong`, `barTitle` (the window's top row), `label`, `sectionLabel`, `callout`, `meta`,
  `caption`. All are macOS text styles; never `.system(size:)`.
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
  in `MorseCore/MotionDuration.swift`. The pill, `MarkMotion`, `BoardMotion` and the
  Control companion use them. App views reach them through `Look.Motion`.

## Feedback and overlays

- Rows name their copy action. Assistant prefers an available answer and offers
  Copy question separately. Keep failed edits and their error together in Dictionary.
- Use one physical pixel of `Look.rule` for sidebar and section separators. Disable
  implicit animation on that fill. Increase Contrast uses the stronger token pair.

## Voice and glow (ADR 0065)

[ADR 0066](../adr/0066-one-dot-for-every-listening-mode.md) sets the one-dot rule for all input.

**Glow means Morse is speaking.** Someone watching the screen should be able to tell
who has the floor, even with the sound off. Use one continuous rim on the floating
voice pill. Keep all other surfaces quiet, including other glass overlays.

| Moment | What appears in the pill | Glow |
|---|---|---|
| At rest | Faint companion with a dot. Hover shows the shortcut. | Off |
| You hold the key | Dot on the left and seven live bars. Release to finish. | Off |
| You tap or start hands-free | Same bars. Hover reveals Finish. Tap again or click the pill. | Off |
| You ask a question | One left dot, just like dictation. The wake phrase and Ask shortcut share the same meter. | Off |
| Morse waits for text or audio | Three dots beside the companion. A slow cleanup may name its provider. | Off |
| Morse speaks | Seven playback bars with the dot on the right. Esc stops the answer. | On |
| Morse listens for a follow-up | One left dot and dimmed live bars while the microphone is open. | Off |
| Text lands | Briefly brighten the mark inside the capsule. | Off |
| Access is blocked, a download starts or something fails | Show the lock, progress or recovery action. | Off |

### The mark becomes the meter

The dot answers “who?” and the bars answer “how loud?” Never add a dot to indicate how a take started.
VoiceOver still distinguishes Asking and Dictating. Only the wake phrase plays a tone. Keep the dot on the left
for input, on the right for output. Seven bars spread out from behind the [companion](../adr/0072-morse-uses-the-companion-across-its-icons.md)
as the 27 × 16 pt resting capsule grows to 72 × 30 pt. The 80 × 38 pt reply leaves room around the bars.
Keep the rhythm visible without a counter, record button, speaker glyph or text label.

Click anywhere on the hands-free capsule to finish. On hover, leave the input dot
visible and replace the bars with **Finish** inside the same bounds. Starting by
mouse keeps the bars until the pointer leaves and returns. Name the action for
VoiceOver even while hidden. Held dictation, waiting and speech pass clicks through.
Esc remains available while speaking. Never show a control that looks clickable
unless it performs an action.

### What triggers the light

- Start at the first playback event. Keep the rim steady through pauses between
  sentences in the same reply. Release it on completion, cancellation, failure or
  interruption. The next listening or waiting state must never inherit it.
- Read dictation, questions and playback 20 times a second. Dimmed follow-up
  bars sample 10 times a second. Silence settles the bars. Volume changes only their height. Keep the glass still.
- Use `Look.voiceGlow` on two concentric capsule strokes. The outer stroke is
  6 pt at 65% opacity with 4 pt blur. The inner is 2 pt at 80% with 2 pt blur.
  Keep the 8 pt shadow allowance. Check the ends and lower edge for clipping.
  No hotspots, traveling highlights, pulsing, tinted text or filled centers.
- Keep the glow out of Home, Assistant history, Dictionary, Settings, the menu
  bar, focus rings, notifications, guides and screen annotations. The contrast
  outline on a drawn mark helps it read over a busy background and stays neutral.
- Increase Contrast or Reduce Transparency uses opaque glass-free controls and
  removes the glow. Preserve the voice cue in shape and in VoiceOver. Reduce
  Motion skips resizing and level interpolation. The rim itself never loops.
- A status indicator should read as status. Keep interactive targets explicit,
  label the action they perform and preserve the keyboard path. A recording
  indicator must stay visible in quiet moments, including hands-free pauses.

### Review a change

Play the sequence at actual size over a light document, dark terminal and a busy
desktop. Interrupt speech with a new take, press Esc during speech and let a
follow-up expire. Check that the rim clears every time. Repeat with each
accessibility option separately. See [pill motion](pill-motion.md) for timing
and the native film recipe.

The board, canvas and marks are drawn in `MorseOverlay`, which can't import `App/`; their
colors in `CanvasTheme` and `MarkStyle` copy `Look`'s by hand, so change both together.

## The check

`just guards` counts design literals per `App/` file: fixed font sizes, raw colors and named
hues, numeric corner radii, and paddings or spacings off the scale.
`scripts/design-literals.txt` lists what each file still has; counts only go down. After a
migration, `scripts/guards.sh --update-design` lowers them. A literal that has to stay ends
in `// guard-ok: <why>`.
