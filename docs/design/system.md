# Design system

Morse shares design tokens in `App/Look.swift` (the share cards' fixed Terminal and Paper
looks in `App/LookCard.swift`, and inks that ignore the Mac's appearance, such as illustrations and
the New Year hat, in `App/LookInks.swift`) and components in `App/LookParts.swift`.
The window
and typeface decisions update the
original design system.
The [December 2026 audit](https://claude.ai/artifact/GuM6SvHoYzdEvr34btmqF7)
is private to Savi.

## Using it

- **Color**: `Look.ink` for text, `Look.quiet` for everything around it, `Look.paper2` for an
  object on the page, `Look.rule` for edges, `Look.hover` and `Look.selected` for rows.
  `Look.accent` is a fill for the one action that moves you forward; as text it's
  `Look.accentText`; what floats uses none (see [What floats](#what-floats)).
  Problems are `Look.danger`, attention `Look.warning`, passed checks
  `Look.success`. Reserve `Look.recording` for the voice strokes and microphone control.
  Never a hex value or `.red`.
  For now the accent is neutral, near-black on light paper and white on dark, until the color
  work; words on an accent fill are `Look.onAccent`. Links are ink too (`Look.windowLink`),
  underlined.
- **Buttons**: every text button in the window is a `morseButton()` capsule, one shape,
  size and weight. At most one per screen is `morseButton(primary: true)`, the accent fill
  for the action that moves you forward; the rest are neutral, a `Look.hover` fill inside a
  `Look.rule` hairline. Icon buttons, links (`settingsLink()`), rows, alerts and menus keep
  their own looks, and so do the pill and the assistant's card.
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
- **Window**. Dictation, Assistant, Dictionary, Insights and Settings share one window.
  Insights shares the window background and Allo with Dictation. Use rounded Allo for
  speed (84 pt on Insights, 44 pt on Dictation) and the 22 pt totals on Dictation.
  Set Insights rows at 14 pt on a 22 pt line with tabular digits for aligned counts.
  Measure each phrase in its own face against the fixed tape cells. Both share cards
  use the same Allo headline layout at a fixed export size.
  `InsightsLayout` fits the page to the window:
  from `spread` columns it's a spread (this week left, the tape right, a `VerticalHairline`
  between) and it stops growing at `measure`; narrower, it's one column. At the window's
  least width each week's label and total sit on a row above its marks, and a line too long
  wraps under its value (`InsightsLayout.flow`): nothing on the page ends in "…".
  Only the share cards keep a fixed look.
  `SidebarLayout` reserves 200 pt for its inset glass sidebar and 52 pt for the top row.
  `WindowGlass` lets the desktop's color through the page: popover material
  under a light layer of paper. Keep long text on this
  continuous surface. On macOS 27 the sidebar tries the untinted Inspector preset
  to keep a warm gray over white windows. If the preset is unavailable, it uses
  the same regular glass as navigation controls. Other versions use regular glass
  where available and regular material on macOS 15. Reduce Transparency or
  Increase Contrast keeps both surfaces solid. The Morse mark and name sit
  together below the controls. The 36 pt companion stays beside the name.
  Sidebar buttons use a capsule, a 40 pt minimum height (`Look.Row.navigation`),
  4 pt gaps and an 8 pt inset from the glass.
  The normal page title aligns with the Morse wordmark. Details keep a round
  back button beside the title. Inset titles and content together by 32 pt,
  or 20 pt in narrow layouts. Keep history within 680 pt and forms within
  600 pt. Dictation and Assistant share a native switch beside the title, a
  shortcut below it and page actions at the trailing edge. Assistant puts the
  model and settings gear there, or just the gear at narrow widths. Keep the
  chevron inside the keycap. Its left side records a shortcut and its arrow
  opens suggestions. Read-only keycaps in Settings have no arrow.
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
  (`App/PaperPicker.swift`, `App/PaperSheet.swift`, logic in `MorseShell/Settings/PickList.swift`).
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
  that deletes something asks first. Right-click menus and the
  menu bar popover's Assistant switch stay the system's own: a sheet that takes the keyboard
  would close the popover. The Assistant switch's row still ends in a quiet `chevron.down`.
- **Picture choices**: when a setting is about where something shows or how it looks, show each choice as a
  small picture (`App/PositionPreview.swift`) instead of a `PaperPicker`: two to four cards in a row, a
  title under each, a 2 pt ink edge on the current one and one note below. Draw them with the code that
  makes the real decision.
- **Space**: `Look.Space.x2` … `x32` (2, 4, 6, 8, 12, 16, 20, 24, 32).
  New marks take their size and offsets from it too; if one looks wrong, try the next step, not a number
  in between. Menu-like rows use
  `Look.Row.inset` (10) and `Look.Row.compact` (28); rows with a subtitle
  `Look.Row.regular` (44).
- **Corners**: `Look.Radius.xs` 3, `sm` 6, `md` 10, `lg` 14, `xl` 22, or a capsule.
  While Morse is no deeper than the menu bar he takes Apple's own corners instead (`PillHousing.corner`).
- **Symbols** take the font of the text beside them. Icon-only buttons get
  `Look.hitTarget` (22), `.help(…)` and an accessibility label.
- **Motion**: enter 200 ms, exit 150, a crossfade's old face 100, shape changes 250 on the
  drawer curve, settle 300; nothing in the window animates on navigation. The values live
  in `MorseCore/MotionDuration.swift`. The pill, `MarkMotion` and the Control
  companion use them. App views reach them through `Look.Motion`.

## What floats

The notch, the pill, their chat and the drawing window share one kit, `App/Lit.swift`.
`just snapshots <folder> MORSE_SNAPSHOT_PARTS=1` draws every part of it from the app's own
code: `parts.png`, and `parts-plain.png` for Reduce Transparency and Increase Contrast.
`pill-motion.md` says how the light moves.

- **One meaning per color.** White is normal, green a finished task, amber a problem. Nothing
  else is green or amber: a link is white and underlined, the best row of a table is bold,
  and a question waiting for you is plain white. For words use `Lit.Tone.ink`.
- **More light, more to press.** `litGlass` and `litInk` take a level: `still` to read, `press`
  for a button, `ready` for the one to press next. A button with words is `litButton`.
- Every lit part names its plain look in `else:`, and it follows the same colors.
- Where you write is solid.
- **Pictures** have their own colors. `Look.visualLine` draws lines in the light's white,
  `Artwork.gold` marks the part in question and `Look.visualOffline` the part that's broken.
  Code samples keep their syntax colors. Marks on your screen use the warm ink in [marks](marks.md).

## Feedback and overlays

- Rows name their copy action. Keep failed edits and their error together in Dictionary.
- The sidebar companion looks at the selected page until the pointer enters
  the active window. Follow with the eyes over 150 ms and stop tracking when
  the pointer leaves or the window becomes inactive. Blink every 5–10 seconds
  while awake. After 30 seconds of stillness, let the head droop and eyes close.
  Pointer movement, a window drag or navigation wakes the companion. Lean
  toward a nearby pointer and let the eyes lag when the window moves.
  Two changes of direction over the head earn a smile. Holding for 240 ms
  squishes the face and releasing springs it back without a wink.
  Clicking the mark starts a 740 ms greeting. The dot hops first,
  then the head tilts and winks. Three clicks during that greeting trigger
  spiral eyes and a 1.25 s wobble. Reduce Motion keeps the eyes centered,
  skips idle and gesture motion and shows a still wink or still spirals. The copy smile takes priority
  while the history row says “Copied”. After a new Dictionary entry saves,
  glance toward the form and nod once. Navigation stays instant.
- Option-click the sidebar companion to signal HI, OK and M in turn. Every
  seventh greeting winks with the other eye. The Updates icon follows the
  pointer. Five clicks on the icon open the dot playground.
  Reduce Motion skips the signals, tracking and automatic bouncing.
- The Insights tape celebrates a crossing once when visible that day. At
  10,000 words the head hops. From 100,000 the dot perches on the head,
  circling it at each million. Keep the shared card and snapshots still.
- Use one physical pixel of `Look.rule` for section separators. Disable
  implicit animation on that fill. Increase Contrast uses the stronger token pair.

## Voice

The companion stays beside the voice. Someone watching the screen should be able to tell
what Morse is doing, even with the sound off.

| Moment | What appears in the pill |
|---|---|
| At rest | Faint companion with a dot. Hover shows the shortcut. |
| You hold the key | Seven live bars to the left of the companion. Release to finish. |
| You tap or start hands-free | Same bars. Hover reveals Finish. Tap again or click the pill. |
| Morse waits for text or audio | Three dots beside the companion. A slow cleanup may name its provider. |
| Do it listens, works, speaks or ends | Its own faces: one line, the step with what Morse said, or the countdown (`pill-motion.md`). |
| No text destination | Center up to two lines of ordinary text above a checkmark and “Copied · ⌘V to paste” for five seconds. Fit the capsule to the text up to 400 pt wide. |
| Text lands | The mark brightens and nods once inside the capsule. |
| A meeting starts, is recorded or is written up | What it is and its buttons, for a moment. Then only a question mark, a red ringed dot (with the time in the pill), a pulse or a check, until the pointer is over it. |
| Access is blocked, a download starts or something fails | Show the lock, progress or recovery action. |

### Morse's dot

Morse is a dash with one dot on his left. They're one character: never draw him without it
(`App/MorseDot.swift`). The dot is always on the left and he's always on the
right. The camera sits between them in the notch, 4 pt in the resting pill, and any words go between them
(`MorseRow`), never after him. A cancel or dismiss button goes before the dot. In both:

- At rest and ready he has his one dot. While he works it's dot, dash, dot. A voice's bars, a check or a badge
  take its place, never sit beside it.
- It's a true circle, `Look.dotSize` across: 8 pt, half his 16 pt head. At rest the pill draws both at three quarters: 6 and 12.
  In the notch it sits as far
  left of the camera as his face sits right of it, 24 pt. Draw it once:
  copies stacked on one spot fill in its soft edge, so it looks square and won't dim.
- Color never changes its size or place. It turns green or amber with him. White is normal and `Look.waitingDot` means a coding agent
  waits. Red with a ring around it means a meeting is recorded. A crossed-out
  microphone on the red means the user is muted, and a pencil means a note to themselves. Asleep, it dims with him.
- One dot means he's at rest or ready. Dot, dash, dot means he's working, so never use it for
  anything else.
- Larger drawings of him scale the dot with the head. A list's bullets and the working pulse aren't his
  dot and keep their own sizes.

### The mark becomes the meter

The idle dot opens into seven bars to the left of the companion as the
32 × 16 pt resting capsule grows to 72 × 30 pt. The middle bar is the dot
itself. VoiceOver hears that dictation started. Nothing plays a tone.

Click anywhere on the hands-free capsule to finish. On hover, leave the companion
visible and replace the bars with **Finish** inside the same bounds. Starting by
mouse keeps the bars until the pointer leaves and returns. Name the action for
VoiceOver even while hidden. Held dictation and waiting pass clicks through.
Never show a control that looks clickable unless it performs an action.

- Read dictation levels 20 times a second. Silence settles the bars. Volume changes only
  their height and, more slowly, the light around the glass. Keep the glass still.
- The light means something is going on, and its color how it went. It never flashes, and it stops
  when Morse has nothing to do. No tinted text or filled centers on the pill. The
  contrast outline on a drawn mark helps it read over a busy background and stays neutral.
- Increase Contrast or Reduce Transparency uses opaque glass-free controls. Preserve the
  voice cue in shape and in VoiceOver. Reduce Motion skips resizing and level interpolation.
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
