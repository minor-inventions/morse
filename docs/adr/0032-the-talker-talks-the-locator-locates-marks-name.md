---
status: accepted
date: 2026-12-08
deciders: [coordinator, Savi]
note: "Savi deferred to the coordinator on 2026-12-09; accepted, including no mark for unlabeled icon-only buttons until v3. 2026-12-10 (Savi's call through the Chief session, \"shrink the picture\"): the brain gets a 768-pixel copy of the picture (`PictureSize.forBrain`), the locator keeps the 1,568-pixel one (and Set-of-Mark's numbered copy goes full size), and a pixel spot is read against the copy sent. Same answers on 30 picture questions, first word about 360 ms sooner (docs/research/assistant-latency.md §2c)."
area: [ui, privacy, storage]
supersedes: []
extends: [0028]
related: [0023, 0025, 0026]
code: [Packages/MorseKit/Sources/MorseLocator/, Packages/MorseKit/Sources/MorseCore/PictureSize.swift, Packages/MorseKit/Sources/MorseOverlay/Mark.swift, Packages/MorseKit/Sources/MorseOverlay/Placement.swift, Packages/MorseKit/Sources/MorseOverlay/ArrowGeometry.swift, Packages/MorseKit/Sources/MorseAgent/AssistantTurn.swift, Packages/MorseKit/Sources/MorseAgent/PointingLog.swift, Packages/MorseKit/Sources/MorseModels/Assistant.swift, Packages/MorseKit/Sources/morse-locate/, App/AppModel/AppModel+Assistant.swift, docs/research/assistant-locator.md, research/assistant/locator/]
---

# 32. The talker talks, the locator locates: marks name things, Morse finds them on screen

**Context.** In v2 (ADR 0028) the brain pointed with an element number from the
Accessibility list, or, with "Also send a picture of the window" on, with pixels in the
picture. Savi saw arrows land beside their targets. The benchmark
([`docs/research/assistant-locator.md`](../research/assistant-locator.md)) measured why:
on 57 mock-window cases a 4B vision model giving its own coordinates hit 39 of 51 targets
and put 12 marks in the wrong place (28% of what it drew wrong), and marked 3 of 6 things
that weren't there. Numbering the controls on the picture (Set-of-Mark) did worse: 31 hits,
19 wrong. A model reads a screen well; it measures one badly.

**Decision.**

1. **The brain names, it never measures.** A mark carries a quoted description of the
   thing as it shows on screen, and the element number when the list has one:
   `[[point 12 "Export button"]]`, `[[circle "Permission denied"]]`. v2's `[[point 12]]`
   and `[[point @x,y]]` still parse. The system prompt asks for descriptions only.
2. **A locator stage finds it** (`MorseLocator`, behind the `Resolver` protocol): the
   Accessibility list first (exact frames from macOS, label-for-control, the number as a
   tiebreak), then the text Vision reads off Morse's copy of the window picture, on the Mac
   (`VNRecognizeTextRequest`), boxed down to just the words named; then v2's pixel spots,
   only when they land on a real element or line. Each guess has a confidence; **below 0.7
   nothing is drawn**, and two things that fit nearly as well count as unsure.
3. **No model fallback by default.** A local grounding model (Holo2-4B) found 49 of 51 on
   the mocks but marked all 6 absent things, took 3.4 s a mark and is a 3 GB download. The
   `Resolver` protocol leaves room for one later; adding one needs its own ADR line.
4. **Speech never waits.** Locating starts as soon as a sentence is whole, in parallel with
   the voice, against the screen captured when the question was asked (text recognition runs
   while the brain thinks). A mark found after its sentence began still draws; once its
   sentence is over it's dropped.
5. **Arrows come from clear space.** The arrow, its words and a pointer pick the direction
   that covers the least of the nearby elements and text (never the target or its label),
   stay on the display, and stop a few points short of the target's edge. Rings and
   highlights hug the located frame.
6. **Set-of-Mark stays a hidden switch, off** (`assistantNumberedPictures`): measured, it
   didn't help.
7. **Debug snapshots, local only, off.** `defaults write fyi.savi.morse
   assistantDebugSnapshots -bool YES` saves, after each answer, the picture sent, the element
   and text boxes, each mark's description and what every resolver guessed, and where marks
   were drawn, to `~/Library/Application Support/Morse/Debug/`, the newest 20. Nothing is
   sent or logged; the log says only that a snapshot was saved. These hold the user's screen,
   so they're behind a switch only someone who reads this would turn on.

No new network call, permission or dependency: Vision is part of macOS, and the picture was
already captured under ADR 0025.

This changes two things ADR 0028 accepted for v2: its marks carried an element number or
`@x,y` pixels (they still parse, but the prompt no longer asks for either), and its call 4,
pointing from pixels as the fallback, becomes "a pixel spot only counts if it lands on a
real element or line of text". The rest of 0028 (the overlay, the kinds of mark, timing to
sentences) stands.

**Consequences.** On the mocks, with the 4B model writing descriptions as Morse does, 39 of
51 marks hit and 5 are wrong, each because the model named the wrong thing (12 wrong when
the same model gave coordinates). Given correct descriptions the locator hit 46 and made no
wrong marks, so a better brain makes it better. Text recognition adds 80–250 ms per question, hidden behind the
brain's first token. Icon-only buttons with no Accessibility label (a bare trash can) get no
mark: the locator can't read a picture of an icon. On real full-screen screenshots with
task-style instructions and no Accessibility list (ScreenSpot-Pro), the locator alone finds
little; Morse always has the list, but if hand tests show many held-back marks, revisit point
3 with a grounding model that can say "not there".
