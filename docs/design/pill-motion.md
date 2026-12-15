# How the pill moves

The pill is the one thing Morse shows while you work (decision record 4). This is how it
gets from one state to the next. Code: `Packages/MorseKit/Sources/MorseCore/PillMotion.swift`
(the rules, tested), `App/PillView.swift` (the drawing), `App/PillPanel.swift` (the window).

## The idea: one shape

The pill is a single capsule. It never disappears and comes back as something else; it
changes size and fill, and what's inside it fades over. Idle, it's the faint mark. Press
the key and that same capsule darkens and grows into the voice bars. Let go and it narrows
to the three dots. When the text lands it shrinks back to the mark, stays bright for a
moment, then dims.

The capsule has one backing view (`App/PillSurface.swift`). On macOS 26 and later
it uses Liquid Glass. Its tint changes with the state. The white voice bars stay
on dark glass, even over a light window. Earlier systems use a tinted material.
Reduce Transparency or Increase Contrast gives the mark a solid background.
The voice levels move inside the capsule without resizing its glass.

Three parts move, and only these:

| Part | What changes | How |
|---|---|---|
| The capsule | width, height, fill, shadow | grows or shrinks from its bottom centre, which never moves |
| The face inside | which content shows | the new one fades in from 96% size and a 3 pt blur; the old one fades out, faster |
| The extras on a face | hands-free's clock and finish button, the slow cleanup's model name | fade in the same way as the capsule widens for them |

The capsule's edge clips everything inside it, so a face that's bigger than the capsule
so far is revealed as the capsule grows, rather than spilling out.

Faces are grouped so that states which are close share one: holding the key and
hands-free are both **voice**, so a quick tap (which starts as a hold and turns into
hands-free when you let go) keeps the same bars and only adds the clock and button.
Transcribing and a slow cleanup are both **dots**.

## Should it move at all?

The motion rules say an action done from the keyboard a hundred times a day shouldn't
animate, because the animation stands between you and what you asked for. Nothing waits
for the pill. The mic is recording from the moment
the key goes down, and the voice bars are live from the first frame. The pill is a
status light, and its motion says where the state came from (the mark you were already
looking at). So it moves, but fast: 150 to 250 ms, never more than 300, and always
starting at full speed so the first frame already shows the answer.

