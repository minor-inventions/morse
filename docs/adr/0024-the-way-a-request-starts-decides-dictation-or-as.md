---
status: superseded
superseded-by: [0037]
date: 2026-12-08
deciders: [Savi]
area: [pipeline, privacy, ui]
supersedes: []
extends: [0018]
related: [0005, 0013, 0023]
code: [Packages/MorseKit/Sources/MorsePipeline/Route.swift, Packages/MorseKit/Sources/MorseContext/FocusedField.swift, App/KeyMonitor.swift, docs/research/assistant.md, research/assistant/notes/intent.md]
note: "Savi, 2026-12-09: all three calls as recommended (⌥⇧Space and \"<wake phrase>, ask …\"; nothing focused means the assistant for woken requests; no guessing model). Built in v1, except the fix phrases and the shorter end-of-question pause."
---

# 24. The way a request starts decides dictation or assistant, never a guess from the words alone

Status: **accepted** 2026-12-09; Savi's calls and what v1 built are under Decided. Research:
[`docs/research/assistant.md`](../research/assistant.md) §2 and
`research/assistant/notes/intent.md` (42 labelled examples, sources).

**Context.** After "Hey Morse" (ADR 0018), what follows may be text to paste, a question for
the assistant, or (later) a command. Savi wants "Hey Morse, can you explain what's on the
screen?" to be answered, not pasted. But Morse's first users dictate questions all day:
"can you explain why this test fails?" said into Claude Code is a prompt to paste. The
words are the same; only the place differs. `evals/cleanup.json` already holds dictated
questions that must come out as text.

No shipping product found guesses from the words alone. Wispr Flow, Willow, Superwhisper
and VoiceInk use a second key or a mode; Wispr also takes a spoken prefix ("Hey Flow …");
macOS Voice Control, Talon and Windows Voice Access use spoken mode switches and give an
escape ("Type …"). The two mistakes don't cost the same: pasting a question costs a re-say
(Morse never presses Return); answering a dictation sends text to a cloud model the user
didn't mean to send, and acting on one could be irreversible.

**Decision.** A request is routed by, in order:

1. **How it was started.** A second shortcut always means the assistant; ⌥Space always
   means dictation. After the wake word, a first word of **"ask"** means the assistant and
   **"type"** means dictation, both dropped from the text.
2. **Where it would land.** With no editable text focused (reading a page, a PDF, slides,
   Finder), a woken request goes to the assistant: there is nowhere to paste it anyway.
   With a text field focused, it's dictation.
3. **Never the shape of the sentence.** Question words, "can you", or a question mark
   decide nothing.

Fixing a wrong route takes one phrase: "Hey Morse, answer that" sends the last dictation
to the assistant (it stays pasted; the user deletes it); "paste it" after an answer pastes
the question as text. Routing is a pure function in `MorsePipeline`. It gets an eval set of labelled
transcripts when it's built (a `evals/route.json` started from the 42 examples in the
notes), scored with dictation sent to the assistant counted as the worse error.

A question ends on a shorter pause than dictation (ADR 0020 uses 2 s): proposed 1.0 s,
because a question is one sentence and every pause is added to the wait for the answer.

**Calls for Savi:**

1. **The assistant's own trigger.**
   - A second shortcut, ⌥⇧Space, hold or tap like ⌥Space, plus "Hey Morse, ask …".
     *(recommended: VISION already says "a second key"; works with the wake word off)*
   - A separate wake phrase ("Hey Morse" for the assistant, ⌥Space only for dictation).
     Changes ADR 0018's accepted meaning of "Hey Morse".
   - Only the prefix word, no shortcut.
2. **Nothing focused means the assistant.**
   - Yes, for woken requests. *(recommended: Savi's example works as spoken whenever he's
     looking at something, not typing; costs nothing when there was nowhere to paste)*
   - No: only the trigger decides.
3. **A local model that guesses** (Apple's on-device model or a small classifier; 1–300 ms)
   as a third signal.
   - Not now; only as a suggestion that never acts, and only if the route eval shows it
     never turns a dictation into an assistant request. *(recommended)*
   - Yes, in v1.

**Decided (2026-12-09).** Savi took all three recommendations. v1 builds:
⌥⇧Space always asks (fixed in v1, registered only while the assistant has a brain);
"<wake phrase>, ask …" asks, using the phrase of the bundled wake model, never a hard-coded
"Morse"; a plain wake word with nothing editable focused asks, with a text field focused it
dictates; ⌥Space and the plain wake word into a field stay dictation. "Type …" after the
wake phrase forces dictation. With the assistant off, everything is dictation as before.
Not yet built: the spoken fix phrases and the shorter end-of-question pause.

**Consequences.** "Hey Morse, can you explain what's on the screen?" works while reading;
in Claude Code it pastes, and "ask" or ⌥⇧Space is the way. One more shortcut to learn, and
one more word. Routing adds under a millisecond (the focused-field check already runs at
key-down and wake). Commands ("open Safari") are a later ADR: inside the assistant, the
model can tell a command from a question, and anything that changes things asks first
(VISION). Revisit if the route eval or daily use shows people saying "answer that" more
than once a day.
