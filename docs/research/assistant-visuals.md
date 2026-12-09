# Drawing a new picture while Morse talks

Researched and measured 2026-12-08 on Savi's Mac mini (Apple M4 Pro, 24 GB, macOS 26.6). No
microphone was opened, no screen was captured and no cloud model was called: the brains are two
local models (Qwen3.5-4B and Qwen3-VL-8B, 4-bit, MLX), the screens are text written into the
questions, and the films are drawn offscreen. The decision this feeds:
[ADR 0036](../adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md). The spike, its
data and how to rerun it: [`research/assistant/visuals/`](../../research/assistant/visuals/README.md).

## Why

Today the assistant can point at things in the window it read (marks, ADR 0028; the locator,
ADR 0032). Savi wants it to draw something new when there's nothing useful on screen or the
question is about an idea: "how do LLMs work", "explain the git rebase flow", "compare these
three", "what's the timeline of X". A diagram, a table, a timeline or a few bars, in a panel of
its own, built up as the voice gets to each part, like a teacher at a whiteboard. ADR 0028
already reserved `[[node]]` and `[[edge]]` for this and left the details to v3.

## The short version

Three ways for the brain to draw were built and run on 30 questions:

- **Board.** The brain fills in a small catalog with inline tags, one piece per sentence:
  `[[board flow "How a fridge stays cold"]] [[node c "Compressor"]] A pump called the
  compressor…`. Morse lays the picture out and draws it natively, in the marks' look.
- **Mermaid.** The brain writes a Mermaid diagram in a code block before it speaks, then
  `[[show id]]` before the sentence about each box. A sandboxed web view draws it.
- **SVG.** The brain writes a whole SVG picture first, grouped into `data-step` parts, then
  `[[step 2]]` before each sentence. Same web view.

What came out:

| | Board | Mermaid | SVG |
|---|---|---|---|
| 4B: drew a picture that rendered (of 25) | 13 | 17 | 22 |
| 4B: good / usable / broken, by eye | 6 / 7 / 1 | 3 / 9 / 10 | 0 / 8 / 15 |
| 8B: drew a picture that rendered (of 25) | 13 | 10 | 11 |
| 8B: good / usable / broken, by eye | 6 / 7 / 3 | 4 / 4 / 3 | 2 / 5 / 4 |
| Built up over two or more sentences (4B / 8B) | 10 of 13 / 10 of 13 | 8 of 17 / 9 of 10 | 22 of 23 / 10 of 11 |
| Delay to the first spoken word, fast cloud stand-in | none (1.0 s) | +0.3 s (1.3 s) | +2.2 s (3.2 s) |
| Text overlapping or cut off | can't happen | never | 4 of 23 (4B) |
| Runs on | Core Graphics, nothing new | a web view and 5.7 MB of JavaScript | a web view |

(Prompt version 2, with one worked example; Morse's parser forgiving two slips. "Broken" means
unreadable, cut off, overlapping, misleading or failed. The 4B board column was graded before
rows wrapped at four boxes.)

SVG renders most often and looks worst: free drawing without a layout engine gives
overlapping labels, black shapes on the dark panel and pictures that run off the edge, and the
voice waits seconds for the whole picture before it can start. Mermaid looks tidy when it works,
but its text shrinks below 11 pt on anything long (7 of 17 with the 4B), it draws a flowchart
for everything (a comparison came out as `Starter → Team → Business`), and the voice waits for
the block. The board never delays the voice, can't overlap or spill, and gave the most good
pictures with both models; its weakness is that a small model draws less often with it (14 of
25 questions with the 4B, against 22 and 23 for the code-block ways), and it can only draw
four kinds of picture.

The recommendation is the board, as a lasting stage with the renderer behind a protocol, and
Mermaid kept as a possible second renderer for the kinds the catalog lacks. The calls for Savi
are at the end.

## How others do it

Researched on the web on 2026-12-08; sources at the end.

