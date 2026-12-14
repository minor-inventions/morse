---
status: superseded
superseded-by: [0055]
date: 2026-12-08
deciders: [Savi]
note: "Savi decided on 2026-12-09: the board now, then a canvas panel for strong cloud brains (panel opens at once with title and loading state, spoken intro while the page is written, page streams in, later sentences light up its parts). Decisions 2-4 take the recommendations: over the middle of the front window's display, leaves 3 s after the voice, keeps the small dim title. Names in the body are from before ADR 0038's registry: Question.canvas is now TurnFacts.cloud, and CanvasCapability is offered only for a cloud brain (MorseAgent/Capabilities/)."
area: [ui, pipeline]
supersedes: []
extends: [0028, 0023]
related: [0032, 0031, 0026]
code: [Packages/MorseKit/Sources/MorseOverlay/Visual.swift, Packages/MorseKit/Sources/MorseOverlay/Board.swift, Packages/MorseKit/Sources/MorseOverlay/BoardLayout.swift, Packages/MorseKit/Sources/MorseOverlay/BoardPainter.swift, Packages/MorseKit/Sources/MorseOverlay/BoardPieces.swift, Packages/MorseKit/Sources/MorseOverlay/BoardStyle.swift, Packages/MorseKit/Sources/MorseOverlay/OverlayBoard.swift, Packages/MorseKit/Sources/MorseOverlay/Page.swift, Packages/MorseKit/Sources/MorseOverlay/PageShell.swift, Packages/MorseKit/Sources/MorseOverlay/PageSplitter.swift, Packages/MorseKit/Sources/MorseOverlay/OverlayPage.swift, Packages/MorseKit/Sources/MorseAgent/AssistantTurn.swift, Packages/MorseKit/Sources/MorseModels/Assistant.swift, docs/design/board.md, research/assistant/visuals/, docs/research/assistant-visuals.md]
---

# 36. Morse draws new pictures on a board of its own, from a small catalog the brain fills in as it speaks

**Context.** Marks (ADR 0028, 0032) point at what's already on screen. Savi wants the
assistant to draw something new when the screen has nothing useful or the question is about
an idea: how something works, a comparison, a timeline, a few numbers. ADR 0028 reserved
`[[node]]` and `[[edge]]` for this and left it to v3. The research
([`docs/research/assistant-visuals.md`](../research/assistant-visuals.md)) built three ways
and ran them on 30 questions with two local models (Qwen3.5-4B and Qwen3-VL-8B):

- **Board:** inline tags from a catalog of four kinds (flow, timeline, table, bars), one piece
  per sentence; Morse lays out and draws natively.
- **Mermaid:** a code block before the speech, boxes revealed by `[[show id]]`, in a
  sandboxed web view.
- **SVG:** a whole picture before the speech, parts revealed by `[[step n]]`, same web view.

Graded by eye, good / usable / broken: board 6/7/1 (4B) and 6/7/3 (8B); Mermaid 3/9/10 and
4/4/3; SVG 0/8/15 and 2/5/4. The board never delays the first word; with a fast cloud brain
Mermaid's block costs about 0.3 s and SVG's over 2 s. Mermaid shrinks long diagrams below
11 pt and draws a flowchart even for comparisons; SVG overlaps and clips text. The board's
weakness: the 4B drew with it for 14 of 25 questions that wanted a picture, against 22–23 for
the code blocks (the 8B went the other way, 16 against 11). Without a worked example in the
prompt no approach built a picture up over its sentences; with one, most did. No cloud brain
was measured.

**Decision.**

1. **The brain draws with inline tags from a catalog,** written before the sentence that
   explains each piece, in the reply it already streams:
   `[[board flow "How a fridge stays cold"]] [[node c "Compressor"]] A pump called…`.
   Kinds: `flow` (`node`, `edge`), `timeline` (`event`), `compare` (`columns`, `row`),
   `chart` (`bar` with a number and a unit). `focus` moves the ink to a piece already drawn.
   At most one board an answer, and never a board and marks in the same answer.
