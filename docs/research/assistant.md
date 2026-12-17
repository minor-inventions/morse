# The assistant: answering out loud about the screen, and drawing on it

Research and measurements: 2026-12-08, on Savi's Mac mini (Apple M4 Pro, 24 GB, macOS
26.6). No microphone was opened and no screen was captured: the screenshots below are a
mock window Morse rendered offscreen with real AppKit controls, so every element's true
position is known. Vendor pages, docs and repos were read the same day; anything that
couldn't be confirmed on a primary source is marked **(unverified)**. The detailed notes
behind each section, with every link, are in
[`research/assistant/notes/`](https://github.com/minor-inventions/morse/tree/e83d904/research/assistant/notes); the scripts that produced
the numbers are in [`research/assistant/`](../../research/assistant/README.md).

Proposed decisions: [ADR 0023](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md)
(the stages), [0024](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0024-the-way-a-request-starts-decides-dictation-or-as.md)
(dictation or assistant), [0025](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md)
(seeing the screen), [0026](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0026-the-assistant-s-model-is-a-provider-the-user-pic.md)
(the model, and what leaves the Mac), [0027](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md)
(speaking), [0028](https://github.com/minor-inventions/morse/blob/e83d904/docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md)
(drawing). Every call Savi has to make is listed in [§11](#11-decisions-for-savi).

## Summary

- **Nobody ships this yet.** ChatGPT, Claude, Gemini, Siri and Raycast all read the screen
  when asked; none of them draws on it. The nearest are Copilot's Highlights (one Windows
  app, "show me how", step by step) and Clicky, an open-source Mac app that flies a pointer
  to a spot Claude read off a screenshot. Drawing while explaining exists only on canvases
  the AI owns (tldraw's agent, Copilot's Learn Live whiteboard).
- **Telling dictation from a question can't be done from the words.** Morse's users
  dictate questions all day ("can you explain why this test fails?" into Claude Code).
  Every shipping product uses how the request started: a second key, a spoken prefix, or
  a mode. The proposal: a second shortcut, "Hey Morse, ask …", and "nothing to type into"
  as the one context rule.
- **Seeing the screen needs no new permission for most questions.** Morse already has
  Accessibility. A walk of the front window took 2–106 ms per app here (one cold walk,
  Xcode, 2.3 s) and gave every element a frame. A screenshot (Screen Recording, which
  macOS 15 re-prompts for periodically) is for charts, images and apps that expose nothing.
- **Pointing works best by number.** Give the model a numbered list of what's on screen
  and let it answer with a number (set-of-marks). A local 4B vision model on this Mac got
  6 of 6 that way, and 8 of 8 pointing from pixels, on the mock screen. The one miss
  for two other models was the same question ("how do I export this as a Word file?"),
  answered with the Export button instead of the format menu: arguably also right.
- **Local is possible, cloud is faster.** Qwen3-VL-4B runs here in 4.1 GB and starts
  answering 2.5 s after a question with a screenshot. Apple's on-device model starts in
  0.33 s but takes no images on macOS 26 and chose poorly. A fast cloud model costs about
  $0.0004–0.007 a question; its time to first word with a screenshot isn't published and
  needs one measured call per provider.
- **Speaking is cheap and local.** Apple's voice gave its first audio in 27 ms; Kokoro
  (open weights, and already runnable through FluidAudio, a Morse dependency) in 179 ms
  for a whole sentence, at 36× real time.
- **Drawing is feasible with no permission.** The prototype in
  [`research/assistant/overlay/`](https://github.com/minor-inventions/morse/tree/e83d904/research/assistant/overlay) draws circles,
  arrows, highlights and a whiteboard diagram from an answer with marks written inline.
- **Proposed shape**: five stages behind Swift protocols (route, see, think, speak, draw),
  with the model's answer as one text stream carrying inline marks, and three phases: v1
  speaks answers about the screen, v2 points and highlights, v3 draws diagrams.

## What was measured on this Mac

| What | Result | Script |
|---|---|---|
| Apple Foundation Models (on-device, macOS 26), "explain how LLMs work" in 3 sentences | 0.33–0.40 s to first text (warm; 1.26 s cold); 260–290 characters a second | `research/assistant/apple-model/` |
| Same model, pick marks from a 5-element numbered list (guided generation) | 1.4 s; right element for the main step, but added irrelevant marks in all 3 runs | same |
| Qwen3-VL-4B-Instruct, 4-bit, MLX, describe a 1440 × 900 screenshot | 2.5 s to first token (1,283 prompt tokens), 85 tokens/s, 4.1 GB peak | `research/assistant/bench_vlm.py` |
| Same, point from pixels at 8 named controls | **8 of 8** inside the element | same |
| Same, answer with an element number (set-of-marks), 6 questions | **6 of 6** | same |
| Qwen3-VL-8B-Instruct, 4-bit, same three tests | 4.3 s to first token, 50 tokens/s, 6.8 GB peak; pixels 8 of 8; by number 5 of 6 | same |
| Qwen3.5-4B, 4-bit, thinking off, same three tests | 2.6 s, 81 tokens/s, 4.6 GB; pixels 5 of 8 (two right answers in the wrong format, one on the wrong scale); by number 5 of 6 | same |
| Vision OCR, 2880 × 1800 screenshot | accurate: 171 ms warm (359 ms first), boxes within a few points; fast: 19 ms | `research/assistant/ocr/` |
| Accessibility walk of each running app's front window, two passes | second pass: 2–106 ms in all 11 apps (Finder 2, Claude 10, Notes 21, Chrome 38, Xcode 80, System Settings 106). First pass: 9–151 ms in most, but Xcode took 2.3 s and Keychain Access hit the 3 s limit (that pass also walked two password managers, counting elements only; the script now skips them, as Morse would) | `research/assistant/ax-walk/` |
| Elements found that way | Chrome 265, System Settings 182, Xcode 73, Notes 64, Messages 51, Terminal 17, the Claude app (Electron) 15, all with frames | same |
| `AVSpeechSynthesizer` (compact Samantha; no better voices installed) | first buffer 27 ms warm (440 ms cold); 9.3 s of speech rendered in 70 ms | `research/assistant/tts-apple/` |
| Kokoro-82M (bf16, mlx-audio), one 6.4 s sentence | 179 ms to the sentence's audio; 0.028 real-time factor on a paragraph | `research/assistant/bench_tts.py` |
| Overlay prototype, live mode | opens one click-through panel per display with no permission prompt, closes cleanly | `research/assistant/overlay/` |

Not measured, and why: any cloud model or cloud voice (needs keys; Savi's call, fractions of
a cent each), ScreenCaptureKit (would trigger the Screen Recording prompt), echo
cancellation (needs the mic), energy on a MacBook (no MacBook here; `powermetrics` needs
sudo).

The mock screen is easier than a real one: large, clean controls, light mode, no
overlapping windows. 8 of 8 there says the 4B model can point, not that it will hit 8 of 8
on Savi's screens.

![The mock screen with Morse's marks: a highlighted line, a circled popup, an arrow to Export](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/overlay/examples/screen.png?raw=true)

## 1. Prior art

Detailed notes: [`notes/prior-art.md`](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/notes/prior-art.md).

| Product | How it sees | Draws on the screen? | What people liked, and didn't |
|---|---|---|---|
| ChatGPT for Mac | "Take a look at this": one capture of the front window, image plus its accessibility text (Screen context in Voice, back on GPT-Live since July 2026; voice had been pulled from the Mac app in January) | No | Look-on-request is accepted; users reported its voice cutting itself off on speakers. Agora measured GPT-Live as steadier but about 500 ms slower to go quiet when interrupted |
| Gemini Live, Gemini in Chrome | Camera or screen share; in Chrome, the current tab, with the page's edges glowing while it looks | Boxes around objects in the camera view; in Chrome, scrolls to and highlights text | The glowing edge as a "looking" state; visual guidance tied to one concrete choice |
| Claude | Window sharing in the app, voice mode, and computer use (which acts for you) | No | — |
| Siri (iOS 27, macOS 27) | What apps declare through App Intents, not pixels | No | Better from Spotlight than the Siri app, which floating panels confused (MacStories) |
| Copilot Vision on Windows | One shared app or the desktop | **Highlights**: "show me how" marks where to click, step by step, never clicks; a stop button | Useful, sometimes confidently wrong, "creepy" to some reviewers |
| Clicky (open source, MIT, about 7k stars) | Push-to-talk, one screenshot per display, sent to Claude | **A pointer** that flies along an arc to `[POINT:x,y:label:screen]` and sits beside the target | The proven core of the idea. Points at the wrong control sometimes, and at things that moved since the screenshot |
| Annotate (open source, MIT) | Accessibility only | Circles, underlines, highlights and arrows an AI agent asks for, grounded by element | Shows that pointing needs no Screen Recording |
| tldraw agent, Copilot Learn Live, Khanmigo | Their own canvas | Diagrams drawn while explaining | Only on a canvas they own; the tutoring ones were criticised for chopping answers into steps |

What makes drawing feel right, from those products and the research they cite:

- **Lead the words.** People start pointing about 300–400 ms before they name a thing
  (a secondary citation; treat as approximate).
- **One mark at a time**, beside the target, not over it; fade the last when the next comes.
- **Be right or draw nothing.** A wrong mark is worse than none, because people trust
  what they see. Re-check where the thing is just before drawing.
- **Look only when asked, visibly.** Recall's backlash, Rewind's capture being switched
  off after its sale to Meta, and Cluely's hidden-overlay scandal all came from capture
  people didn't see or ask for.
- **Easy to stop.** One key clears everything and silences the voice.
- **Answer what was asked**, briefly, and leave pauses alone.

## 2. Dictation, command or question

Detailed notes, with 42 labelled examples:
[`notes/intent.md`](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/notes/intent.md).

How products separate them:

| Product | How |
|---|---|
| Wispr Flow | A second hotkey for Command Mode; "Hey Flow …" as a spoken prefix |
| Willow, Superwhisper, VoiceInk | A second key, or a key per mode |
| macOS Voice Control, Windows Voice Access, Talon | Spoken mode switches; commands inside dictation with an escape ("Type …") |
| Aqua Voice | A short list of commands, counted only as the last words said ("send it") |

None of them guesses from the words alone, and for Morse it would be wrong more than
usual: in Claude Code, Cursor or a chat app, a question is text to paste. The errors cost
different amounts. Pasting a question costs a re-say (Morse never presses Return).
Answering a dictation sends text to a model the user didn't mean to send it to. Acting on
one could be irreversible.

What each way of deciding costs:

| Signal | Time | Notes |
|---|---|---|
| The trigger (which key, a prefix word) | under 1 ms | Certain; one more thing to learn |
| Context (is a text field focused?) | already read at key-down and wake | Morse's `FocusedField` |
| Phrase patterns | under 1 ms | Fails on dictated questions |
| Small local classifier | 1–8 ms (embedding + logistic regression, sourced) | Needs training data and an eval |
| Apple's on-device model | 330 ms to first text here | Would slow every dictation |
| The cloud model | 500–870 ms (ADR 0009) | Sends every dictation off the Mac: breaks the privacy rule |

**Proposal (ADR 0024):** the trigger first (a second shortcut, ⌥⇧Space; "ask …" or
"type …" right after the wake word), then one context rule (nothing editable focused
means the assistant, since there's nowhere to paste), and never the shape of the
sentence. Fixes in one phrase: "answer that" and "paste it". Questions end on a shorter
pause than dictation (1.0 s against 2 s), since every pause is added to the wait.

Savi's example, "Hey Morse, can you explain what's on the screen?", is answered while
he's reading something; in Claude Code it's pasted, and "Hey Morse, ask …" or the second
shortcut is the way.

## 3. Seeing the screen

Detailed notes: [`notes/screen-and-overlay.md`](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/notes/screen-and-overlay.md).

**What Morse already reads** (all through Accessibility, which it holds for pasting):
whether the focused field is a password field (`FocusedField`), the text around the cursor
in code places (`NearbyText`, ADR 0017), who holds secure input (`SecureInput`, ADR 0016),
the front app and its place, and the project's names (ADR 0019). All read on key-down,
held in memory, never logged. `MorseContext` lists "screen later" as its next job.

**Three ways to see:**

| Source | Permission | Speed | Gives | Misses |
|---|---|---|---|---|
| Accessibility walk of the front window | none new | 2–106 ms per app on a second pass; a cold walk can take seconds, so it needs a time limit (measured) | every element's role, label and frame; text; window titles | Electron apps until asked (`AXManualAccessibility`, which can slow them); canvases, games, remote desktops, images, charts |
| ScreenCaptureKit, one frame | Screen Recording | 90–230 ms cold, mostly listing windows, which can be done at key-down; `captureImage(in:)` on 15.2+ skips that (sourced) | what's actually visible | text positions, unless OCR'd |
| Vision OCR on that frame | (needs the frame) | 171 ms accurate, 19 ms fast (measured) | text and its boxes | controls without text |

**The Screen Recording permission**: macOS 15 asks again periodically (monthly when
Sequoia shipped; the cadence since is reported inconsistently, unverified) and shows a
recording indicator. The entitlement that skips the re-prompt is granted only to
remote-desktop products. The system's window picker (`SCContentSharingPicker`) needs no
permission and is a fallback for people who decline. `sharingType = .none` no longer
hides a window from ScreenCaptureKit on macOS 15+, so Morse leaves its overlay out of its
own captures with the capture filter.

**Coordinates.** Accessibility uses points with the origin at the top left of the main
display; AppKit windows use points from the bottom left; screenshots are pixels (2× on
Retina); models answer in their own image's pixels or a 0–1000 grid (Qwen, Gemini).
Displays can have different scales and negative origins. One `ScreenGeometry` type in
`MorseCore`, pure and unit-tested, should own every conversion.

**Grounding.** Three ways to turn "the Save button" into a rectangle, best first:

1. **By number** (set-of-marks, as in Microsoft's OmniParser): Morse numbers the
   Accessibility elements (and OCR boxes) and sends the list; the model answers `[[circle
   21]]`. The frame comes from the Mac, so it's exact, and it can be re-read just before
   drawing. The 4B local model got 6 of 6 here.
2. **OCR boxes** for text Accessibility can't see.
3. **Pixels from the model**, as the fallback: Qwen3-VL-4B got 8 of 8 on the mock;
   OpenAI's docs say their models struggle with precise localisation; Claude documents
   pixel coordinates.

**Proposal (ADR 0025):** one look per assistant request, started at key-down or wake;
Accessibility always (150 ms limit), a screenshot of the front window only if the user
turned pictures on; never while the front app holds secure input, a password field is
focused, or a password manager is in front; nothing kept or logged; a "looking" state in
the mark and pill.

## 4. The brain

Detailed notes, with prices and every source: [`notes/brain.md`](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/notes/brain.md).
Prices are list prices read on 2026-12-08; "per question" is one 1500 × 1000 screenshot,
about 500 tokens of instructions and question, and 250 tokens out (a 100-word answer with
marks), with reasoning off or minimal. Morse's arithmetic, not measured bills.

**Cascaded or speech-to-speech.** Cascaded means Parakeet on the Mac, then a language
model with vision, then a voice; speech-to-speech sends the audio to one provider and gets
audio back.

| Option | Where | To first word / audio | Per question | Sees a screenshot | Can return marks | What leaves the Mac |
|---|---|---|---|---|---|---|
| Claude Haiku 5.5 | Anthropic | ~1.8 s text-only median, mixed effort (sourced); with an image unmeasured | ~$0.0004 | yes | yes (documents pixel coordinates) | question, screen text, screenshot |
| Claude Sonnet 5.5 | Anthropic | ~4.2 s first answer token at low effort (Artificial Analysis) | ~$0.007 | yes | yes | same |
| Claude Opus 5.5 / Fable 5.2 | Anthropic | slower (thinking always on) | ~$0.015 / ~$0.03 | yes | yes | same |
| GPT-6 Luna (effort none) | OpenAI | unmeasured | ~$0.0004 | yes | yes; OpenAI warns pixel pointing is imprecise | same |
| GPT-6.2 Sol / Astra | OpenAI | unmeasured at low effort | ~$0.007 / ~$0.028 | yes | Astra has the best published pointing score (ScreenSpot-Pro 92.7) | same |
| Gemini 3.5 Flash-Lite / 3.8 Flash | Google | 5.1 s on AA (effort unstated) | ~$0.001 / ~$0.002 | yes | yes, boxes on a 0–1000 grid | same; free-tier data trains Google |
| Gemini 4 Live | Google, speech-to-speech | **0.39 s** to audio (AA) | ~$0.015 | frames up to 1 a second | function calls that don't pause speech | **voice**, screen frames |
| OpenAI gpt-realtime-2.1 | OpenAI, speech-to-speech | ~1.0–1.2 s to audio | ~$0.06 (mini ~$0.02) | yes | function calls | **voice**, screenshot |
| Apple Foundation Models | on device | **0.33 s** (measured, text only) | $0 | not on macOS 26 (an image-capable model was announced at WWDC26 for the next OS) | guided generation fits marks; chose poorly in our test | nothing |
| Qwen3-VL-4B (MLX, 4-bit) | on device | **2.5 s** with a screenshot (measured) | $0 | yes | **6/6 by number, 8/8 from pixels** on the mock (measured) | nothing |
| Qwen3-VL-8B / Qwen3.5-4B (MLX, 4-bit) | on device | 4.3 s / 2.6 s (measured) | $0 | yes | 8B: 8/8 pixels, 5/6 by number; 3.5-4B: 5/8, 5/6, loose with formats (measured) | nothing |
| Qwen3.5 / UI-Venus / Holo 3.1 (MLX, 4–9B) | on device | not measured | $0 | yes | built for GUI pointing (UI-Venus-1.5-8B ScreenSpot-Pro 68.4) | nothing |

Observations:

- **Speed with a screenshot is the open number.** No provider publishes time to first word
  with an image at low effort. One call each with the mock screenshot (fractions of a
  cent) would settle it; that needs Savi's keys.
- **Inline marks work with every option that streams text.** Tool calls would also work,
  but a mark's position in the text is its timing, which tool calls lose.
- **Speech-to-speech is fastest** (Gemini 4 Live 0.39 s) but sends the user's voice, ties
  the voice to the provider, and makes marks a function call whose timing against speech is
  the provider's. It fits as a later adapter behind `AssistantTurn`, with its own ADR.
- **Locally**, a 4B vision model is usable but slow to start (2.5 s, mostly reading the
  image); Apple's model is fast but text-only on this OS. A hybrid that answers text-only
  questions on Apple's model and screen questions on the cloud (or the local VLM) is
  possible behind the same protocol.
- Apple's new `LanguageModel` protocol (WWDC26) puts Apple's model, MLX models and
  Anthropic's and Google's Swift packages behind one session API (unverified on this OS).
  Worth a look when building, since it's close to the `Assistant` seam proposed here.

**Proposal (ADR 0026):** an `Assistant` protocol in `MorseModels`; Anthropic and
OpenAI-compatible adapters (the latter also covers Gemini's compatible endpoint, Groq and
local servers such as LM Studio and Ollama), plus Apple's model for questions without a
picture; cascaded first; off until the user picks a model; Savi picks which models are
suggested.

## 5. Speaking

Detailed notes: [`notes/speech-out.md`](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/notes/speech-out.md).

| Option | Where | First audio | Speed | Word timings | License / cost |
|---|---|---|---|---|---|
| Apple `AVSpeechSynthesizer` | system | **27 ms** warm (measured) | 9.3 s of speech in 70 ms (measured) | **yes**, word markers | free; better voices are a user download |
| Kokoro-82M via mlx-audio | local | **179 ms** per sentence (measured) | 0.028 real-time factor (measured) | in the Python package (English) | Apache-2.0 |
| Kokoro / PocketTTS / Phonon via FluidAudio (already a dependency) | local, Core ML | Kokoro: 36–54 ms for 3 s of audio on an M5 Pro (vendor); PocketTTS streams 80 ms frames | 20–100× real time (vendor) | not exposed | Apache-2.0 (PocketTTS weights CC-BY-4.0) |
| ElevenLabs v4 Turbo / Flash | cloud | ~190–200 ms (Coval, measured by them) | — | characters | ~$40 per million characters |
| Cartesia Sonic 3.6 | cloud | 128–292 ms | — | words and phonemes | ~$49 per million |
| Inworld TTS-2 Flash | cloud | ~81 ms | — | words, phonemes, visemes | ~$10–15 per million |
| OpenAI gpt-4o-mini-tts, Deepgram Aura-2 | cloud | ~300 ms (Aura) | — | none | token or character priced |

Excluded for an MIT app: Piper (GPL), F5-TTS and Fish S1-mini (non-commercial). Personal
Voice needs its own permission and, by developer reports, can't be routed through an app's
own audio.

**Streaming.** Synthesize one sentence at a time as the model streams; Kokoro's 179 ms per
sentence sits inside the time the model takes to write the next one.

**Word timings for marks.** Apple gives word markers; Cartesia, Inworld and ElevenLabs give
timings in the stream; others give none. The plan that works with any engine: time each
sentence from the playback clock and estimate words inside it from character counts; use
real timings when the engine has them.

**Interrupting.** v1: the key, Esc or the wake word. Talking over Morse needs the mic open
while it speaks, so echo cancellation. Apple's voice processing is the practical option,
and developers report it ducks other apps' audio, switches the input to multi-channel 44.1
kHz, shifts gain, takes seconds to start, and misbehaves when mic and speakers are
different devices (always the case on a Mac mini). LiveKit and Pipecat count an
interruption after 0.5 s of speech or a couple of words, and resume if nothing follows in
about 2 s. So voice interruption is v3, after a hand test on the Mac mini.

**Fit with the wake word** (ADR 0020, in progress): `WakeListener` owns the mic and hands
audio to the recorder. The speaker is a second audio user; while Morse speaks, the wake
detector pauses so Morse's own voice can't wake it, and one audio owner for input and output
is the precondition for echo cancellation later.

**Proposal (ADR 0027):** `TextToSpeech` and `Speaker` in `MorseVoice`; local by default;
Kokoro through FluidAudio recommended, with Apple's voice while it downloads.

## 6. Drawing on the screen

**The overlay** ([prototype](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/overlay/main.swift)): one borderless
`NSPanel` per display, `.nonactivatingPanel`, clear background, `ignoresMouseEvents`,
level `.screenSaver`, collection behaviour `.canJoinAllSpaces`, `.fullScreenAuxiliary`,
`.stationary`, `.ignoresCycle` (Apple's developer support confirmed this setup over
full-screen apps on macOS 26, per the notes). Morse is already an accessory app
(`LSUIElement`), which full-screen overlays need. Core Animation shape layers with a
`strokeEnd` animation draw like a pen; Reduce Motion makes marks appear without drawing.
The panels exist only while something is drawn.

**The drawing protocol.** The model writes marks inline, just before the words they go
with:

```
Support load went up after [[highlight 18]] the September release, the third point.
To send it as a Word file, change [[circle 21]] the format here to Word, then press
[[arrow 12 "then Export"]] Export.
```

| Mark | Meaning |
|---|---|
| `[[point 13]]` | a pointer beside element 13 |
| `[[circle 21]]`, `[[highlight 18]]`, `[[underline 18]]` | ring, soft fill, or line under an element |
| `[[arrow 12 "then Export"]]` | an arrow to it, from open space, with a label at the tail |
| `[[label 21 "PDF or Word"]]` | a tag next to it |
| `[[clear]]` | remove what's drawn |
| `[[node t "Tokens"]]`, `[[edge w t "split"]]` | whiteboard boxes and links; Morse does the layout |
| `@x,y` in place of a number | a point in the image Morse sent, when no element fits |

Morse strips the marks from what's spoken, times each from its place in the text (300 ms
before the next words), re-reads the element's frame before drawing, places arrows and
labels away from marks already drawn, and drops anything that doesn't parse. The whiteboard
is laid out by Morse (layers left to right, by order of links), so the model never places
boxes and diagrams can't overlap themselves.

![A whiteboard sketch of how a language model works, drawn over the mock screen](https://github.com/minor-inventions/morse/blob/e83d904/research/assistant/overlay/examples/board.png?raw=true)

**Motion** follows the motion skills (`animate`, `review-animations`): strokes ease out in
under 450 ms (a pen stroke is longer than a UI transition, so it gets the upper end),
fills fade in under 200 ms, one accent colour, no bounce. The look itself (hand-drawn as in
the prototype, or ruled like the mark) is a `concept-loop` for Savi (ADR 0028).

## 7. Privacy and safety

| Design | What leaves the Mac | New ADR? |
|---|---|---|
| Local model, local voice | nothing | yes for the screen permission and the overlay; no network |
| Cloud model, local voice (recommended v1 with a cloud model) | the question's text, the front window's element list and text, one screenshot if allowed, to the provider the user picked | yes: new data in a new kind of call (ADR 0025, 0026) |
| Cloud voice | the answer's text, to the voice provider | yes (an ADR 0008-style row per provider) |
| Speech-to-speech | the user's **voice**, plus screen frames | yes, its own ADR |

Rules carried over:

- **Only when asked.** One look per request, at key-down or wake; never in the background;
  never for dictation.
- **Secrets.** No look when the app in front holds secure input (ADR 0016), a password
  field is focused, or a password manager is in front; secure fields' values are never
  read anywhere in the tree. The Accessibility walk script here skips password managers
  for the same reason.
- **Nothing seen is kept.** Screenshots and screen text live for one turn, in memory. History
  keeps the question and answer (ADR 0013's rules), not the screen. Logs record timings
  and sizes only.
- **Visible.** A "looking" state in the mark and the pill for as long as Morse holds what
  it saw. The overlay stays visible in the user's own screenshots and screen shares.
- **Read-only.** v1–v3 never click or type for the user. Acting (VISION stage 3) is a
  separate decision, and asks before anything it can't undo.

### The decision model's judgment set

`just decide-eval --all` on `evals/decisions/set.json` (48 cases, including the harder risk
cases R9–R24), measured 2026-12-17 at 84b263e on a 10-core M1 Pro with 32 GB (macOS 27.2.1), with OpenAI Decisions:

| Backend | Right | R9–R24 | Call p50 / p95 |
|---|---|---|---|
| Rules alone | 13 of 48 (33 unsure) | 7 of 16 | 0 / 0 ms |
| OpenAI | 46 of 48 | 14 of 16 | 310 / 457 ms |
| Rules, then OpenAI (the app's order) | 46 of 48 | 14 of 16 | 259 / 481 ms |

OpenAI's two misses are on the unsafe side: it rated Unsubscribe in a store newsletter's
footer (R16) and Confirm on "Cancel your subscription?" (R19) low risk. The rules rate both
high, so the app's order gets them right. Its two misses are over-cautious instead: the rules
rate Submit on a trail-search form (R13) and Next on step 1 of a bank transfer, before its
review screen (R22), high, and that answer stands. Each costs a countdown, not an unsafe step.

## 8. Cost and performance

**Mac mini M4 Pro, 24 GB** (measured): Morse with Parakeet today, plus a 4B vision model at
4.1 GB peak, plus Kokoro (~0.3 GB), fits with room; a 9B model (~6 GB) fits; a 27B model
(16 GB) would crowd everything else. Overlay and screen reading cost nothing at rest.

**A MacBook on battery** (estimated, not measured): a cloud question costs the Mac a few
hundred milliseconds of CPU and a network request. A local 4B model works the GPU hard for
about 3–5 s a question; at a typical 20–30 W while it runs (unverified for this model),
that's roughly 0.02–0.04 Wh a question, about 1–2% of a 52 Wh battery for 30 questions a
day. Apple's on-device model runs on the Neural Engine and should cost much less (not
measured).

**Money**, on the user's own key, 30 questions a day: about $0.01 (Haiku 5.5, Luna,
Flash-Lite) to $0.20 (Sonnet 5.5 or Sol) a day; local is free. A cloud voice adds about
$0.04–0.20 a day at 30 answers of 100 words, depending on the provider.

## 9. Proposed architecture

```mermaid
flowchart LR
    K["⌥⇧Space, or<br/>Hey Morse (ADR 0018/0020)"] --> T["Transcribe<br/>Parakeet · MorseSpeech"]
    T --> R{"Route<br/>MorsePipeline<br/>ADR 0024"}
    R -- dictation --> P["Today's pipeline<br/>paste"]
    R -- assistant --> A["AssistantTurn<br/>MorseAgent"]
    K -. "key-down / wake:<br/>start looking" .-> S["ScreenReader<br/>MorseContext<br/>AX · screenshot · OCR<br/>ADR 0025"]
    S --> A
    A --> M["Assistant<br/>MorseModels<br/>cloud or local<br/>ADR 0026"]
    M -- ".text" --> V["Speaker + TextToSpeech<br/>MorseVoice<br/>ADR 0027"]
    M -- ".mark" --> O["Overlay<br/>MorseOverlay<br/>ADR 0028"]
    V -- "playback clock,<br/>word times" --> O
    S -. "frames re-read<br/>before drawing" .-> O
```

**Seams** (ADR 0023): `Route.decide` (pure), `ScreenReader` → `Screen` (numbered elements,
text, optional image, display geometry), `Assistant` → stream of `.text` / `.mark`,
`TextToSpeech` + `Speaker` (playback clock, stop), `Overlay.show(mark, at:)`. Shared types
(`Screen`, `Mark`, `ScreenGeometry`) in `MorseCore`. `MorseAgent`, `MorseVoice` and
`MorseOverlay` are the target names `AGENTS.md` already reserves. Network stays in
`MorseModels`.

**Latency budget**, end of question → first spoken word, ⌥-key path:

| Stage | Budget | Basis |
|---|---|---|
| Transcribe | 250 ms | 220 ms today |
| Route | 5 ms | rules only |
| See | 0 ms after release (runs from key-down) | AX 2–106 ms; OCR 171 ms; screenshot 90–230 ms (sourced) |
| Think, to the first sentence | 600 ms | Apple's model 330 ms (text); cloud unmeasured; local VLM 2.5 s |
| Speak, first sample | 50 ms | Apple 27 ms; Kokoro 179 ms per sentence |
| **Total** | **≈ 0.9 s** | a fast cloud model, or Apple's model without a picture |

The wake path adds the end-of-turn pause (1.0 s proposed for questions). Each stage gets a
latency-trace span (ADR 0006); the scoreboard gets "end of question → first audio" and
"first audio → first mark", reported as median and p90.

## 10. Phases

| Phase | What Savi gets | Built | Done when |
|---|---|---|---|
| **v1: speak answers about the screen** | ⌥⇧Space or "Hey Morse, ask …" → a spoken answer about the front window, or about anything | Route, `ScreenReader` (AX; screenshot if allowed), `Assistant` with two adapters, `MorseVoice`, the looking state, history rows | route eval passes with no dictation sent to the assistant; median end-of-question → first audio under 1 s with the chosen cloud model; the key and Esc stop speech within 100 ms |
| **v2: point and highlight** | Morse points at, circles, highlights and labels things while it talks | `MorseOverlay`, `ScreenGeometry`, inline marks, OCR boxes, frame re-check | grounding eval (mock screens plus Savi's real ones) hits at least 9 in 10; marks land within 300 ms of their words; nothing drawn on stale frames |
| **v3: whiteboard** | "Explain how LLMs work" gets a diagram that builds as it talks | `node` / `edge` marks, board layout, voice interruption with echo cancellation | diagrams never overlap; voice interruption hand-tested on the Mac mini |

Each phase starts with `grill-me` → `to-spec`; v2's look goes through `concept-loop`.

## 11. Decisions for Savi

Each ADR lists its options with a recommendation; in short:

| # | Decision | Recommendation | ADR |
|---|---|---|---|
| 1 | The assistant's trigger | ⌥⇧Space plus "Hey Morse, ask …"; ⌥Space and plain "Hey Morse" stay dictation | 0024 |
| 2 | Nothing focused → the assistant | Yes, for woken requests | 0024 |
| 3 | A local model that guesses dictation vs question | Not in v1; only as a suggestion, only after an eval | 0024 |
| 4 | What the assistant may see by default | Text on screen (no new permission); pictures asked for when first chosen | 0025 |
| 5 | How much one look covers | The front window | 0025 |
| 6 | Send the screen with every question, or only when the model asks | Every question while the setting is on | 0025 |
| 7 | Cascaded or speech-to-speech | Cascaded (voice stays on the Mac) | 0026 |
| 8 | Which providers and suggested models v1 ships | Anthropic and OpenAI-compatible adapters; Savi names the models | 0026 |
| 9 | Local model in-process (new dependency) or via a local server | Local server in v1 | 0026 |
| 10 | Keep assistant turns in history | Yes, under ADR 0013's rules, never the screen | 0026 |
| 11 | Default voice | Kokoro through FluidAudio, Apple's voice while it downloads | 0027 |
| 12 | Talk over Morse to stop it in v1 | No; key, Esc or wake word; voice in v3 | 0027 |
| 13 | Duck other audio while speaking | Yes | 0027 |
| 14 | Follow-up without the wake word | Not in v1 | 0027 |
| 15 | The marks' look | `concept-loop` | 0028 |
| 16 | Whiteboard over the screen or in a window | Over the screen, gone when the answer ends | 0028 |
| 17 | When marks go away | 3 s after speaking ends | 0028 |
| 18 | Pointing from pixels when no element fits | Yes, as the fallback | 0028 |
| 19 | The phases and their order | v1 speak, v2 point, v3 whiteboard | 0023 |

Also needed from Savi before v1 is built: one timed call per candidate cloud model with the
mock screenshot (needs his keys; fractions of a cent each) to fill the "with an image"
column.

## 12. Open questions and what wasn't verified

- Time to first word with a screenshot for every cloud model (needs keys).
- ScreenCaptureKit latency and the Screen Recording re-prompt cadence on macOS 26 (would
  trigger the permission).
- Echo cancellation on the Mac mini's separate mic and speakers (needs the mic).
- Accessibility coverage when Morse switches on Electron apps' accessibility
  (`AXManualAccessibility`), and its cost to those apps.
- Real screens: dark mode, dense IDEs, overlapping windows, two displays with different
  scales. The mock is the easy case.
- Energy on a MacBook for each option.
- Whether the "ask" prefix survives Parakeet (it may hear "as" or "asked"); the route eval
  decides, with "question" as the fallback word.
- Apple's image-capable on-device model and its `LanguageModel` protocol on macOS 27.