| System | How the model says what to draw | Streams in? | Safety |
|---|---|---|---|
| Vercel AI SDK, generative UI | Tool calls; the app maps each tool to a component. The older RSC `streamUI` is still marked experimental and Vercel points production users to AI SDK UI [1][2][4] | Yes: tool input streams (`input-streaming`) since 5.0, so a part can draw before it's complete [5] | Only components the app ships |
| Vercel Labs json-render | JSON spec (a root and a flat map of elements) checked against a catalog of components with Zod schemas; "no arbitrary code execution" [6] | Yes, as the spec streams | Catalog only. Apache-2.0 |
| v0 | Generates React code (shadcn/ui, Tailwind) into a sandbox [7][9] | Code, previewed when it builds | Sandbox; cloud |
| Claude inline visuals | HTML and SVG written by the model, shown inline in chat, decided by Claude; artifacts are the persistent side-panel version [12][13][15] | Not documented | Sandboxed frame |
| ChatGPT canvas, Apps SDK | Canvas runs React or HTML the model writes, and may fetch npm packages [16]; apps use MCP Apps [18]. Math and science "dynamic visuals" cover a fixed list of about 70 concepts [20] | Canvas: code | Sandbox; admins can turn off its network |
| MCP Apps (SEP-1865) | A server declares `ui://` HTML resources; tools point to them [22][23] | — | Sandboxed iframe, required CSP, postMessage bridge [25] |
| Google A2UI (1.0, Nov 2026), AG-UI | Declarative JSON naming only components the client registered; a flat list with ids so it can be generated piece by piece. Renderers include SwiftUI [26][27][28]. AG-UI is the event transport [29] | Yes | Catalog only. Apache-2.0 |
| tldraw agent kit | Typed actions validated against schemas, applied to the canvas [31] | Each action applies as soon as it has streamed in full | SDK needs a paid licence for commercial use; the free one keeps a watermark [32] |
| Excalidraw text-to-diagram | The model writes Mermaid; an MIT library converts it to Excalidraw shapes [35][36] | No | MIT |
| Clicky ([farzaa/clicky](https://github.com/farzaa/clicky)) | One `[POINT:x,y:label]` tag at the end of the reply, in screenshot pixels; a blue triangle flies to it on a curve and a bubble shows the label. No generated pictures in the open-source code (read 2026-12-08) | No: the tag comes after the speech | MIT. The newer HeyClicky is closed; third parties say it also draws arrows and circles on screen (unverified) |

Teaching tools that explain while they speak all write the narration first and key the visuals
to it. TheoremExplainAgent plans the story and narration, then writes Manim; full videos
rendered for o3-mini 93.8% of the time, GPT-4o 55%, Claude 3.5 Sonnet 2.1%, and without
retries o3-mini managed only 3–7% [48]. Paper2Video times a cursor to WhisperX word timestamps
[51]. manim-voiceover puts `<bookmark mark='A'/>` tags in the narration and waits for them [52].
None of the shipping products found (Khanmigo, Gemini's guided learning, NotebookLM video
overviews, ChatGPT's study visuals) documents a picture drawn live, in step with the voice
[40]–[47].

Two patterns run through all of it. The tools that work in production constrain the model to a
catalog and let the app render (json-render, A2UI, tldraw, AI SDK tools); free code (v0, canvas,
Claude's visuals) runs in a sandbox with a strong model behind it. And where speech is involved,
narration comes first and visuals are tied to its sentences or words.

## Renderers

| Renderer | Licence | Offline in Morse | Expressive | LLM reliability, published | Builds up as text streams | Steps in time with sentences |
|---|---|---|---|---|---|---|
| **Morse's own board** (Core Graphics or Core Animation) | ours (MIT) | yes, nothing to ship | four kinds: flow, timeline, table, bars | measured here only | yes, piece by piece | yes, each piece is in its sentence |
| Mermaid | MIT | yes: 5.7 MB minified, 1.7 MB gzipped (measured, 12.4.1) in a web view | flowchart, sequence, timeline, xy, pie, mindmap and more; no table | DIAGRAM-FAIL-BENCH: a coding agent made working diagrams 51% of the time, 60% with a verify loop, 96% with retrieval-guided repair [55]; MermaidSeqBench syntax scores 39–92 for small models, judges disagreeing [54] | re-render on each line; layout jumps | not built in: flowchart boxes can be revealed by id (built here) |
| D2 | MPL-2.0 | WASM | strong diagrams and layouts | none found | re-render | not built in |
| Graphviz (`@hpcc-js/wasm-graphviz`) | Apache-2.0 wrapper (Graphviz itself EPL, unverified) | WASM | any graph, plain look | none found | re-render | by element id |
| Excalidraw, rough.js | MIT | yes (React app) | hand-drawn whiteboard | through Mermaid [35] | element by element | yes |
| tldraw | commercial licence or watermark | yes | full canvas | — | per action | yes |
| Vega-Lite | BSD-3 (unverified) | yes | rich charts | GPT-4 87% right in NL4DV-LLM, failures mostly malformed JSON [58]; GPT-4-Turbo over 90% valid completions [59] | re-render | limited |
| Observable Plot | ISC | yes | concise charts | none found | re-render | no |
| Chart.js / ECharts | MIT / Apache-2.0 (unverified) | yes | common / very broad charts | VisEval: crashing chart code 3.3% for matplotlib, 25.4% for seaborn with GPT-4; rarer libraries fail more [56] | data updates animate | built-in animations |
| Swift Charts | Apple | native (macOS 13+) | standard charts | none: the model would write data, not code | yes | yes, with stable ids |
| SwiftUI Canvas, Core Animation | Apple | native | anything we build | — | yes | yes |
| Motion Canvas | MIT (a GPL switch postponed) | yes | code-driven explainer animation | none found | no: code must compile | yes |
| Manim CE | MIT | needs Python, LaTeX, ffmpeg | the best math animation | 2–94% by model, retries essential [48] | no: renders video | yes, with bookmarks |
| Remotion | free up to three people, paid above | yes | React video | none found | no | yes |
| Raw SVG | — | yes | anything | none for general models; measured here | element by element | yes, with step groups |
| React components in a web view | depends | if bundled | whatever catalog ships | json-render, A2UI | yes | yes |

For laying out boxes natively there are Swift ports of dagre and ELK (dagre-swift, ElkSwift)
[75][76], maturity unverified. The board here uses a dozen lines of its own (layers left to
right, four boxes a row) and doesn't need either yet.

What rules options out for Morse: tldraw's and Remotion's licences; Manim's Python and LaTeX;
anything that needs a network or code from outside the app (ADR 0026 lets only the brain call
out). What's left is native drawing, or a renderer bundled into a web view with no network and
no file access.

## The protocol between brain and panel

| | Inline tags in the spoken stream | One block written before the speech | A tool call with a JSON spec | A second request just for the picture |
|---|---|---|---|---|
| Example | `[[node t "Tokens"]] It starts by…` | ```` ```mermaid ```` then `[[show t]] It starts…` | `draw({kind:"flow", nodes:[…]})` | the same question, asked twice |
| Delay to the first word | none | the block's length | the call's length, if it comes first | none |
| In time with the voice | free: a tag's place is its time | needs reveal tags | needs step ids in the speech | needs step ids, two answers to agree |
| Works with any brain that streams text | yes (ADR 0023's rule) | yes | only providers and local servers with streamed tool calls; their streaming differs | yes |
| What it costs | the model must interleave (a worked example in the prompt did it) | the voice waits | per-provider code | twice the tokens; a second request is more of the same data to the same provider |

Inline tags are what marks already use. `MarkParser` takes them out before anything is cut
into sentences, so the voice can't read them, and `MarkedSentences` gives each sentence the
tags written before its first word. A board piece rides the same path and shows when its
sentence starts to play, exactly as a mark does (ADR 0028's timing). Sentence-level timing was
enough in the films; nothing here needed word timings.

**When to draw.** The prompt section tested here says: draw when a picture explains better
than words (how something works, a process, a comparison, events over time, a few numbers);
draw from the screen when the screen holds the steps or numbers; don't draw for a simple fact
or yes-or-no; when the user wants to find something on screen, point with a mark instead. On
the five questions that shouldn't draw (three simple facts, two "where's the button"), the
models drew a picture once in 30 tries over the v2 runs, and that once was "how do you say
thank you in Japanese" as an SVG.

## The spike

`research/assistant/visuals/`: a question set, the three prompt sections, a generator that runs
a local model and keeps when each piece of text arrived, and a Swift tool that scores and films.

- **30 questions** (`questions.json`): 11 flows, 5 comparisons, 4 timelines, 5 charts, 3 simple
  facts and 2 "where is it on my screen". Four come with a screen in Morse's own format (a
  Numbers table to chart, a README to explain, a git error, a pricing page).
- **Prompts** (`prompts.py`): Morse's system prompt from main, plus one section per approach.
  Version 1 explains the protocol; version 2 adds "spread the pieces out" and one worked
  example (a fridge, a question not in the set).
- **Scoring** (`visuals score`): each answer is cut the way Morse would cut it; the board is
  read and laid out; Mermaid and SVG go through a web view with no network (every request
  blocked by a content rule, a CSP with no sources, no stored data, the page loaded from a
  string, Mermaid injected from a local copy). It records whether a picture rendered, whether
  the voice would read any markup, how many sentences the picture builds over, overlapping
  text, anything past the panel's edge, the smallest text, render time, and the times of the
  first word and first piece of picture. Every picture is saved and tiled into a sheet per
  approach (`results/*/sheet-*.png`).
- **Lenient parsing.** Morse's parser forgives two slips, as it does for marks: an SVG ends at
  `</svg>` even if the model forgets the closing fence, and tags written inside a code block
  are taken out of it. The renderer adds a missing SVG namespace, and a table with rows but
  no header is drawn without one. `LENIENT=0` scores without them.
- **Films** (`film.sh`): the three approaches on the same three questions, plus a chart drawn
  from the screen, with hand-written answers standing in for a strong cloud brain. Each film
  is posed frame by frame at 30 fps, like `just marks-film`: the stand-in brain sends its
  first text at 600 ms and 400 characters a second after; each sentence is voiced 150 ms after
  it's whole and lasts its length at 15 characters a second (Kokoro's pace); the panel leaves
  3 s after the voice ends, as marks do. The line under the panel is for review only.

## Results

### Version 1 prompts, Qwen3.5-4B

| | Board | Mermaid | SVG |
|---|---|---|---|
| Drew a picture that rendered, strict parse (of 25) | 8 | 19 | 8 |
| … with the lenient parse | 8 | 20 | 19 |
| Built up over two or more sentences | 0 | 0 | 1 |
| Drew when it shouldn't (of 5) | 1 | 1 | 0 |

Without an example the small model never spread a picture over its sentences: it put every
tag in one place, usually after the last sentence, so the whole picture appeared at once.
Eleven of its SVGs failed only because the closing fence was missing; three Mermaid blocks
failed because it wrote `[[show]]` inside the diagram.

### Version 2 prompts (one worked example)

| | Board 4B | Mermaid 4B | SVG 4B | Board 8B | Mermaid 8B | SVG 8B |
|---|---|---|---|---|---|---|
| Drew a picture (of 25 that want one) | 14 | 22 | 23 | 16 | 11 | 11 |
| … that rendered | 13 | 17 | 22 | 13 | 10 | 11 |
| Built up over two or more sentences | 10 | 8 | 22 | 10 | 9 | 10 |
| Reveal tags naming a box that isn't there | 0 | 6 | 0 | 0 | 4 | 0 |
| Overlapping text / past the panel's edge | can't | 0 / 0 | 4 / 4 | can't | 0 / 1 | 1 / 0 |
| Smallest text under 11 pt | 2 | 7 | 0 | 2 | 2 | 1 |
| Drew when it shouldn't (of 5) | 0 | 0 | 1 | 0 | 0 | 0 |
| Markup the voice would have read | 0 | 0 | 0 | 0 | 0 | 0 |
| Render time, median | 1 ms | 18 ms | 1 ms | 1 ms | 21 ms | 1 ms |

One worked example changed everything about timing: pictures built up over the answer went
from 0 to most of them. The board's failures are quiet ones (the 8B opened a board three times
and then wrote no pieces, so nothing appeared). Mermaid's are loud: parse errors on chart syntax
(`xychart-beta` with a missing colon, five times for the 4B) or a lexer error on a curly quote.

### How they look, graded by eye

Every picture drawn for a question that wants one, from the sheets:

| | Good | Usable | Broken |
|---|---|---|---|
| Board, 4B | 6 | 7 | 1 |
| Mermaid, 4B | 3 | 9 | 10 |
| SVG, 4B | 0 | 8 | 15 |
| Board, 8B | 6 | 7 | 3 |
| Mermaid, 8B | 4 | 4 | 3 |
| SVG, 8B | 2 | 5 | 4 |

Good reads at a glance and is the right kind of picture; usable is readable but awkward (small
text, the wrong kind, missing arrows, the model's facts wrong); broken is unreadable, cut off,
overlapping, misleading or failed. The lists are in `results/grades-*.json`. The board's
"usable" are mostly the model's doing: boxes with no arrows between them because it never
wrote an edge, or a table with the wrong things in its rows. Mermaid's "broken" are mostly long
chains shrunk to unreadable text and the wrong diagram kind (sequence diagrams for the water
cycle and Apple's products). SVG's are labels running into each other and off the panel, and
shapes left black on the dark board.

### Time

| Median, from the end of the question | Board | Mermaid | SVG |
|---|---|---|---|
| First word, 4B on this Mac | 2.1 s | 3.0 s | 7.5 s |
| First piece of picture, 4B on this Mac | 2.3 s | 2.6 s | 7.1 s |
| First word, 8B on this Mac | 3.7 s | 4.1 s | 14.4 s |
| First word, fast cloud stand-in | 1.0 s | 1.4 s | 3.2 s |
| First piece of picture, fast cloud stand-in | 1.1 s | 1.1 s | 2.8 s |

The cloud rows replay each answer's own text at the stand-in's speed (600 ms, then 400
characters a second): an assumption, not a measurement. They show the shape of it: a picture
written before the speech delays the first word by the picture's length. Mermaid's block was
short enough to cost about 0.3 s; SVG's cost over 2 s. With the board, the first piece shows
with the first sentence that names one.

A web view costs more before anything draws: 250–725 ms from nothing to a page with Mermaid
loaded (five runs on this Mac), so it would have to be made while the brain thinks, as the
locator reads text off the picture then (ADR 0032).

### The films

Ten films (MP4 and GIF) are in the PR: the board, Mermaid and SVG on "how do LLMs work", "compare
SQLite, Postgres and MongoDB" and "the timeline of the space race", side by side, and the board
charting the Numbers table from the screen. `research/assistant/visuals/film.sh <folder>`
makes them again.

In them: the board builds one box, row or event per sentence, the newest in the marks' warm ink
and the rest in white, and widens its view when a piece needs room, so nothing already drawn
moves. Mermaid's flowchart reveals box by box too, but at its final size from the start, so a
five-box chain begins as one small box at the left. Its timeline and table-like pictures can't
be revealed in steps at all. SVG reveals step by step after a silence while the picture is
written.

One gap shows in the board's LLM film: a flow that wraps to a second row and then loops back
draws its loop arrow across the wrap's elbow. Routing arrows around each other is work the
real layout would need.

## What the spike found that wasn't obvious

- **A worked example is the difference between a picture that builds and one that appears.**
  Same models, same rules, one example: built-up pictures went from 0 of 9 to 10 of 13 on the
  board, 1 of 19 to 22 of 23 for SVG.
- **Code blocks make a small model draw more, inline tags make it draw less.** The 4B drew a
  board for 14 questions and a code block for 22–23. The 8B went the other way (16 boards, 11
  of each code block). Whether to draw is the least reliable part with small models; a strong
  cloud brain wasn't measured.
- **"Renders" isn't "readable".** SVG rendered most often with the 4B (22 of 25) and gave no
  good picture at all. Measuring only parse success would have picked the worst option.
- **Mermaid draws a flowchart for everything.** With no table in its vocabulary, comparisons
  came out as chains of boxes, which suggest an order that isn't there.

## Options for Savi

Listed neutrally; the recommendation is marked.

**1. How the brain draws.**

| | What it is | For | Against |
|---|---|---|---|
| A. Board *(recommended)* | Inline tags, a catalog of four kinds, Morse lays out and draws natively | Never delays the voice; can't overlap or spill; the most good pictures with both models; the marks' look; no new dependency; works with any brain that streams text | Four kinds only (flow, timeline, table, bars); a small model draws less often with it; Morse owns the layout code |
| B. Mermaid | A code block first, boxes revealed by id, in a sandboxed web view | Many diagram kinds; well-known syntax, the most studied | Voice waits for the block; small text on long diagrams; no tables; a 5.7 MB bundle and a web view (250–725 ms cold); only flowcharts reveal in steps; parse errors |
| C. SVG | Free drawing in a sandboxed web view | Anything at all | Voice waits seconds; overlapping and clipped text; the fewest good pictures; must be sanitized |
| A, then B for what A can't draw | The board first; Mermaid later as a second renderer behind the same protocol, for sequence diagrams and mind maps | Room to grow without changing the protocol | Two renderers to keep looking alike |

**Later: a canvas for strong cloud brains.** Savi's lean after reading the above (2026-12-08):
ChatGPT's canvas and Claude's artifacts are the most impressive pictures anywhere because a
frontier model writes a whole page. The SVG test here was weak only because a 4B model drew
it. Users can already pick their own Anthropic or OpenAI key (ADR 0026), so when the brain
is strong and the question wants something rich, Morse could show a sandboxed HTML page as
well as the board. The page can't build in step with each sentence, but the wait can be
hidden as canvas hides it: the panel opens on the first tag with its title and a loading
state, the brain speaks an intro while it writes the page, the page streams in top to
bottom, and later sentences light up its parts. Not measured: it needs a run with cloud
brains (the providers' fast default models and one stronger model each) for quality and
time to a usable page.

**2. Where the board sits.** Over the middle of the display the front window is on, as in the
films *(recommended: the "board over the middle" ADR 0028 proposed, and where the eye already
is)*; or beside the front window, so a picture made from the screen doesn't cover what it was
made from; or just above the pill.

**3. When it leaves.** 3 s after the voice ends, like marks *(recommended: one rule for
everything Morse draws, nothing to close)*; or it stays until the next question or Esc, like a
teacher's board.

**4. A title on the board.** The films show the brain's short title, small and dim, at the top
left. It's text Morse shows that isn't the answer, which the minimal-UI rule questions. Keep it
*(recommended: it says what the picture is before the first box arrives)*, or drop it.

## The lasting stage

How the board would join the assistant's chain (ADR 0023), keeping to the files other sessions
own as little as possible:

- **`Visual`** (`MorseOverlay`): the spec. A kind (flow, timeline, compare, chart), a title,
  an optional unit, and pieces (`node`, `edge`, `event`, `columns`, `row`, `bar`, `focus`).
  Pure and unit-tested, like `Mark`.
- **Parsing.** `Mark(parsing:)` learns the board tags (ADR 0028 already reads `node` and
  `edge` and drops them), and `MarkedSentences.Sentence` carries the sentence's pieces next to
  its marks. That's the one hook in `MorseAgent`: a field on `Sentence` and, in
  `AssistantTurn`, one call where marks are drawn when a sentence starts.
- **`Board`**, a protocol like `Drawing`: show a sentence's pieces, finish, clear. The rules
  that don't depend on drawing (a board appears with its first visible piece, at most one
  board an answer, a board and marks never in the same answer, leaves with the marks) live
  in a `BoardStage`, tested with a fake canvas as `MarkStage` is.
- **Renderers behind `BoardCanvas`**: the native one first (Core Animation layers in one
  borderless, click-through panel, the overlay's window rules); a web one could sit behind the
  same protocol later.
- **The prompt section**: version 2 above (`research/assistant/visuals/prompts.py`), with its
  worked example, in `AssistantPrompt`.
- **Checks**: pieces of the wrong kind for the board, edges to boxes never drawn, bars that
  aren't numbers and anything before the board are dropped and counted, like broken marks.
  Logs get counts only.

Nothing new leaves the Mac: the picture is built from the reply the brain already sends.

## How honest these numbers are

- **Two local models, no cloud brain.** The 4B and 8B are far weaker than the cloud models most
  people will pick; a strong brain will draw more often, interleave better and write better
  Mermaid and SVG. The ranking might change for SVG, which suffers most from weak spatial
  reasoning. A cloud run needs Savi's keys and wasn't done.
- **One sample per question,** at temperature 0.7. Differences of one or two questions are
  noise.
- **The grading is mine,** by eye, from the sheets. The lists are in the repo for anyone to
  disagree with.
- **The cloud timing is arithmetic,** not a measurement: the stand-in replays the answer's
  own text at a fixed speed.
- **The films use hand-written answers,** the same content for all three approaches, written
  to show each at its best. The measured outputs are in the sheets.
- **The 4B's version 2 board pictures were graded with rows of five boxes;** they now wrap at
  four, which fixes the two "text under 11 pt" flows.
- **The local models ran while other sessions used this Mac,** so their absolute times are
  rough; the gaps between approaches come from the same runs.

## Sources

Read on 2026-12-08. Numbers match the research notes this section was written from.

1. Vercel AI SDK, `streamUI`: https://ai-sdk.dev/docs/reference/ai-sdk-rsc/stream-ui
2. AI SDK RSC overview: https://ai-sdk.dev/docs/ai-sdk-rsc/overview
4. AI SDK UI, generative user interfaces: https://ai-sdk.dev/docs/ai-sdk-ui/generative-user-interfaces
5. AI SDK UI, tool usage (part states): https://ai-sdk.dev/docs/ai-sdk-ui/chatbot-tool-usage
6. vercel-labs/json-render: https://github.com/vercel-labs/json-render
7. Vercel, v0: https://vercel.com/blog/maximizing-outputs-with-v0-from-ui-generation-to-code-creation
9. VentureBeat on v0's rebuild: https://venturebeat.com/infrastructure/vercel-rebuilt-v0-to-tackle-the-90-problem-connecting-ai-generated-code-to
12. Anthropic, Claude builds visuals: https://claude.com/blog/claude-builds-visuals
13. The New Stack on Claude's visuals: https://thenewstack.io/anthropics-claude-interactive-visualizations/
15. Claude help, visuals: https://support.claude.com/en/articles/13979539-visuals-in-claude
16. OpenAI help, canvas: https://help.openai.com/en/articles/9930697-what-is-the-canvas-feature-in-chatgpt-and-how-do-i-use-it
18. OpenAI, MCP Apps in ChatGPT: https://developers.openai.com/apps-sdk/mcp-apps-in-chatgpt
20. OpenAI, math and science visuals: https://openai.com/index/new-ways-to-learn-math-and-science-in-chatgpt
22. MCP blog, MCP Apps: https://blog.modelcontextprotocol.io/posts/2026-01-26-mcp-apps/
23. SEP-1865: https://modelcontextprotocol.io/seps/1865-mcp-apps-interactive-user-interfaces-for-mcp
25. MCP ext-apps: https://github.com/modelcontextprotocol/ext-apps
26. Google, introducing A2UI: https://developers.googleblog.com/en/introducing-a2ui-an-open-project-for-agent-driven-interfaces/
27. google/A2UI: https://github.com/google/A2UI
28. Google, A2UI 1.0: https://developers.googleblog.com/en/a2ui-1-0-generative-ui
29. AG-UI docs: https://docs.ag-ui.com/
31. tldraw agent starter kit: https://tldraw.dev/starter-kits/agent
32. tldraw licence: https://tldraw.dev/community/license
35. Excalidraw text-to-diagram: https://medium.com/@venn5708/excalidraw-open-sources-its-text-to-diagram-feature-3810169df601
36. mermaid-to-excalidraw API: https://docs.excalidraw.com/docs/@excalidraw/mermaid-to-excalidraw/api
40. Google on Khan Academy: https://blog.google/products-and-platforms/products/education/khan-academy-back-to-school/
42. Google, Learn Your Way: https://blog.google/outreach-initiatives/education/learn-your-way/
43. Google, guided learning: https://blog.google/outreach-initiatives/education/guided-learning/
46. NotebookLM video overviews: https://blog.google/technology/google-labs/notebooklm-video-overviews-studio-upgrades/
47. NotebookLM help: https://support.google.com/notebooklm/answer/16454555
48. TheoremExplainAgent: https://arxiv.org/html/2502.19400v2
51. Paper2Video: https://arxiv.org/html/2510.05096v2
52. manim-voiceover API: https://voiceover.manim.community/en/stable/api.html
54. MermaidSeqBench: https://arxiv.org/html/2511.14967v1
55. DIAGRAM-FAIL-BENCH: https://neurips.cc/virtual/2026/173008
56. VisEval: https://arxiv.org/html/2407.00981v2
58. NL4DV-LLM: https://arxiv.org/html/2408.13391v2
59. DracoGPT: https://arxiv.org/pdf/2408.06845
75. ElkSwift: https://swiftpackageregistry.com/lukilabs/elk-swift
76. swift-mermaid (dagre-swift): https://swiftpackageregistry.com/Australware/swift-mermaid

Clicky was read from its source on GitHub (`CompanionManager.swift`, `OverlayWindow.swift`,
`ElementLocationDetector.swift`, README) on 2026-12-08. Mermaid's size is measured from the npm
package `mermaid@12.4.1` (sha256 of the tarball in `research/assistant/visuals/fetch.sh`).
