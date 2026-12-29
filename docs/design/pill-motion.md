# How the pill moves

The pill is the one thing Morse shows while you work. This is how it
gets from one state to the next. Code: `Packages/MorseKit/Sources/MorseShell/PillMotion.swift`
(the rules, tested), `App/PillView.swift` (the drawing), `App/BottomPill.swift` (its window), `App/PillPanel.swift` (what shows, and where).

## The idea: one shape

The pill is a single capsule. It never disappears and comes back as something else; it
changes size and fill, and what's inside it fades over. Idle, it's the faint mark. Press
the key and that same capsule darkens and grows into the voice bars. Let go and the waveform gives way
to a transcription label. When the text lands it shrinks back to the mark, stays bright for a
moment, then dims.

The pill, the chat and the notch are one material (`App/Lit.swift`): black that thins downward into clear
glass, with no rim, and a soft light around it. `PillBackdrop` in `App/ChatReveal.swift` draws the pill's.
The glass is Liquid Glass on macOS 26 and later and a tinted material on earlier systems.

- The light is a soft glow with small square pixels in it, 3 pt apart, that rests in the clear glass at the
  bottom and falls away outside it. The pixels are only outside the glass and fade in over its first 10 pt, so
  the glass itself holds a clean, smooth light, no row of dots draws a border, and they wrap the corners evenly.
  On tall glass they gather low instead of climbing the sides. A soft shadow just below the glass lifts it off
  light apps, where white light can't show. Each pixel is like an LED in a panel, with a faint dark housing
  around its light: over dark apps the light wins and the pixels read bright, over light apps the housing wins
  and they read grey, so the pattern and the meter show the same way over both. They sit on the screen's own pixels and
  hold still: they never breathe, pop or bend at the corners. It's white. A finished task turns it green and a problem amber, together with the
  mark and Morse, and it keeps its color while the glass closes. Pasted text stays white.
- It surrounds the pill. The taller the glass, the less reaches the top, so a full chat has none there.
  The sleeping pill has no light and thinner black.
- The pixels are a level meter: as you speak, rings of them light outward from the glass, by the phrase rather
  than the syllable, and settle back a few rings out when you stop. While Morse works they hold still. No drift,
  no sway, no wave. A change of state crosses over in 300 ms (`Look.Motion.settle`). Nothing redraws it unless
  the voice or what Morse is doing changes. `MorseShell/PillLight.swift` follows the voice and holds the color,
  `App/LitGlow.swift` crosses over and `App/Lit.metal` draws it. A still dither on the glow's color and edge keeps
  it from banding on black. The small glass pieces and Morse stay smooth.
- While you talk, and while Morse writes it down, the notch's glass is different on macOS 27: it hugs the black, about
  17 pt deep and round the lower sides, and its edge fades out instead of ending in a line. The pixels are under it, so
  the glass bends them, and a voice brings them a few points past its edge. In a pause they're a faint, even, still grid.
  Going up the sides the light, the glass and the fade all thin out together (`App/LitPixels.swift`, `lit_pixels` in
  `App/Lit.metal`). Its numbers are in `App/LitTuning.swift`; `just run MORSE_TUNE_LIGHT=1` moves them live.
- There, each dot is a red, a green and a blue dot in the same place, which is white. A loud sound pulls them a little
  apart, so color means only that Morse hears you, and it's gone when you stop. As in a lens, it's at the edge: inside
  the glass the dots stay nearly white. The notch's voice bars split the same way.
- Glass can only do that where `LensProfile` can tune it. Elsewhere, and in the pill, the chat and every other face of the
  notch, the light is the level meter above.
- Buttons, marks, your messages and dates are the same glass in small, brighter the more there is to press.
  In the chat you write in a capsule of the same glass: a faint lift with a hairline catching the light along
  its top, its corners concentric with the glass around it, not a grey slab. In Light Mode a chat keeps less clear
  glass at the bottom, and darker, so a bright window behind doesn't wash out the composer. Send stays
  quiet glass, so the light around it is the brightest thing. The conversation fades at its edges.
