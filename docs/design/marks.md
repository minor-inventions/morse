# The assistant's marks

Asked how to do something, Do it shows the way instead of doing it (guide mode): the planner
writes `point`, `circle`, `highlight` or `arrow` with a control's `#N` or a spot in its
picture (`PlannerPrompt`, `Guide.swift` in MorseDo), and the app draws it over the screen
(`App/Do/GuideMarks.swift`). This is how marks look and move. Code:
`Packages/MorseKit/Sources/MorseOverlay/` (`DrawnMark.swift` draws, `MarkStyle.swift` holds the
look and the timings, `Drawing.swift` decides when, `Placement.swift` keeps them in their
window and away from passwords). `underline` and `label` are drawn too, but the planner isn't
offered them. Ask, which first drew these marks while it answered out loud, is gone, and with
it the film tool (`just marks-film`) and the locator that found what a mark named.

## The look, and why this one

Three looks were drawn on the same window (with the film tool, plus the
research prototype's render):

| Look | What it is | Verdict |
|---|---|---|
| Pen | The prototype: a loose hand-drawn loop and curved arrows in red-orange | Reads as annotation, but it's the only hand-drawn thing in Morse. The mark is ruled, and the setup screen's brush mark was dropped for that reason |
| Ruled, dark ink | The mark's geometry in the pill's near-black | Fits the pill, but on a real window it looks like more UI: a focus ring, a selected button. On dark windows it disappears |
| **Ruled, warm ink** | The mark's geometry (straight lines, round ends, rounded rings) in the prototype's warm red-orange, with a thin white edge | **Picked.** Reads at once as "Morse is showing you this", on light and dark windows, and can't be mistaken for macOS's blue focus ring or for the app's own controls |

Savi left the look to the CTO (his standing instruction: decide and record why). The
options stay drawable so the call can be revisited.

The strokes use `#F05429`, 3 pt, with a 2.5 pt white edge under it. Words are in the
pill's own capsule (`#211F1B`, solid, white semibold 13 pt), so text Morse draws looks like
the pill that's talking. The companion uses the same dark fill, two white eyes and a pale edge.

| Mark | Drawn as |
|---|---|
| `point` | Morse points with one rounded finger. A laser reaches small or crowded targets. In a tight grid his dot grows a pointing tip |
| `circle` | In Guide, a hand beside a rounded ring 6 pt outside the element. In a countdown, just the ring. The shape is a capsule round a button, a soft rectangle (16 pt corners) round anything bigger |
| `highlight` | A reading lens for small controls with short labels, otherwise a 16% wash |
| `underline` | A ruled line 4 pt under the element |
| `arrow` | A 96 pt arrow, from a capsule when there are words |
| `label` | The capsule with the words, 10 pt beside the element: right, else left, below or above, whichever covers least |

## How Morse chooses a tool

The planner already chooses a Guide mark. `CursorPlan` tries ways to draw it locally.
A picture point gets a laser aimed at the exact pixel. If the beam is blocked,
the compact cursor points to that same pixel. On a control up to 16 pt across,
a laser lands just inside the edge to leave the label clear. For a larger
control the hand gets first try. The face stays clear
of nearby controls and the destination. Only the spot at the end of the beam glows.
If neither tool fits, Morse keeps his eyes in a small dot and the dot grows a tip.
On a named control the tip stops just short of the edge. Guide leaves the Mac pointer alone.

For a highlight on a small button, link, tab, menu item, checkbox, radio button or switch,
a pale lens shows its existing Accessibility label in larger dark type. The control must
be at most 24 pt tall with a one-line label of at most 18 characters. Fields and values
are excluded. The lens leaves the original control untinted and takes no picture.
If there is no room above or below, Morse highlights the control with the usual wash.

In Drive, Morse shows the hand when it posts a tagged left click. Accessibility presses
and other buttons stay unadorned. A drag gets a dark magnet with red and blue ends that
follows the actual drag. With Reduce Motion the magnet appears only at the drop.
Typing, waiting and background actions have no extra cursor. The drawings take no input,
and Morse excludes its own app from planner captures. A countdown keeps its plain ring.

## Where pointers and arrows come from

`ArrowGeometry` picks the way in. It tries eight: straight in to the middle of each
edge, and diagonally to each corner. Each is scored by how much of the things around the
target its shaft and capsule would cover: the target's own label, the field beside it, the
next button. The way that covers least wins; straight beats diagonal, and the side facing
the middle of the display beats the others, when they tie. Nothing goes off the display,
and a capsule never sits on the target. Rings and washes hug the frame Accessibility gave the
control, with 6 pt (ring) or 4 pt (wash) of room; a spot the planner named in its picture is
a 32 pt square round that point.

## Motion

The marks follow the pill's motion language (docs/design/pill-motion.md): strong ease-out,
nothing over 300 ms, nothing from zero size, exits quicker than entrances and the way they
came.

| What | How | Time |
|---|---|---|
| A ring, underline or arrow shaft | draws on like a pen (`strokeEnd`), fully opaque within its first quarter | 250 ms, ease-out |
| An arrowhead | draws on after its shaft starts | 160 ms later, 250 ms |
| The compact cursor | the dot grows a tip after 100 ms and folds back as it leaves | 200 ms in, 150 ms out |
| The Guide hand | the dot extends one finger after 100 ms | 200 ms, ease-out |
| The laser | the beam draws after 100 ms, the spot fades in after 220 ms | 250 ms beam, 200 ms spot |
| The Guide companion | slides 5 pt toward the target, with the tool following 35 ms later | 200 ms, ease-out |
| Nearby Guide targets in one window | eyes lead, the face stretches along the path and settles as the dot becomes the next tool | up to 300 ms travel, 230 ms settle |
| Drive click or drag | a nod on click, a lean into the drag and one blink on release | 280 ms before fading after release |
| A capsule or wash | fades in from 96% | 200 ms, ease-out |
| Leaving | strokes pull back from where they started; capsules and washes shrink to 96% as they fade | 150 ms, ease-out |
| Reduce Motion | a fade in, a fade out; nothing draws on, slides or scales | 150 / 120 ms, ease |

Should it move at all? Marks are seen a few times per answer, not a hundred times a day, and
the motion is the point: a ring drawing itself round the button is what pulls the eye there.
A mark that just appeared would be missed in a busy window. Exits are quick because by then
the user has looked.

## When

- A guide mark shows the moment the planner writes it, before the answer it goes with is
  read, so the eye is there by the time the thing is named.
- One at a time. A new one replaces the last (the old one leaves as the new one enters).
- Marks leave 3 s after the answer has left the pill. A new request, a stop or Esc clears
  them at once.
- A mark follows its window as it moves; the window resized or closed, another app in
  front, or a password showing, and it goes. It's never drawn on or near a password field.
