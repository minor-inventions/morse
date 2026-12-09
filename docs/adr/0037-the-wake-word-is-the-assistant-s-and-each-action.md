---
status: proposed
date: 2026-12-09
deciders: [Savi]
area: [pipeline, ui, privacy]
supersedes: []
extends: [0020, 0035]
related: [0018, 0023, 0024, 0031]
code: [Packages/MorseKit/Sources/MorsePipeline/Route.swift, Packages/MorseKit/Sources/MorseKeys/, App/KeyMonitor.swift, App/KeysSettings.swift, App/AppModel/AppModel+Wake.swift, App/AppModel/AppModel+Keys.swift, docs/research/invocation.md]
note: "Proposed. Supersedes ADR 0024 once accepted (0024's frontmatter changes then)."
---

# 37. The wake word is the assistant's, and each action has its own key the user sets

Research: [`docs/research/invocation.md`](../research/invocation.md).

**Context.** ADR 0024 routes a woken request by its first word ("ask", "type") and, failing
that, by what's focused: a text field means dictation, nothing focused means a question. So
"Hey Jarvis, what's this error?" is answered over a web page and pasted into Claude Code, and
nothing says which until it happens. Savi: reserve "Hey Jarvis" for the assistant, and let
people quickly dictate without the assistant or ask without dictating, each with its own key.
The assistant's key (⌥⇧Space) is fixed and not shown under Keys; the two keys share one
`Trigger`; the wake toggle sits under Dictation and says "to start dictating". Others split
them the same way: macOS (Dictation key vs Siri; "Hey Siri" never types), Wispr Flow
(dictation key vs Command Mode key), Superwhisper (a key per mode). None routes a wake word
by focus.

**Decision (proposed; Savi's calls are listed at the end of the research doc).**

1. **How a request starts is the whole rule.** The dictation key always dictates. The
   assistant key and the wake word always ask. Nothing depends on focus or on the words; a
   leading "ask" is still dropped. "Hey Jarvis, type …" goes (call 2).
2. **The wake word belongs to the assistant.** Its toggle moves to the Assistant section of
   Keys and it listens only while a brain is picked: turning the assistant off closes the
   mic. The saved choice stays (call 1).
3. **Each action has its own keys** (`MorseKeys.Action`: dictate, ask), each a `KeyBindings`
   (one key that holds or taps, or separate hold and tap keys, lone modifiers allowed) with
   its own `Trigger`. Defaults stay ⌥Space and ⌥⇧Space (call 3). The assistant's keys are
   registered only while a brain is picked.
4. **A new shortcut is checked** by a pure `KeyConflicts` against the other action's keys and
   macOS's enabled hotkeys (`CopySymbolicHotKeys`, no prompt), and refused with one line
   naming the clash. Other apps' hotkeys can't be listed and go in troubleshooting.
5. **Mid-turn:** the other action's key while listening switches the take (call 6); any key
   during an answer stops it; "Hey Jarvis" during an answer stops it and listens for the
   next question.
6. **Cues:** a question's voice bars carry the assistant's dot (a shape, not only a color),
   a soft tone plays on wake only, and VoiceOver hears "Dictating" or "Asking" (call 5).
7. **Migration:** `dictateKeys` untouched; new `askKeys` starts at ⌥⇧Space, or empty if the
   dictation keys already use it. The wake word's meaning changes only for people with the
   test switch on.

Every woken turn is now a question, so the screen read and brain warm-up start at the wake
(not after `peek` hears "ask"), Smart Turn judges every woken turn, and the "done" end word,
which was for dictation, goes from woken turns. Tapped questions end on Smart Turn too
(call 4).

**Consequences.** One sentence explains Morse: "Dictation is a key; the assistant is a
voice or a key." A key dictation can never reach a model. The mic is open all day only for
someone who picked a brain and turned listening on. Woken questions start their preparation
up to ~1 s sooner and run one fewer transcription. Lost: dictating with no hands at all
(macOS Voice Control covers it; call 2 can keep "type"), and "Hey Jarvis" over a page then
over a text field no longer behave differently, which some users may have liked. `Route`
becomes a function of the start alone, and ADR 0024's fix phrases ("answer that", "paste
it"), never built, are replaced by switching keys mid-take. Revisit if people try to dictate
with the wake word often, or if the assistant gets a "write this" capability (then the
assistant, not `Route`, would decide to type).
