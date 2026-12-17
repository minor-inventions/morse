# Design system

Morse shares design tokens in `App/Look.swift` (the share cards' fixed Terminal and Paper
looks in `App/LookCard.swift`) and components in `App/LookParts.swift`.
The window
and typeface decisions update the
original design system.
The [December 2026 audit](https://claude.ai/artifact/GuM6SvHoYzdEvr34btmqF7)
is private to Savi.

## Using it

- **Color**: `Look.ink` for text, `Look.quiet` for everything around it, `Look.paper2` for an
  object on the page, `Look.rule` for edges, `Look.hover` and `Look.selected` for rows.
  `Look.accent` is a fill for the one action that moves you forward; as text it's
  `Look.accentText`. Problems are `Look.danger`, attention `Look.warning`, passed checks
  `Look.success`. On Control’s translucent bar, use `Look.controlHint` for secondary
  text. Reserve `Look.recording` for the voice strokes and microphone control.
  Never a hex value or `.red`.
  For now the accent is neutral, near-black on light paper and white on dark, until the color
  work; words on an accent fill are `Look.onAccent` (`AccentButtonStyle`). Links are ink
  too (`Look.windowLink`), underlined.
- **Type** uses the bundled Allo faces. Keep sizes relative to macOS text
  styles. Use Allo Variable with roundness 75 for the wordmark (21 pt,
  weight 500), navigation (14 pt, 450 or 530 when selected) and panel labels.
  Give each page one title in `PageBar`. Use `hero` (26 pt, 550) or
  `compactTitle` (22 pt, 550) below 400 pt of detail width. The shortcut
  stays below the title at body size, or reading size on an empty page.
  Weekly totals use `weeklyTotal` (20 pt). Use `section` for form groups,
  `rowTitle` for task and model names, `groupLabel` for providers and `detailLabel`
  for field labels and app names. Dictations use `reading`
  (15 pt, regular); `readingMedium` is the same size, medium.
  SwiftUI and AppKit share the same letterforms. All five files use the same
  `MorseTypeface` alternates and typed arrows. Use `.font(Look.callout, tabular: true)`
  for aligned or changing digits and `DictationText` for read-only prose with
  fractions. Copy and paste always use the original characters. Source code and
  diffs keep a fixed pitch.
- **Window**. Dictation, Dictionary, Insights and Settings share one window.
  Insights has no ground of its own: its SF Mono printout sits on the same background as
  every other page, in `Look.ink` and `Look.quiet`. Only the share cards keep a fixed look.
  `SidebarLayout` reserves 200 pt for its inset glass sidebar and 52 pt for the top row.
  `WindowGlass` lets the desktop's color through the page: popover material
  under a light layer of paper. Keep long text on this
  continuous surface. Use native glass for the sidebar and navigation controls,
  regular material on older systems and solid fills for Reduce Transparency or
  Increase Contrast. The Morse mark and name sit
  together below the controls. The 36 pt companion stays beside the name.
  Sidebar buttons use a capsule, a 40 pt minimum height (`Look.Row.navigation`),
  4 pt gaps and an 8 pt inset from the glass.
  The normal page title aligns with the Morse wordmark. Details keep a round
  back button beside the title. Inset titles and content together by 32 pt,
  or 20 pt in narrow layouts. Keep history within 680 pt and forms within
  600 pt. Dictation puts a native switch beside the title, a
  shortcut below it and page actions at the trailing edge. Keep the chevron
  inside the keycap. Its left side records a shortcut and its arrow opens
  suggestions. Read-only keycaps in Settings have no arrow.
  The Dictation filter shows its selection in the menu label.
  Use `SectionLabel` for list headings and `VerticalHairline` before a side panel
  of width `Look.panelWidth`.
- **Forms**: Shortcuts and Dictionary write `Form` and `Section` with `.formStyle(.hairline)`
  (`App/HairlineForm.swift`): section headings, rows on the page with hairlines between,
  footers as notes. A labeled row is `LabeledContent`; a switch row is `SwitchRow`, which
  uses AppKit's `NSSwitch` because SwiftUI's own switch outside a grouped form takes no
  keyboard focus. `just snapshots` draws each window in light, dark and both with Increase
  Contrast (`-contrast`, `-contrast-dark`).
- **Pickers**: a control in the window that chooses a value (Dictation's app filter, a
  shortcut's suggestions, a provider's model list) opens a sheet with `PaperPicker`
  (`App/PaperPicker.swift`, `App/PaperSheet.swift`, logic in `MorseCore/PickList.swift`).
  Its trigger names the value (the app's icon and name, a key cap) with a quiet `chevron.down`
  after it. The sheet is Liquid Glass like the system's menus, with `Look.paper` behind the
  rows (`Look.Glass`) so they read over any page, and `Look.Float`'s shadow (`PaperSurface`).
  With Reduce Transparency or Increase Contrast it's solid `Look.sheet` with a one-pixel
  `Look.rule` edge (and no shadow with Increase Contrast). 10 pt corners, 4 pt padding,
  28 pt rows with 6 pt corners and no headers. Choices keep their order; the current one has
  a ✓, and one row at a time is shaded (`Look.selectedPage` on glass, `Look.selected` on
  solid), by pointer or arrow keys. Actions sit below a hairline in
  ink. More than seven choices adds a search that takes typing at once, as a system menu does, without taking the window's active look; typing matches
  the start of words. Return picks, Esc clears the search and then closes, a letter jumps
  when there's no search, and a click elsewhere or switching apps closes it. It opens below
  the trigger, or above when there's no room, and lines up with the trigger's leading edge,
  or its trailing edge when the trigger ends a row. It never animates. Menus in the window that hold actions (Dictation's ⋯, Use
  defaults) use the same sheet: a setting that turns on and off is a choice with a ✓, and one
  that deletes something asks first. Right-click menus, the Control bar's commands and the
  menu bar popover's Assistant switch stay the system's own: the Control bar floats over
  other apps, and a sheet that takes the keyboard would close the popover. The Assistant switch's row still ends in a quiet `chevron.down`.
- **Space**: `Look.Space.x2` … `x32` (2, 4, 6, 8, 12, 16, 20, 24, 32). Menu-like rows use
  `Look.Row.inset` (10) and `Look.Row.compact` (28); rows with a subtitle
  `Look.Row.regular` (44).
- **Corners**: `Look.Radius.xs` 3, `sm` 6, `md` 10, `lg` 14, `xl` 22, or a capsule.
- **Symbols** take the font of the text beside them. Icon-only buttons get
  `Look.hitTarget` (22), `.help(…)` and an accessibility label.
- **Motion**: enter 200 ms, exit 150, a crossfade's old face 100, shape changes 250 on the
  drawer curve, settle 300; nothing in the window animates on navigation. The values live
  in `MorseCore/MotionDuration.swift`. The pill, `MarkMotion` and the Control
  companion use them. App views reach them through `Look.Motion`.

## Feedback and overlays

- Rows name their copy action. Keep failed edits and their error together in Dictionary.
- The sidebar companion looks at the selected page until the pointer enters
  the active window. Only the eyes move. Use the 150 ms hover timing and stop
  tracking when the pointer leaves or the window becomes inactive. Reduce
  Motion keeps the eyes centered. A successful copy replaces the eyes with
  a smile while the history row says “Copied”. Navigation stays instant.
- Use one physical pixel of `Look.rule` for section separators. Disable
  implicit animation on that fill. Increase Contrast uses the stronger token pair.

## Voice and glow

The companion stays beside both voices.

**Glow means Morse is speaking.** Someone watching the screen should be able to tell
who has the floor, even with the sound off. Use one continuous rim on the floating
voice pill. Keep all other surfaces quiet, including other glass overlays.

| Moment | What appears in the pill | Glow |
|---|---|---|
| At rest | Faint companion with a dot. Hover shows the shortcut. | Off |
| You hold the key | Seven live bars to the left of the companion. Release to finish. | Off |
| You tap or start hands-free | Same bars. Hover reveals Finish. Tap again or click the pill. | Off |
| Morse waits for text or audio | Three dots beside the companion. A slow cleanup may name its provider. | Off |
| Morse speaks | Three bars inside a chat bubble follow the reply. Esc stops the answer. | On |
| Text lands | Briefly brighten the mark inside the capsule. | Off |
| Access is blocked, a download starts or something fails | Show the lock, progress or recovery action. | Off |

### The mark becomes the meter

The idle dot opens into seven bars to the left of the companion as the
27 × 16 pt resting capsule grows to 72 × 30 pt. The middle bar is the dot
itself. VoiceOver hears that dictation started. Nothing plays a tone.
When Morse speaks, a small bubble sits just above and to the
left of the companion in a 54 × 30 pt capsule. Its tail points toward the
companion’s cheek. Three cutouts follow the current sentence and settle
into dots during pauses. The bubble stays visible when accessibility
settings turn the glow off.

Click anywhere on the hands-free capsule to finish. On hover, leave the companion
visible and replace the bars with **Finish** inside the same bounds. Starting by
mouse keeps the bars until the pointer leaves and returns. Name the action for
VoiceOver even while hidden. Held dictation, waiting and speech pass clicks through.
Esc remains available while speaking. Never show a control that looks clickable
unless it performs an action.

### What triggers the light

- Start at the first playback event. Keep the rim steady through pauses between
  sentences in the same reply. Release it on completion, cancellation, failure or
  interruption. The next listening or waiting state must never inherit it.
- Read dictation and playback levels 20 times a second. Silence settles the bars. Volume changes only their height. Keep the glass still.
- Use `Look.voiceGlow` on two concentric capsule strokes. The outer stroke is
  6 pt at 65% opacity with 4 pt blur. The inner is 2 pt at 80% with 2 pt blur.
  Keep the 8 pt shadow allowance. Check the ends and lower edge for clipping.
  No hotspots, traveling highlights, pulsing, tinted text or filled centers.
- Keep the glow out of Dictation, Assistant history, Dictionary, Settings, the menu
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

Marks are drawn in `MorseOverlay`, which can't import `App/`; their colors in `MarkStyle`
copy `Look`'s by hand, so change both together.

## The check

`scripts/guards.sh` counts design literals per `App/` file: fixed font sizes, raw colors and named
hues, numeric corner radii, and paddings or spacings off the scale.
`scripts/design-literals.txt` lists what each file still has; counts only go down. After a
migration, `scripts/guards.sh --update-design` lowers them. A literal that has to stay ends
in `// guard-ok: <why>`.