What doesn't move: the voice bars glide between readings (20 a second) but nothing
bounces; the working dots stay still (decision record 11: the mark's states switch);
the hands-free clock just ticks.

## The curves

| Name | Curve | Used for |
|---|---|---|
| ease-out | `cubic-bezier(0.23, 1, 0.32, 1)` | growing out of the mark, shrinking back into it, hover |
| drawer | `cubic-bezier(0.32, 0.72, 0, 1)` | the dark capsule changing shape from one active state to another |
| ease | `cubic-bezier(0.25, 0.1, 0.25, 1)` | the bright mark dimming after a paste (a colour change) |
| linear | | the voice bars between readings, the download bar |

No ease-in anywhere. The first version used a strong ease-in-out for changes of shape,
as the rules suggest for things moving on screen. Filmed frame by frame, its slow start
left the capsule a few frames behind the hands-free clock it was making room for, so the
clock faded in clipped. The drawer curve starts at speed and still settles gently.

No springs: nothing here is thrown or dragged, and nothing should bounce.

## Every transition

"Grow" is the ease-out at 200 ms, "change shape" the drawer at 250 ms, "shrink" the
ease-out at 150 ms (a reply to you, so a little quicker than the grow), "hover" the
ease-out at 150 ms. The old face always leaves in 100 ms. These are `MotionDuration`'s
`enter`, `move`, `exit`, `hover` and `swap` (ADR 0061; until then 240 and 180 ms).

| From → to | What you see | Move |
|---|---|---|
| idle → listening (key held) | the faint mark darkens and grows into the voice bars | grow |
| idle → hands-free (wake word, or clicking the pill) | the same, straight to the wider hands-free shape | grow |
| listening → hands-free (a quick tap: let go) | the bars stay and slide left; the capsule widens; the clock and finish button fade in | change shape |
| listening or hands-free → working (let go, or finish) | the bars fade to the three dots as the capsule narrows | change shape |
| working → cleaning (cleanup slower than 1.5 s) | the dots stay; the capsule widens for the model's name | change shape |
| working → idle, pasted | the dots fade to the bright mark as the capsule narrows to the mark's size, still dark; after 450 ms the capsule and mark dim to idle over 300 ms | change shape, then ease |
| working → idle, nothing heard | shrinks straight to the faint mark | shrink |
| listening or hands-free → idle (Esc) | shrinks straight to the faint mark | shrink |
| anything → problem | grows (from idle) or changes shape (mid-dictation) into the message, its fix button and ✕ | grow or change shape |
| problem → idle (✕, or fixed) | shrinks to the faint mark | shrink |
| idle ↔ hover | the mark grows into the key's name, and back | hover |
| idle ↔ lock (secure input) | the faint capsule turns light and narrows around the lock | change shape |
| lock ↔ hover | the lock grows into the sentence about secure input | hover |
| download (first run) | grows into "Downloading… 42%"; the bar fills linearly, a quarter second behind; "Preparing" changes shape | grow, then change shape |
| download → hint | the message changes shape into "Hold ⌥Space and talk" | change shape |

The pasted beat answers "did it land?" (the design audit's third gap) without words:
a cancel or "nothing heard" goes straight back to faint, a paste lingers bright for half
a second. If you start talking again during that half second, the bright capsule just
changes shape into the bars.

## When things change fast

Every animation is a transition, not a keyframe sequence, so a new state picks up from
wherever the last one had got to. Tap the key twice in a quarter of a second and the
capsule turns around mid-grow instead of snapping back to the start. The pill always ends
in the last state asked for (`PillMotionTests`, "Tapping on and off and on quickly").
The dim-down after a paste is cancelled if anything else is shown first.

## Reduce Motion

With Reduce Motion on, the capsule changes size and fill at once, and only the faces
fade (150 ms in, 100 ms out, plain ease). No scale, no blur, no gliding bars.

## The assistant (coming)

The assistant (decision records 23 to 28, in progress) adds four states. They use the
same shape and the same moves; none needs a new curve:

| State | Face | Arrives by |
|---|---|---|
| looking (Morse is reading the screen) | a new **looking** face: the mark's dot, the dash as a thin open bracket | grow from idle, or change shape from voice |
| thinking | the **dots** face | change shape |
| speaking | the **voice** face, the bars following Morse's own voice | change shape |
| stopped (Esc, or the key) | the faint mark | shrink, like a cancel |
| answered | the bright mark, then dim | change shape, then ease, like a paste |

To add one: a `Pill` case, its line in `Pill.face(hovering:)` (a new `Face` only if no
existing face fits), and its drawing in `PillFace` in `App/PillView.swift`. The moves come
from the faces and fills; nothing else changes.

## Inside the window

- The panel is a fixed 520 × 72 pt and never resizes; only the capsule drawn in it does.
  That avoids resizing a window in step with its content, which AppKit does badly.
- The panel moves to the screen with keyboard focus at once, without animating. Its origin
  is rounded to whole points.
- The capsule's bottom edge stays put. A face sits on that edge, so where it's drawn never
  depends on a size that's still animating.
- A face that's leaving keeps the state it was made with; it doesn't redraw itself as the
  face replacing it.
- The click area is the size the capsule is heading for, not its size mid-animation.

## Seeing it

```bash
just snapshots .build/film MORSE_SNAPSHOT_FILM=only
```

```bash
scripts/pill-film.sh .build/film
```

The first plays every transition above on the real panel with made-up states and voice
levels (the mic stays off) and grabs 60 frames a second; the scenes worth a close look
are filmed again four times slower. The second stitches them into an MP4 and a GIF each.
`MORSE_SNAPSHOT_FILM=1` films them before the usual stills.

To judge the feel, watch the slow versions, then the real-speed ones, then dictate
for a day. Things a film can't show: whether 200 ms feels instant under your own finger,
and how the pill sits over your own wallpaper.
