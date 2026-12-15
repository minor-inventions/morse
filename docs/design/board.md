# The board

When a picture explains better than words, the assistant draws one on a board of its own
while it talks: boxes and arrows for how something works, a timeline, a table that compares
options, or a few bars. Decision record 36 says why and the rules; this is how it looks and
moves. Code: `Packages/MorseKit/Sources/MorseOverlay/` (`Visual.swift` reads the brain's tags,
`BoardLayout.swift` places pieces, `BoardPainter.swift` and `BoardPieces.swift` draw,
`BoardStyle.swift` holds the look and the timings, `Board.swift` decides when,
`OverlayBoard.swift` is the panel on screen). Film: `just marks-film <folder>` (the
`board-*` scenes).

## What the brain writes

The tags go in the answer it already streams, each just before the sentence that explains it.
Morse takes them out before anything is spoken, as it does marks.

| Tag | What it adds |
|---|---|
| `[[board flow "How a fridge stays cold"]]` | Opens the board: its kind (`flow`, `timeline`, `compare`, `chart`), a short title and, for charts, a unit |
| `[[node c "Compressor"]]` | A box, with a short id for arrows |
| `[[edge c o "hot gas"]]` | An arrow between two boxes, words optional |
| `[[event "1957" "Sputnik"]]` | A point on the timeline |
| `[[columns "SQLite" "Postgres"]]`, `[[row "Setup" "a file" "a server"]]` | A table's options, then one row per point |
| `[[bar "Q4" 1.7]]` | A bar |
| `[[focus c]]` | Puts the ink back on a box already drawn |

At most eight boxes or bars, six events or rows, four columns: as many as fit without any
text dropping under 11 pt. Anything that doesn't fit the board it's on is dropped and counted
(a row on a flow, an arrow to a box never drawn, a second board). An answer can mark
the original window while drawing one board or canvas beside it (proposed ADR 0055).

## The look

Decision record 41 (it extends 36). A canvas on glass, the same for the board and the canvas
page, light or dark with the Mac and switching live when it changes.

- **The panel** is Liquid Glass (`NSGlassEffectView`; the popover material before macOS 26)
  with the desktop showing through, 26 pt corners, a soft shadow outside the glass and no
  title bar. It's up to 744 pt wide and only as tall as what's on it plus its frame, from 156 to
  520 pt. Its largest size is centred a little above the middle of the display the front
  window is on, clear of the pill and the walkthrough controls. With a source
  mark, the panel fits beside the target where space permits. The controls move
  above a low target or beside a tall one when there's room. The panel reserves
  that space before the controls appear and grows down from its top edge. A new
  mark below a short diagram leaves it still. Morse checks again as it grows.
- **On the glass**: a dot grid every 20 pt, and the title small (12 pt semibold, full-strength
  text) with a dot of ink at the top left, like a frame's name on a Figma canvas.
  In dark mode the letters have a soft shadow so the title stays readable over
  bright windows. The glass has no tint.
- **The frame**: a near-solid card (97%) with 14 pt corners, 20 pt in from the panel's
  sides and bottom, holding the picture with 20 pt round it. The picture has 664 × 420 pt
  at most. While a canvas page loads, the frame is an empty dashed outline in ink.
- **Morse's cursor**: a small arrow in ink with a white edge, at the bottom-right corner of
  the newest piece (or the lit step), moving there on the drawer curve.
- **Colours** (`CanvasTheme.swift`), solid so they keep their contrast on the frame over
  any wallpaper. Text, labels and the frame are Morse's paper and ink, the same as `Look` in
  the app (ADR 0061, 0062):

| | Light | Dark |
|---|---|---|
| Text, strokes (`--fg`) | `#21201E` | `#F2F1EE` |
| Labels, captions (`--muted`) | `#6C6964` | `#A6A39D` |
| Ink, the step being spoken (`--accent`) | `#C23610` | `#FF7046` |
| Rules (`--line`) | text at 16% | text at 14% |
| Filled shapes (`--surface`) | text at 6% | text at 7% |
| Frame | `#FBFAF8`, 97% | `#1F1E1C`, 97% |

Canvas pages also get six hues for meaning (ADR 0042), one per part or system with a legend.
Each is solid and passes 4.5:1 on the frame over pure white and pure black, and is at least
20° of hue from the others and from the ink (`CanvasLookTests`):

| | Light | Dark |
|---|---|---|
| `--red` | `#BE123C` | `#FB7185` |
| `--amber` | `#975A00` | `#FBBF24` |
| `--green` | `#1A7F37` | `#4ADE80` |
| `--teal` | `#0B7A75` | `#2DD4BF` |
| `--blue` | `#1D5FD6` | `#60A5FA` |
| `--purple` | `#7E3AF2` | `#C4B5FD` |

The canvas page gets the same colours as CSS variables, with `--bg` transparent: pages the
brain writes use them and paint no background of their own. The old names `--ink`,
`--chalk`, `--dim` and `--box` still work. Text on the frame passes 4.5:1 over pure white
and pure black (`CanvasLookTests`). On the real glass the worst measured cases were the ink
at 4.9:1 and the title on bare glass at 5.5:1. One typeface, the system's, at 12–17 pt.

