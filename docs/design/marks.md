# The assistant's marks

While Morse answers out loud it can point at what it's talking about in the window it read:
a ring, a pointer, a highlight, an underline, an arrow with a few words, or a note beside
something. Decision record 28 says why and the rules; this is how they look and move.
Code: `Packages/MorseKit/Sources/MorseOverlay/` (`DrawnMark.swift` draws, `MarkStyle.swift`
holds the look and the timings, `Drawing.swift` decides when). Film: `just marks-film <folder>`.

## The look, and why this one

Three looks were drawn on the same window (`just marks-film <folder> --looks`, plus the
research prototype's render):

| Look | What it is | Verdict |
|---|---|---|
| Pen | The prototype: a loose hand-drawn loop and curved arrows in red-orange | Reads as annotation, but it's the only hand-drawn thing in Morse. The mark (ADR 0011) is ruled, and the setup screen's brush mark was dropped for that reason |
| Ruled, dark ink | The mark's geometry in the pill's near-black | Fits the pill, but on a real window it looks like more UI: a focus ring, a selected button. On dark windows it disappears |
| **Ruled, warm ink** | The mark's geometry (straight lines, round ends, rounded rings) in the prototype's warm red-orange, with a thin white edge | **Picked.** Reads at once as "Morse is showing you this", on light and dark windows, and can't be mistaken for macOS's blue focus ring or for the app's own controls |

Savi left the look to the CTO (his standing instruction: decide and record why). The
options stay drawable so the call can be revisited.

Every mark is one ink, `#F05429`, 3 pt, with a 2.5 pt white edge under it. Words are in the
pill's own capsule (`#211F1B`, solid, white semibold 13 pt), so text Morse draws looks like
the pill that's talking. No other colours.

| Mark | Drawn as |
|---|---|
| `point` | A 30 pt ruled arrow coming in from clear space, stopping 6 pt short. Not the dot-and-dash: stood on end it's Morse's `!` |
| `circle` | A rounded ring 6 pt outside the element: a capsule round a button, a soft rectangle (16 pt corners) round anything bigger |
| `highlight` | A wash of the ink at 16% over the element, 4 pt bigger, 6 pt corners |
| `underline` | A ruled line 4 pt under the element |
| `arrow` | A 96 pt ruled arrow from a capsule with the words, in from clear space like `point` |
| `label` | The capsule with the words, 10 pt beside the element: right, else left, below or above, whichever covers least |

## Where pointers and arrows come from

`ArrowGeometry` picks the way in (ADR 0032). It tries eight: straight in to the middle of each
edge, and diagonally to each corner. Each is scored by how much of the things around the
target its shaft and capsule would cover: the target's own label, the field beside it, the
next button. The way that covers least wins; straight beats diagonal, and the side facing
the middle of the display beats the others, when they tie. Nothing goes off the display,
and a capsule never sits on the target. Rings and washes hug the frame macOS gave, or the
box text recognition gave for a line or a few words, with 6 pt (ring) or 4 pt (wash) of
room. So "Permission denied" gets a ring round those two words, not the whole terminal.

## Motion

The marks follow decision record 31's language: strong ease-out, nothing over 300 ms,
nothing from zero size, exits quicker than entrances and the way they came.

| What | How | Time |
|---|---|---|
| A ring, underline or arrow shaft | draws on like a pen (`strokeEnd`), fully opaque within its first quarter | 250 ms, ease-out |
| An arrowhead | draws on after its shaft starts | 160 ms later, 250 ms |
| The pointer | fades in sliding its last 10 pt toward the target | 200 ms, ease-out |
| A capsule or wash | fades in from 96% | 200 ms, ease-out |
| Leaving | strokes pull back from where they started; capsules and washes shrink to 96% as they fade | 150 ms, ease-out |
| Reduce Motion | a fade in, a fade out; nothing draws on, slides or scales | 150 / 120 ms, ease |

Should it move at all? Marks are seen a few times per answer, not a hundred times a day, and
the motion is the point: a ring drawing itself round the button is what pulls the eye there.
A mark that just appeared would be missed in a busy window. Exits are quick because by then
the user has looked.

## When

- A mark shows when the voice starts the sentence it was written in. Models put the mark
  before the words it goes with, and the thing is usually named mid-sentence, so the mark
  lands a beat before it's named: what people do when they point.
- One mark per sentence. A new one replaces the last (the old one leaves as the new one
  enters).
- Marks normally leave 3 s after Morse stops speaking. A walkthrough can hold
  the last target while the user reads it. Scrolling or clicking during the
  walkthrough clears stale ink. Esc ends the session.
- An intentional loop during an Ask takes priority over selected text, then
  the resting pointer. A confirmed target can have a mark even while the board
  or canvas shows another part of the explanation.
- Before each one, Morse reads the window's frame again: moved, the mark moves with it;
  resized or closed, or another app in front, or a password showing, nothing is drawn.

## The film

`just marks-film <folder>` draws a mock document window, runs scripted answers through the
real parser, sentence cutter, checks and stage, and poses the app's own mark layers frame by
frame at 30 fps on the same curves. Each sentence lasts its length at 15 characters a
second. The line under the window says what's being spoken; it's there for review only, the
app shows no captions. Scenes: where's Settings (ring), how to export (pointer, highlight,
note), share (arrow, underline), stopped with Esc, Reduce Motion, a table cell found by
reading the picture (`read-off-the-picture`), and a thing that isn't there, so nothing is
drawn (`not-sure-no-mark`). The board's scenes follow (docs/design/board.md). The answers use the description marks
(`[[circle "Settings button"]]`) and go through the real locator.