- Reduce Motion keeps the light and its pixels still and changes its color at once. Reduce Transparency or Increase Contrast
  takes the glass and light away: solid black with a white outline, and plain controls. The small lock stays light (`App/PillSurface.swift`).

Why a level meter: on 2026-12-24 Savi picked a smooth light without pixels (#449), and on 2026-12-26 changed his
mind: it lost the character he liked. The pixels came back, with what made them look broken removed. They used to
breathe each at their own pace, pop in and out at the edge, bend at the corners and redraw about 25 times a
second, which read as texture crawling on the glass. Now they stand still, and the only thing that moves them is
your voice, so they mean something: how loud Morse hears you. Of four pixel designs (still pixels, halftone, a
level meter and pixels only at the edge) he picked the meter.

The voice levels move inside the capsule without resizing its glass.

What moves on its own is Core Animation layers, not SwiftUI redrawing the pill: the voice bars
(`App/LitTraceBars.swift` in the pill and `App/NotchBars.swift` in the notch, eased on a display link that stops once
they've caught up with the voice),
the highlight crossing the action words (`App/WordSweep.swift`, a gradient cut out by the words) and the
notch's working dots (`App/DotPulse.swift`), and the idle face's eyes in the notch (`App/IdleEyes.swift`,
fed the pointer straight from `PillPanel`, past SwiftUI). SwiftUI hands over each new voice level and nothing else, so a
task running or a held pill costs next to no CPU. The pixels under the notch's glass redraw 30 times a second while
you talk and stop in a pause. The glass redraws only when its shape changes. Only the glass and the bars read the levels, not the
whole pill or notch.

As the pill opens under the pointer, Morse and his dot part from the middle to let the words in.

Recovery has ✕ and the dot on the left and Morse on the right, and grows upward. A clipboard fallback needs
only the ⌘V hint. A failed transcription shows the configured shortcut. Permission
and model problems include a settings action under the explanation. The notch
retains its compact inline controls.

Meeting notes take the place of Morse at rest (`App/MeetFace.swift`). A call can last hours, so each change opens
for 6 seconds, or 30 when there's something to answer, then shrinks: in the notch to his strip beside the
camera, at the bottom to a 30 pt pill. The pointer opens it again. Small, it has no light. Muting, unmuting and
saying a note each open it once per meeting; after that only the mark on his red dot changes. While Morse does
something else, the red dot stays: beyond his face in the notch, on the top right corner of the pill or the chat.

At rest the bottom pill is 32 × 16 pt, with most of the screen showing through its glass and he and his dot at 60%.
While a coding agent waits he's 46 × 25 pt and at full strength, and the dot turns orange.

As the notch or the pill opens under the pointer, Morse reacts: he ducks, hops 2.5 pt with his eyes a
quarter taller, and settles in under half a second (`App/Hello.swift`, one reaction for both). After a paste he
smiles and nods in both. Reduce Motion keeps him still.

The resting bottom pill has a 100 × 30 pt entry target. Once expanded, only the
visible capsule keeps it open. A pointer exit starts the 250 ms collapse immediately.
While expanded, Morse also checks the pointer every 100 ms in case it missed a move.
The shrinking label's previous size cannot trigger a new hover.

Three parts move, and only these:

| Part | What changes | How |
|---|---|---|
| The capsule | width, height, fill, light | grows or shrinks from its bottom centre, which never moves |
| The face inside | which content shows | the new one fades in from 96% size and a 3 pt blur; the old one fades out, faster |
| The extras on a face | Elapsed recording time, the slow cleanup’s model name | The recording timer uses fixed-width digits. The capsule fits the model name. |

The capsule's edge clips everything inside it, so a face that's bigger than the capsule
so far is revealed as the capsule grows, rather than spilling out.

Faces are grouped so that states which are close share one: holding the key and
hands-free are both **voice**, so a quick tap (which starts as a hold and turns into
hands-free when you let go) keeps the same bars and size. The bottom pill shares its recording controls with the chat composer.
The timer starts once per take, including when a hold becomes hands-free.
During transcription the cancel button stays in place. Canceling shrinks the
bottom pill back to its mark. The notch keeps its compact companion and meter.

## Should it move at all?

The motion rules say an action done from the keyboard a hundred times a day shouldn't
animate, because the animation stands between you and what you asked for. Nothing waits
for the pill. The mic is recording from the moment
the key goes down, and the voice bars are live from the first frame. The pill is a
status light, and its motion says where the state came from (the mark you were already
looking at). The dictation capsule moves in 150 to 250 ms, never more than 300. It starts
at full speed so the first frame already shows the answer.

The waveform uses the seven most recent readings at 20 samples a second.
Reduce Motion keeps the waveform still. A confirmed paste gets one small
nod inside the existing bright interval.

## The curves

| Name | Curve | Used for |
|---|---|---|
| ease-out | `cubic-bezier(0.23, 1, 0.32, 1)` | growing out of the mark, shrinking back into it |
| overshoot | `cubic-bezier(0.3, 1.45, 0.5, 1)` | opening under the pointer |
| drawer | `cubic-bezier(0.32, 0.72, 0, 1)` | the dark capsule changing shape from one active state to another |
| ease | `cubic-bezier(0.25, 0.1, 0.25, 1)` | the bright mark dimming after a paste (a colour change) |
| linear | | the download bar |

The dictation capsule avoids ease-in. The first version used a strong ease-in-out for changes of shape,
as the rules suggest for things moving on screen. Filmed frame by frame, its slow start
left the capsule a few frames behind the hands-free clock it was making room for, so the
clock faded in clipped. The drawer curve starts at speed and still settles gently.

The dictation capsule uses no springs. The larger chat card has its own curve below.

## Every transition

"Grow" is the ease-out at 200 ms, "change shape" the drawer at 250 ms, "shrink" the
ease-out at 150 ms (a reply to you, so a little quicker than the grow), "hover" the
overshoot at 360 ms opening and the drawer at 250 ms closing: no key starts it, so it can move like the
notch does. The old face always leaves in 100 ms. These are `MotionDuration`'s
`enter`, `move`, `exit`, `hover` and `swap` (until then 240 and 180 ms).

| From → to | What you see | Move |
|---|---|---|
| idle → listening (key held) | the faint mark darkens and grows into the voice bars | grow |
| idle → hands-free (clicking the pill, with no assistant picked) | the same size as a hold | grow |
| listening → hands-free (a quick tap: let go) | the waveform and timer stay in place | no resize |
| listening or hands-free → working (let go, or finish) | the bars settle into a row of dots with a light moving out through them, beside a transcription label | no resize |
| working → cleaning (cleanup slower than 1.5 s) | the capsule fits the provider’s name | change shape |
| working → idle, pasted | the face smiles beside a check, then after 450 ms the pill returns to its sleeping pose over 300 ms | change shape, then ease |
| working → copied | show Copied instead and ⌘V (revisions keep the preview and selection instructions) for five seconds without taking focus, then return to idle | change shape, then shrink |
| working → idle, nothing heard | shrinks straight to the faint mark | shrink |
| listening or hands-free → idle (Esc) | shrinks straight to the faint mark | shrink |
| anything → problem | grows into the outcome and ✕, with guidance below and Open Settings only when a settings fix exists | grow or change shape |
| problem → idle (✕, or fixed) | shrinks to the faint mark | shrink |
| idle ↔ hover | the eyes open beside Message Morse or the shortcut, then close on exit | hover |
| idle ↔ lock (secure input) | the faint capsule turns light and narrows around the lock | change shape |
| lock ↔ hover | the lock grows into the sentence about secure input | hover |
| download (first run) | grows into "Downloading… 42%"; the bar fills linearly, a quarter second behind; "Preparing" changes shape | grow, then change shape |
| download → hint | the message changes shape into the tap or hold shortcut reminder | change shape |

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
fade (150 ms in, 100 ms out, plain ease). No scale, blur, gliding bars or companion gestures.

## The assistant

Do it (the do-it key) draws in the same pill, on the same dark capsule, with its own faces
(`App/AssistFace.swift`; `SharedPill` in MorseShell decides which): one line while it
listens, works or ends. The companion listens beside white bars and looks up
during longer waits. While speaking, it tilts toward the step with the spoken
words underneath. Endings keep the check, warning or stop mark. The countdown
keeps its own controls. Moving between them
changes shape like any active state. A new step in the same line swaps its words in place.

A verified send appears in the chat as a draft with **Keep Draft** and **Send**.
There is no animated fill. The Send button ignores the first 350 ms of clicks and
the review expires unsent. The draft remains editable in its destination.

For other timed actions, the button names the target and its app when known. It fills from left to right
over 3 seconds, with light spreading through its glass under white text. With Reduce Motion
on, it stays lit and shows the seconds left. In Background mode, click it to act
early. If the pill's action appears under the pointer, it ignores clicks for the first
350 ms so a click meant for the app underneath can't confirm the action. In Drive, a
click stops the task. A round × beside the action
cancels it, as does Esc. The session controls the timing and
the circle on the target stays in place.

Clicked with an assistant picked, the pill opens into one card, after the answer card of
macOS's Siri: dark glass whatever the Mac's appearance, 400 pt wide with 36 pt corners. Black stays behind the
transcript and the message field is solid. The glass hangs 8 pt below the field. On macOS 27 it tries
stronger refraction using undocumented filter inputs on its own glass view. If the filter
is missing or rejects a setting, a fresh native glass surface keeps the same black.
macOS 26 and versions after 27 use native glass directly. Older systems use a material.

The glass grows from the pill's current size, even halfway through a hover.
Its bottom edge moves only those 8 pt. The mark or hover label fades as the sides spread,
then the top rises and the corners soften. The black deepens as the
card opens. The spring opens over 520 ms and closes over 440 ms. The mark or
label returns as the glass reaches the pill again.
The conversation and field lay out at full size immediately so the field can take
focus. The text nearest the pill comes into view first. The rest follows as the
card settles. Closing follows the same path back. Reduce Motion keeps the card
at full size and crossfades the pill and card, including their backgrounds, over 150 ms.

Once open, the transcript updates in place even when a Drive question brings the field back.
The composer (`App/ComposeFace.swift`) keeps the waveform button beside Send when a draft exists.
Recording controls appear below existing text and replace an empty field. The field grows up to five lines,
borrowing space from the 360 pt conversation above it. The conversation (`App/ChatCard.swift`)
lays out one turn per request, 24 pt apart: your words in glass on the right, Morse's as plain
white text on the left. Each request and correction has its own step count. The
newest turn sits by the composer. When older messages are above the scrollable viewport,
the first 50 pt of the transcript fade toward the top edge. Reduce Transparency and Increase Contrast make it solid.

Sending scrolls the same conversation to the bottom over 360 ms. The new request lifts
24 pt into place over 320 ms. Reduce Motion skips both animations. The most recent
drawing keeps its inline view across text requests, including while Morse is thinking.

A request sent from the card keeps it up. In Background mode the composer stays
below the live row until you click away or another app takes focus. The task continues in the pill, which
reopens the card on click except during a countdown. Each correction sits above
the steps that follow it.
New replies resolve across their final lines in 380 ms. The full text is available to
VoiceOver immediately. An early visual summary sits above the drawing status until the
validated inline drawing replaces that status. The drawing fades in over 260 ms.
Up to four distinct matched phrases get 1.75 seconds each, in reading order.
Selecting a phrase takes over from automatic playback. Reduce Motion shows the complete
answer and skips automatic playback. Manual selection remains available.

A dot, dash and dot pulse in sequence beside “Thinking…” every 1.9 seconds.
During a live action the mark holds still and a highlight crosses the words every 2.4 seconds.
If a planner request has produced no text after three seconds, “Waiting for a response…”
appears with a slower 3.6-second pulse until the first text or the end of the request.
Earlier steps stay available through the trailing count.
Click the count to unfold a timeline above the action. It folds again at the end of the run.
After the reply, the activity line (`App/ChatActivity.swift`) shows a neutral label at left
and the step count at right. Unfolding adds the timeline between reply and label.
Each countdown target stays visible even when folded. It indicates permission to proceed,
without implying success. Stopped tasks stay neutral. Failures are amber and
pending choices white. Entries without a recorded outcome stay neutral. Captions use the
full width below the count and shimmer gently. Reduce Motion keeps the mark and text
still and removes the unfold animation. Progress wraps to two lines, keeping the start
of a step or the latest words of a caption in view. A cut typing step
ends with an ellipsis inside the quote. Click it to expand it within the chat, then
click again to fold it. The same applies to a completed typing step. During Drive,
the user's own input still stops the task. The same countdown buttons appear in that
row. If the pointer was over an expandable step when the countdown appeared, the action
button waits 350 ms before accepting a click intended for that step. The × and Esc work
immediately. The full reply appears in white above the activity line. In Drive mode, a question
brings back the composer and any answer buttons. For other replies, click the reply
to bring back the composer.
What Morse says never becomes a step. Its closing words, or the last thing it said,
become the reply. A request from the shortcut starts with the pill on its own.
Click the working pill in Background mode to open the card and reply.

## Inside the window

- The fixed panel has a 640 × 500 pt content area and a 112 pt click-through strip below
  it, so the light has somewhere to go.
  The pill has the bottom 112 pt; the chat floats in the room above it. The panel takes
  clicks on the pill (`Pill.clickArea`) and on visible expandable steps in a Background
  run. While composing, a click beside the card closes it.
  That avoids resizing a window in step with its content, which AppKit does badly.
- The panel moves to the screen with keyboard focus at once, without animating. Its origin
  is rounded to whole points.
- The capsule's bottom edge stays put. A face sits on that edge, so where it's drawn never
  depends on a size that's still animating.
- A face that's leaving keeps the state it was made with; it doesn't redraw itself as the
  face replacing it.
- The click area is the size the capsule is heading for, not its size mid-animation.

## In the notch

On a screen with a notch, or any screen with Show Morse
set to the top, everything above shows at the top instead (`App/NotchView.swift`, its words
in `App/NotchWords.swift`, its shapes, glass and light in `App/NotchGlass.swift`). `PillPlace.swift`
decides where, from what macOS says about the screen, and gives every state a face there, so
Morse is only ever in one place. A take that began in the notch stays there until it ends.

- It grows out of the camera's own black, with straight sides. Words always sit on the black or on the solid
  message field. The light rests along the bottom and goes up the sides, and is gone at the top of the screen.
- The row beside the camera is Morse: his dot, level bars or a result mark on the left, the face on the
  right. He's the dash, so at rest, on hover and in the chat it's one dot beside him. The bars open from
  the middle, where the newest sound is. Words and buttons come down below.
- At rest he's tucked behind the camera. When the pointer comes within 80 pt right below it he slides out
  to his side, the face on the right and the dot on the left, as deep as the menu bar on that screen, so
  he never covers an app. The menu bar reaches 1 pt below a notch. The strip keeps the notch's own
  corners: a third of the notch's height at the bottom and a sixth where it meets the top of the screen,
  measured from Apple's bezel artwork. Open with words or the voice below, its corners are 22 pt, and 36 pt for the chat. He goes back once the pointer is 120 pt below or past his strip
  (`PillHousing.isNear`, tested). A pointer moving along the menu bar doesn't bring him out, so he
  doesn't cover the items you're heading for. He stays out while a coding agent waits. Full screen hides
  him. A click anywhere on the strip works immediately.
- With Top selected on a screen without a notch, he draws the same notch in the middle of the menu bar,
  100 pt wide between his dot and face and as deep as the bar, and comes and goes the same way. While he's
  tucked away nothing is drawn and the menu bar keeps its clicks.
- While he's out, the face notices you (`MorseShell/IdleMorse.swift` holds the numbers, tested).
  - With the pointer within 320 pt of the head, the eyes look toward it, up to 1.5 pt as drawn (less up
    and down), and grow up to 1 pt taller the closer it comes. They ease toward it with a 70 ms time
    constant, at most once a display frame and only for moves over 0.05 pt, and keep at least 0.75 pt of head around them.
  - While the pointer is that close, Morse blinks: once 0.9 to 2.1 s after it arrives, then every 3 to 7 s.
    A blink takes 150 ms.
  - After 3 minutes without any input, or when the screen locks, the eyes close to lines over 1.2 s,
    the head sinks 0.6 pt and dims a fifth. The next input opens them over 180 ms with one small pop.
  - Nothing else moves it. Farther than 320 pt the eyes ease back to the middle and then nothing animates:
    no timers, no frames. The eyes are Core Animation layers over the face, so the pointer redraws no
    SwiftUI view. Morse reads only where the pointer is, how long since any input and whether the
    screen is locked, never what's on screen, what you type, the clipboard or sound.
  - Any other face (the key pressed, hover, a take) drops all of this on its first frame, and the move to
    that face is the same as ever. Reduce Motion keeps the eyes in the middle with no blink or widening,
    and sleep is only the dimming.
  - The bottom pill's mark keeps its sleeping face and doesn't follow the pointer. It opens its eyes
    only while a coding agent waits (below).
- On January 1, all day by the Mac's clock, Morse wears a small party hat (`App/PartyHat.swift`): an
  orange cone with one pale band and a pom, tipped 45° and sitting low on the right of his head so it
  stays on the black. It's on the face beside the camera in every state (at rest, awake and asleep), and
  on the bottom pill's idle mark. It's left off the bottom pill's active faces, where
  words or the check sit right beside him. It hangs outside the face's frame, so no size, click area or
  transition changes, and nothing animates. The day comes from `MorseShell/SpecialDay.swift` (tested),
  looked at on launch and when macOS says the day, clock or time zone changed.
  `MORSE_SPECIAL_DAY=newYear` forces it in Debug, and `just snapshots .build/hat --here
  MORSE_SNAPSHOT_HAT=1` captures it.
- From 23:00 to 05:00 by the Mac's clock, the awake face at rest looks sleepy: a flat
  upper lid covers the top 40% of each eye, which keeps its width and its round bottom. A uniformly
  smaller eye read as beady, not sleepy. Coming close still widens the eyes and lifts the lid by
  half (he perks up); a blink shuts what the lid leaves open and reopens to it. The eyes settle
  1.4× slower (98 ms) and blink 1.3× less often (the first blink as soon as ever). Nothing else
  moves. When the hour passes the lid line moves over one 1.2 s ease; with Reduce Motion the lid
  is just down, eyes centred. At rest each eye is a capsule layer inside a clip framed on its
  open part, so the lid costs no path or SwiftUI work. Asleep still closes to the same lines, and
  the hat wears fine with it. The hours come from
  `MorseShell/LateHours.swift` (tested); `SpecialDays` sets one timer for the next 23:00 or 05:00
  and sets it again on wake and on day, clock or time-zone changes. `MORSE_LATE_NIGHT=1` (or `0`)
  forces it in Debug, and `just snapshots .build/late --here MORSE_SNAPSHOT_LATE=1` captures it.
- A pointer that stops on the notch for 140 ms opens it (one passing
  over it doesn't), and a click does what clicking the pill does. Without a notch, while
  he's tucked away or in full screen, only the top 2 pt of the screen count. The lock shows only on hover.
- The chat is as tall as its conversation, up to the card's 360 pt, so a new one is only the
  field. Its bottom edge brings the words down out of the camera.
- It opens on a spring of 460 ms (the chat 480 ms, with half the bounce) and closes in 340 ms.
  Reduce Motion changes its size at once.

## Something's waiting

A coding agent's hook tells Morse a session finished or needs you (`docs/guide.md`, "Agents
waiting"; ADR 0093). The face shows it as Savi approved on 2026-12-26: one orange dot, one glance,
then stillness. The rules are `MorseShell/IdleMorse+Waiting.swift` (tested), the list's lines
`MorseAgentWaiting/Waiting+Rows.swift` (tested); `App/IdleEyes.swift` plays the glance,
`App/NotchView.swift` and `App/VoiceFace.swift` draw the dot.

- While anything waits, Morse has a dot on his left in `Look.waitingDot` (`#F05429`, the marks' orange),
  the same size and place as his own dot, left of the camera. It brings him out from behind the camera and
  keeps him there. It fades in over 200 ms. The head doesn't move, so the pointer's aim and the hat stay
  where they were. With nothing waiting the dot is its usual white. The face is already at full
  brightness awake; asleep the dot dims with him.
- When something arrives while nothing waited, the eyes look once at the dot (left across the camera,
  kept inside the head) and rest there. The glance eases with a 120 ms time constant, slower than
  following the pointer, so it lands in about half a second. A "needs you" adds the waking pop once, 160
  ms in, as the eyes arrive. Anything arriving after that changes only the hover list; the next glance is
  owed only once everything has cleared.
- The pointer within 320 pt still wins; when it leaves, the eyes go back to the dot. A blink, the
  late-night lid (#482) and the New Year hat (#477) work as before on top.
- Asleep, the dot turns orange and the eyes stay shut. The input that wakes him opens the eyes
  straight onto the dot, with the usual waking pop and no second one.
- A take never shows it: the dot and the glance belong to the idle face, so the key's first frame
  drops both, and a glance owed during the take plays when he's back at rest. A glance already
  played just rests on the dot again. Full screen hides him, so it waits there too.
- Hovering shows the list in place of the shortcut: up to three lines of tool and what happened
  ("Claude Code needs you") with the project folder's last part on the right, an orange mark on
  each that needs you, and "N more" below. Newest "needs you" first, then newest finished. The notch
  widens to 320 pt and grows 20 pt a line; the bottom pill's hover card holds the same list. A
  click on Morse at rest goes to the first line and clears it (`AppModel.openTopWaitingAgent`).
- At the bottom the pill's sleeping face opens its eyes over 180 ms onto the dot, pops
  once if it needs you, and holds; it closes them over 1.2 s when everything clears.
- Reduce Motion: a static orange dot. No glance, no pop; in the bottom pill the eyes stay shut.
- Nothing keeps time. The eyes' display link runs only while the glance or pop moves and stops
  when they settle, as for the pointer; the pill's eyes are one SwiftUI animation. No sound, no
  notification, no badge count, no setting.

## Seeing it

Run `just snapshots .build/notch --here MORSE_SNAPSHOT_NOTCH=1` to capture the native
panel in light and dark appearances with a simulated camera cutout on any Mac.

```bash
just snapshots .build/film MORSE_SNAPSHOT_FILM=only
```

```bash
scripts/pill-film.sh .build/film
```

Add `MORSE_SNAPSHOT_SCENE=companion` to the first command for just the listening,
thinking, paste and speaking sequence.

The first plays every transition above on the real panel with made-up states and voice
levels (the mic stays off) and grabs 60 frames a second; the scenes worth a close look
are filmed again four times slower. The second stitches them into an MP4 and a GIF each.
`MORSE_SNAPSHOT_FILM=1` films them before the usual stills. Add `MORSE_SNAPSHOT_SCENE=chat`
to see the card open from rest, after hover and during hover, then reverse mid-spring.
The same scene closes onto a running task and reopens. Use `chat-reduced` for the hover crossfade.
The stitching script rejects either chat film if an entire frame is transparent.

`just snapshots .build/waiting --here MORSE_SNAPSHOT_WAITING=1` captures a coding agent waiting:
the notch with one finished, one needing you and several, the hover list, during and after a take,
asleep and woken, late at night, with the hat and with Reduce Motion, then the bottom pill, plus
frames of the glance, the wake and the pill opening its eyes (`*-film-*`).
`just run --here MORSE_FAKE_NOTCH=1 MORSE_AGENTS_WAITING=needsYou:claude:/Users/you/nomu,done:codex:/Users/you/site`
sends made-up sessions 2 s after launch (Debug only); the bundled helper works too:
`".build/xcode/Build/Products/Debug/Morse Dev.app/Contents/Helpers/morse-notify" --tool cursor --state done`.

On a Mac without a notch, `just run --here MORSE_FAKE_NOTCH=1` draws one in the middle of the menu bar
(Debug only), and `MORSE_IDLE_SLEEP=8` puts the idle face to sleep after 8 seconds instead of 3 minutes.

`just run MORSE_PILL_STAGE=1` holds the states named in
`App/Do/DoSnapshots.swift` on the real screen, in the notch when it has one.

To judge the feel, watch the slow versions, then the real-speed ones, then dictate
for a day. Things a film can't show: whether 200 ms feels instant under your own finger,
and how the pill sits over your own wallpaper.
