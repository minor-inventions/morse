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
(a row on a flow, an arrow to a box never drawn, a second board). An answer draws a board or
marks, whichever comes first, never both.

## The look

The pill's near-black (12% grey), 720 × 420 pt with 20 pt corners and a soft shadow, a little
above the middle of the display the front window is on, clear of the pill. Chalk-white boxes
and arrows; whatever the voice is on now is in the marks' warm ink, `#F05429`. The title sits
small and dim at the top left. One typeface, the system's, at 13–17 pt.

| Kind | Laid out as |
|---|---|
| flow | Boxes in layers left to right, a box one layer after the box its arrow comes from; four to a row, then the next row. An arrow back along a row loops over the top; one wrapping to the next row elbows down through the gap; one back up to an earlier row runs out to the left and along a lane above that gap, so arrows never cross |
| timeline | Events along a line that grows to reach each one, words alternating below and above |
| compare | A table growing down, options across the top, rules between rows |
| chart | Bars left to right with their numbers; when a bigger one arrives the others rescale together |

Nothing drawn ever moves on the board. When a new piece needs room, the view widens on the
pill's drawer curve, like a camera stepping back. Room for five rows or events is kept from
the start, so tables and timelines don't drift as they fill.

## Motion

Marks' rules (decision records 28 and 31): strong ease-out, under 300 ms, nothing from zero
size, out the way it came and quicker.

| What | How | Time |
|---|---|---|
| The panel | fades in from 96% with its first piece | 200 ms, ease-out |
| A box, event, row or bar | fades in from 96%; a bar grows up from its base | 200 ms, ease-out |
| An arrow or the timeline's line | draws on like a pen; the head follows | 260 ms, ease-out |
| Pieces in one sentence | one after another, 120 ms apart, at most two steps | |
| The view making room, bars rescaling | drawer curve | 300 ms |
| Leaving | the panel fades out to 96% | 160 ms, ease-out |
| Reduce Motion | fades only: nothing draws on, grows, slides or rescales | 150 / 120 ms, ease |

## When

- The board appears with its first piece, when the voice starts the sentence that piece was
  written before. A `[[board]]` tag alone shows nothing.
- Each later sentence adds its pieces as it starts, in ink; earlier ones turn chalk.
- It leaves 3 s after Morse stops speaking, like marks. Esc, the key or the wake word clears
  it at once.
- It shows the brain's words, never the screen, so unlike marks it doesn't need the window to
  stay put. It never takes a click, a key or focus.

## The film

`just marks-film <folder>` films the board scenes after the marks: how LLMs work (a flow that
wraps and loops back), Postgres, MySQL and SQLite compared (a table), revenue charted from
the mock's Totals table (bars), and the space race with Reduce Motion (a timeline). The
answers go through the real parser, sentence cutter, builder and stage, and the frames are
drawn by the app's own painter at 30 fps. The line under the window is for review only.

## The canvas

With a cloud brain, the canvas replaces the board (ADR 0039): a page the brain designs in HTML
and SVG whenever a picture helps. Local brains keep the board. Same place and
panel; the brain is told the page area the panel reports (`BoardStyle.canvasPage`) with
each question, and shorter pages are fine. Pages color only with the panel's
theme variables (`--fg`, `--muted`, `--accent`, `--line`, `--surface`) and leave their
background transparent. The brain starts with `[[canvas "Title"]]`,
says one or two sentences that answer in brief, writes the page in a code block, then walks
through it with `[[step 1]]`, `[[step 2]]` before the sentences that talk about each part.
The brief it gets (`AssistantPrompt.canvas`) gives the contract, what's taken out, design
rules and three worked examples (a flow, a worked calculation, a comparison).

| When | What shows |
|---|---|
| The `[[canvas]]` tag is read | The panel fades in from 96% with the title and three pulsing dots, before a word is spoken |
| The intro is spoken | The page streams in top to bottom, each new part fading up 4 pt (200 ms ease-out); updates are batched to one every 100 ms |
| A sentence with `[[step n]]` starts | The page's parts marked `data-step="n"` turn ink (text, borders, SVG strokes and SVG text); the last ones go back to chalk |
| The page is a little too big | It's scaled to fit, down to 85%; past that it's cut |
| 3 s after the voice, or Esc | As the board |

Reduce Motion: fades only, and the page's own CSS animations, transitions and SMIL are taken
out, so it shows as written. The sandbox is in ADR 0036 and 0039 and the threat model,
section 11. The film's `canvas-compare-databases` and `canvas-heat-pump` scenes run the real
web view offscreen; WebKit pauses CSS motion in a page it can't see, so the film draws the
panel's fade itself and the page's own parts appear without theirs.
`just marks-film <folder> --stills <answers.jsonl>` draws every answer of a bench run as a
still, with a contact sheet.
