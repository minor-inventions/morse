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
In Drive, typing and waiting have no extra cursor; Background mode has its own (below). The drawings take no input,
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

## The Do cursor and the lit window

A computer task (⌃⇧Space) shows where it works, so with the sound off anyone glancing at the
screen can tell where Morse is acting, what it's about to do and how to stop it, and Morse
leaves alone every part of the screen it isn't using. Code: `WorkOverlay` (panels, lit window,
Drive's edge), `CompanionCursor` and `CompanionPlan` (the cursor), `WorkArea` (the light's
geometry) in MorseOverlay; `Activity` in MorseDo says what each step is about to do;
`App/Do/DoPresence.swift` connects them.

### Why this look

Savi picked it on 2026-12-22 from a sheet of three cursors (Morse's face, an ink arrow
labelled "Morse", a dot) and four ways to mark the work (just the cursor, a lit window, a
live peek card, a full takeover), each played on the same task. The face won because its
eyes can say what Morse is doing and no other agent's cursor looks like it. The lit window
won as the default because it marks one window and leaves the user's pointer, keyboard and
other windows alone; the cursor alone was too easy to lose, and a takeover stops the user
working. From the market research: keep the indicator lit between steps (one that flickers
per step made Stop impossible to hit), and never pulse (an endless glow was reported to load
the GPU).

### The cursor

A small dark point with the 27 × 20 pt face (`CursorArt.face()`) riding below-right of it,
drawn beside the user's pointer and never moving or replacing it. The face changes side when
below-right would leave the window or cover the control next to the target. On a named control
the tip stops 3 pt inside the edge the face hangs from, a third of the way along, so the face
stays off its label; a control under 24 pt wide is pointed at in its middle.

| State | What the face does |
|---|---|
| Moving | Travels in under 300 ms (`CompanionMotion.longestTravel`) alongside the step, eyes leading |
| Clicking | One nod (to 86%, 160 ms) and a warm ring from the exact click point (300 ms) |
| Typing | Parks just after the caret, at its foot, eyes down; into a named field, by that field unless the caret is in it |
| Waiting | 700 ms after a step with no new one, or during a countdown, eyes up; it holds still |
| Asking first | Holds still, eyes up, beside the countdown's existing ring |
| You took over, or stopped | Fades where it was |
| Done | One blink, then it fades |

### The overlay

- **Background mode (B, the lit window).** The window Morse acts in gets a 2 pt warm edge just
  outside it, a 1.5 pt pale halo beyond that and a still glow outside. A dark capsule tab sits
  6 pt above the window's top edge (below the bottom edge if there's no room, inside the top
  edge for a window that fills the screen): the face, "Morse is working here" and a quiet
  "esc esc to stop". It lights on the first step, follows the window (the window list is read
  every 100 ms while lit) and stays on until the run ends. Minimised or on another Space it goes
  dark and comes back with that window, never moving to another window of the app. A click
  outside the planned window lights the window it lands in. Windows in front of it cover the
  edge, glow and cursor as they cover the window; a tab that would be covered hides.
- **Drive mode (D, the takeover).** A 3 pt warm edge round each display with a still glow
  falling inwards, every other window dimmed, and the pill says "Morse has the pointer · move
  the mouse to take over". Drive's click and drag feedback stays `DriveCursor`.
- **The live peek (C), in Background mode only.** When the lit window is hidden (off screen,
  minimised, on another Space, under half of it visible, or the cursor's spot covered), a card
  opens in the bottom-right corner of that window's display, 16 pt in from the usable edges
  (above the Dock): a live picture of that one window with Morse's cursor drawn on it at 0.65
  of its size, under a header with the face, "Working in <app>" and "esc esc to stop". The card
  is 300 pt wide; the picture fits the window into at most 288 × 196 pt, never enlarged, with
  the same 2 pt warm edge. It opens after 200 ms hidden (two window-list reads) and closes
  after 300 ms back in sight (three), so a window passing behind another doesn't flash it.
  Why there: about a fifth of a 1440 pt display across and under a quarter of a 900 pt one
  high, big enough to see the text being typed, small enough to leave the work alone. The
  bottom-right corner is far from the pill, which sits centred, and below where notifications
  arrive, and it's the last place the eye sweeps to. It shows 15 frames a second and stops
  the moment the window is back, the run ends or you stop it. It never shows in Drive (the
  takeover already shows the whole screen), and closes at once while a password field has focus
  or sits in the window. It opens with a 200 ms fade and a grow from 96%, and closes with a
  150 ms fade; with Reduce Motion it only fades; with Increase Contrast or Reduce Transparency
  the card is solid with no shadow. Stills: `do-peek-{light,dark,busy,contrast}.png`.

### Rules

- Nothing waits for a drawing: the executor reports each step without waiting, and the cursor
  moves alongside it.
- Warm ink only for Morse's marks; colors come from `MarkStyle`.
- The panels take no input. Morse's own pictures leave them out with its other windows. Drive's
  are also kept out of captures, so its click check never mistakes them for a window on top,
  and so is the peek, so a screen share or recording never shows the window it pictures.
- No edge when a password field sits within 48 pt of the window's edge, and no cursor near one
  or while one has focus.
- Reduce Motion: the cursor fades from place to place and the click ring fades in place.
  Increase Contrast or Reduce Transparency: a solid halo and no glow.
- `just snapshots` draws every scene over light, dark and busy desktops (`do-*.png`,
  `WorkOverlay.stills`).

