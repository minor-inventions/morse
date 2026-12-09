---
status: accepted
date: 2026-12-08
deciders: [coordinator, Savi]
area: [pipeline, platform, performance]
supersedes: []
extends: [0005, 0012]
related: [0018, 0024, 0025, 0026, 0027, 0028]
code: [Packages/MorseKit/Sources/MorseAgent/, Packages/MorseKit/Sources/MorseVoice/, Packages/MorseKit/Sources/MorseCore/Screen.swift, Packages/MorseKit/Sources/MorseCore/TextToSpeech.swift, App/AppModel/AppModel+Assistant.swift, docs/research/assistant.md, research/assistant/]
note: "Savi, 2026-12-09: accepted as recommended, phases v1 speak, v2 point, v3 whiteboard. v1 built: Route, See, Think, Speak and the glue; Draw waits for v2."
---

# 23. The assistant is a chain of replaceable stages in MorseKit

Status: **accepted** 2026-12-09; v1 (speak) built, see Decided at the end. Research and measurements:
[`docs/research/assistant.md`](../research/assistant.md); scripts: `research/assistant/`.

**Context.** VISION's stage 2, "Show me": ask about what's on screen, hear the answer, and
see Morse point at the thing. Savi's examples: "Hey Morse, can you explain what's on the
screen?" and "Can you explain how LLMs work?", answered by voice, with Morse circling,
highlighting or sketching on the real screen as it talks. Today Morse has one path: audio
in, text pasted. The assistant adds five jobs (decide it's a question, see the screen,
think, speak, draw), each with options that will keep changing: the research found three
TTS vendors dead in 16 months, and model rankings that move every quarter. VISION says
"every part that thinks is a slot the user fills."

**Decision.** The assistant is built as stages, each behind a small Swift
protocol in `Packages/MorseKit`, testable without the app and without a network, the way
`SpeechToText` (ADR 0012) and `Cleanup` (ADR 0008) are today:

| Stage | Where | Seam | First implementations |
|---|---|---|---|
| Route | `MorsePipeline` | `Route.decide(trigger:, context:, transcript:)` → dictation, assistant, or command (a pure function) | the rules in ADR 0024 |
| See | `MorseContext` (its "screen later" slot) | `ScreenReader` → a `Screen`: numbered elements (role, label, frame), the window's text, optionally one image, the display geometry | Accessibility walk; ScreenCaptureKit one-shot; Vision OCR to fill gaps (ADR 0025) |
| Think | `MorseModels` (the only target with network APIs) | `Assistant`: question + `Screen` → an async stream of `.text` and `.mark` events | the user's chosen provider, cloud or local (ADR 0026) |
| Speak | new `MorseVoice` | `TextToSpeech`: sentence in, audio buffers and word times out; `Speaker` queues sentences, keeps the playback clock, stops at once | local voice first (ADR 0027) |
| Draw | new `MorseOverlay` | `Mark` (the drawing protocol) and `Overlay.show(_:at:)` driven by the speaker's clock | Core Animation overlay (ADR 0028) |
| Glue | new `MorseAgent` | `AssistantTurn`: runs one question through See → Think → Speak/Draw, and owns stopping | — |

Shared types (`Screen`, `Mark`, `ScreenGeometry` for points ↔ pixels ↔ displays) live in
`MorseCore`, pure and unit-tested. `MorseAgent`, `MorseVoice` and `MorseOverlay` are the
names `AGENTS.md` already reserves. The app gets one file, `AppModel+Assistant.swift`.

The model's answer is **one streamed text with marks inline**, written just before the
words they go with: `The export format is here [[circle 21]], and then you press Export
[[arrow 12 "then Export"]].` The `Assistant` adapter turns provider output into `.text` and
`.mark` events, so any model that streams text can draw, local ones included, and a mark's
position in the text is its timing. Marks point at element numbers from the `Screen`, and
at image coordinates only when no element fits.

**Latency budget**, from the end of the question to the first spoken word, on the
⌥-key path (VISION: "a spoken answer should start in under a second"):

| Stage | Budget | Measured or sourced |
|---|---|---|
| Transcribe (Parakeet) | 250 ms | 220 ms release → paste today |
| Route | 5 ms | rules only |
| See | 0 ms after release: starts at key-down or wake, in parallel | AX walk 2–106 ms per app here (one cold walk 2.3 s); OCR 171 ms; screenshot 90–230 ms (sourced) |
| Think, to the first sentence | 600 ms | Apple's on-device model 330 ms (text only); cloud with a screenshot not measured; Qwen3-VL-4B on this Mac 2.5 s |
| Speak, to the first sample | 50 ms | AVSpeechSynthesizer 27 ms warm |
| **Total** | **≈ 0.9 s** | met by a fast cloud model, or by a local one without a screenshot |

A woken question also waits for the end-of-turn pause (2 s in ADR 0020 for dictation);
ADR 0024 proposes a shorter one for questions. Each stage gets a span in the latency trace
(ADR 0006), and `just scoreboard` gets "end of question → first audio" and "first audio →
first mark".

**Phases**, each shippable alone:

1. **v1, speak answers about the screen.** Route, See (Accessibility, plus a screenshot
   if the user allows it), Think, Speak. Interrupt with the key or Esc. No drawing.
2. **v2, point and highlight.** The overlay and the first marks: point, circle,
   highlight, arrow, label, clear. Marks re-check their element's frame before drawing.
3. **v3, whiteboard.** `node` and `edge` marks drawn on a board Morse lays out itself;
   voice interruption with echo cancellation.

**Decided (2026-12-09).** Savi accepted the chain and the phases: v1 speaks, v2 points,
v3 draws on a whiteboard. v1 builds Route (`MorsePipeline/Route.swift`), See
(`MorseContext/ScreenReader.swift`, `ScreenPicture.swift`), Think (`MorseModels/Assistant.swift`
and two adapters), Speak (`MorseVoice`, `MorseSpeech/KokoroVoice.swift`) and the glue
(`MorseAgent/AssistantTurn.swift`). `Screen` and `TextToSpeech` live in `MorseCore` so the
stages share them without depending on each other. Draw waits for v2 (ADR 0028).

**Consequences.**

- A better model, voice or screen reader is a new adapter, not a rewrite. `just eval`-style
  test sets can run each stage alone: routing on labelled transcripts, grounding on the
  mock screen in `research/assistant/mock/`, mark parsing on recorded model output.
- Five more seams to keep tidy, and two new targets. Each later choice still needs its own
  ADR (0024–0028 propose them).
- Inline marks depend on models following a format; a model that won't is a model without
  drawing, not a broken answer (marks that don't parse are dropped, the words still play).
- Revisit if a speech-to-speech provider becomes the default (ADR 0026): Think and Speak
  would merge for that provider, behind the same `AssistantTurn`.