| Kind | Laid out as |
|---|---|
| flow | Boxes in layers left to right, a box one layer after the box its arrow comes from; four to a row, then the next row. An arrow back along a row loops over the top; one wrapping to the next row elbows down through the gap; one back up to an earlier row runs out to the left and along a lane above that gap, so arrows never cross |
| timeline | Events along a line that grows to reach each one, words alternating below and above |
| compare | A table growing down, options across the top, rules between rows |
| chart | Bars left to right with their numbers; when a bigger one arrives the others rescale together |

Nothing drawn ever moves on the board. The view fits the frame's width, top first. When a
new piece needs room, the panel grows down and the view widens, both on the pill's drawer
curve, like a camera stepping back. Tables grow down a row at a time; timelines keep room
for five events from the start, so they don't drift as they fill.

## Motion

Marks' rules (decision records 28 and 31): strong ease-out, under 300 ms, nothing from zero
size, out the way it came and quicker.

| What | How | Time |
|---|---|---|
| The panel | fades in rising 10 pt with its first piece | 220 ms, ease-out |
| The panel growing to fit | grows down; its top stays put | 300 ms, drawer curve |
| A box, event, row or bar | fades in from 96%; a bar grows up from its base | 200 ms, ease-out |
| An arrow or the timeline's line | draws on like a pen; the head follows | 250 ms, ease-out |
| Pieces in one sentence | one after another, 120 ms apart, at most two steps | |
| The view making room, bars rescaling | drawer curve | 300 ms |
| Leaving | the panel fades out, dropping 10 pt | 150 ms, ease-out |
| Reduce Motion | fades only: nothing draws on, grows, slides or rescales | 150 / 120 ms, ease |

## When

- The board appears with its first piece, when the voice starts the sentence that piece was
  written before. A `[[board]]` tag alone shows nothing.
- Each later sentence adds its pieces as it starts, in ink; earlier ones turn chalk.
- It stays for follow-ups. Arrows on the separate control strip revisit diagram
  steps already shown, without another model call. The arrows and step count
  share a glass capsule. Walkthrough actions and the close button have their own
  surfaces. The primary action is charcoal on light glass and pale on dark glass.
  Reduce Transparency or Increase Contrast makes the controls solid. Esc ends the session.
- It shows the brain's words, never the screen, so unlike marks it doesn't need the window to
  stay put. It never takes a click, a key or focus.

## The film

`just marks-film <folder> checkout` shows a marked test failure beside a comparison of two
totals. `just marks-film <folder>` films the board scenes after the marks: how LLMs work (a flow that
wraps and loops back), Postgres, MySQL and SQLite compared (a table), revenue charted from
the mock's Totals table (bars), and the space race with Reduce Motion (a timeline). The
answers go through the real parser, sentence cutter, builder and stage, and the frames are
drawn by the app's own painter at 30 fps. The line under the window is for review only.

## The canvas

With a cloud brain, the canvas replaces the board (ADR 0039): a page the brain designs in HTML
and SVG whenever a picture helps. Local brains keep the board. Same place, same glass, frame
and ink. The brain is told the page area the panel reports (`BoardStyle.canvasPage`, 664 pt
wide and up to 420 tall) with each question; shorter pages are fine, as the panel is only as
tall as the page needs. Pages color only with the panel's theme variables (`--fg`, `--muted`, `--accent`,
`--line`, `--surface` and the six hues) and leave their background transparent. A physical thing
is drawn as itself, cut open or from the side, with leader lines to its labels (ADR 0042). The brain starts with
`[[canvas "Title"]]`, says one or two sentences that answer in brief, writes the page in a
code block, then walks through it with `[[step 1]]`, `[[step 2]]` before the sentences that
talk about each part. The brief it gets (`CanvasCapability.brief`) gives the contract, what's
taken out, design rules and five worked examples (three that draw the thing itself: a car, an engine's
four strokes and a fridge; a worked calculation; a comparison).

| When | What shows |
|---|---|
| The `[[canvas]]` tag is read | The panel fades in with the title and an empty dashed frame, Morse's cursor inside it, before a word is spoken |
| The intro is spoken | The frame fills in; the page streams in top to bottom, each new part fading up 4 pt (200 ms ease-out), and the panel grows down to fit; updates are batched to one every 100 ms |
| A sentence with `[[step n]]` starts | The page's parts marked `data-step="n"` turn ink (text, borders, SVG strokes and SVG text) and the cursor moves to them; the last ones go back to chalk |
| The page is too big for the panel at its largest | It's scaled to fit, down to 85%; past that it's cut |
| 3 s after the voice, or Esc | As the board |

Reduce Motion: fades only, and the page's own CSS animations, transitions and SMIL are taken
out, so it shows as written. The sandbox is in ADR 0036 and 0039 and the threat model,
section 11. The film's `canvas-compare-databases` and `canvas-heat-pump` scenes run the real
web view offscreen; WebKit pauses CSS motion in a page it can't see, so the film draws the
panel's fade and growth itself and the page's own parts appear without theirs.
`just marks-film <folder> --stills <answers.jsonl>` draws every answer of a bench run as a
still, with a contact sheet.

The film draws a stand-in for the glass (the mock behind, blurred and tinted), since only
the window server draws the real one; `--light` films the light appearance. `morse-marks
<folder> --live [wallpaper]` puts the real panels on screen for a second each, over a
wallpaper, white and black in both appearances, and photographs them. It also switches
from light to dark while a panel is open. It needs Screen Recording for the process
running it, never asks for it, and stops if it isn't granted.