2. **Morse lays it out and draws it natively** (Core Animation, one borderless click-through
   panel under the overlay's window rules). Drawn pieces never move: the view widens when a
   new piece needs room. The newest piece is in the marks' ink, the rest white; text never
   gets smaller than 11 pt.
3. **Timing is the marks' timing.** A sentence's pieces appear when its voice starts
   (`MarkedSentences`, `AssistantTurn`); the board leaves 3 s after the voice ends.
4. **A lasting stage.** A `Visual` spec type in `MorseOverlay` (pure, tested like `Mark`);
   `Mark(parsing:)` learns the board tags; `MarkedSentences.Sentence` carries pieces next to
   marks; a `Board` protocol and a `BoardStage` hold the rules, tested with a fake canvas;
   renderers sit behind a `BoardCanvas` protocol so a web renderer (Mermaid, for kinds the
   catalog lacks) could be added later without changing the protocol.
5. **The prompt section** is version 2 from the research, with one worked example.
6. **Bad pieces are dropped and counted,** like broken marks: edges to boxes never drawn,
   bars that aren't numbers, pieces of the wrong kind, anything before `[[board]]`. Logs get
   counts only.

No new network call, permission or dependency: the picture is built from text the brain
already sends, and nothing is fetched or run from outside the app.

**Calls for Savi.** Each has a recommendation; the research lists the trade-offs.

1. How the brain draws: the board now, then a canvas panel for strong cloud brains
   *(recommended, Savi's lean on 2026-12-08)*; the board alone; Mermaid; SVG; or the board
   now and Mermaid later. The canvas: when the user's brain is a strong cloud model (their
   own Anthropic or OpenAI key, ADR 0026) and the question wants something rich, the brain
   writes an HTML page that runs in a web view with no network and no file access. The
   timing is handled the way ChatGPT's canvas does it: a first tag opens the panel at once
   with the title and a quiet loading state, a spoken intro covers the seconds the page
   takes to write, the page streams in top to bottom, and later sentences light up its
   parts with `[[step n]]`. Local brains keep the board, which is the only one that builds in
   step with each sentence. Needs a run with cloud brains before it's built: how good the
   pages are and how long they take to write.
2. Where the board sits: over the middle of the front window's display *(recommended)*;
   beside the front window; or above the pill.
3. When it leaves: 3 s after the voice, like marks *(recommended)*; or at the next question
   or Esc.
4. The brain's short title on the board, small and dim: keep it *(recommended)*, or drop it.

**Consequences.** Pictures can't overlap, spill or delay the voice, and they look like the
rest of Morse. Morse owns a small layout engine and only four kinds of picture; sequence
diagrams, mind maps and free drawings are out until a second renderer comes. Weak local
brains will draw less often than they could. Revisit if a cloud brain run shows the board's
draw rate staying low, or if users ask for kinds the catalog lacks often enough to justify
the web view and Mermaid's 5.7 MB.

**The canvas's sandbox (2026-12-09, built).** The page is the brain's HTML, so it is treated
as hostile. It runs in a `WKWebView` (`MorseOverlay/OverlayPage.swift`) where:

- nothing loads from anywhere: the shell is a string with no base URL, a compiled content
  rule blocks every request, and the page's CSP is `default-src 'none'` with only inline
  styles and `data:` images (`PageShell.swift`);
- the page runs no script: JavaScript is off for page content, and Morse's own functions
  (add what's new, light a step) run in a separate script world the page can't reach;
- what the brain wrote is cleaned before it's shown: only text, table, list and SVG
  elements stay, and `on…` handlers, links, `src` other than `data:image`, and styles with
  `url(` or `@import` are taken out;
- nothing is kept (`nonPersistentDataStore`), no navigation but the shell's own is allowed,
  and the panel never takes a click, a key or focus;
- a page stops at 200,000 characters, and a stop clears it at once.

It's offered only when the brain is a cloud model (`Question.canvas`), so the prompt section
and the larger reply limit (4,096 tokens) go only there. Local brains keep the board.
