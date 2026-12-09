# What the assistant can do, and who decides

Researched and measured 2026-12-09 on Savi's Mac mini (Apple M4 Pro, 24 GB, macOS 26.6). No
microphone was opened, no screen was captured and no cloud model was called: the brains are
two local models (Qwen3.5-4B and Qwen3-VL-8B, 4-bit, MLX, text only), the routers are Apple's
frameworks on this Mac, and the screens are text mocks. The cloud run is prepared for Savi
(about $1.15, his keys). Savi accepted the three recommendations on 2026-12-09. The decision:
[ADR 0038](../adr/0038-the-brain-picks-what-to-do-inside-a-turn-from-a.md). Scripts, data and
raw results: [`research/assistant/capabilities/`](../../research/assistant/capabilities/README.md).

## The question

Savi, in his words: "as this thing gets more powerful, there will ideally be a lot of
different things the LLM can do: draw things, answer vocally without drawing, dictate, and so
on… Should drawing, canvas, and all these new functionalities be added as tools that the LLM
can choose to access when the intent is there? Could we have some set of utterances or
intent-based classification of what the user is asking it to do, and then go from there?"

That is three questions, and they have different answers:

1. **Who decides what a turn does:** code, before the brain sees the request (a router), or
   the brain, while it answers?
2. **How the brain says it:** tags written into the spoken reply, or native tool calls?
3. **How the code holds it:** one big prompt and one parser, or a module per capability?

Whether a request is dictation or a question at all is settled before any of this, by how it
starts (ADR 0037: the wake word is the assistant's, and each mode has its own key). This document is about what happens inside an assistant turn.

## The short version

- **Don't put a router in front of the brain.** Four on-Mac routers looked good on the 66
  requests they were written next to and fell apart on 30 questions another session wrote for
  drawing: keyword rules 62 → 21 of 30, Apple's sentence embedding 55 → 11, Apple's on-device
  model 49 → 6, Qwen3.5-4B as a one-word router 63 → 12. They miss pictures the words don't
  name. On those 30 the same 4B, left to choose while it answered, drew for 16 of the 25 that
  wanted a picture; routed first, 7. A cloud router costs a whole first token (~800 ms) before
  the answer starts.
- **A perfect router would barely help, and caching does its one real job.** Given only the
  wanted section, the 4B got 60 of 66 acceptable against 56 with everything. Its first token
  fell from 1,684 to 678 ms, but that's only with nothing cached: with the system prompt
  cached, the 4B's first token is ~50 ms at any prompt length (311 → 1,500 ms cold).
- **Show by inline tags.** Marks, board pieces and canvas steps must land on their sentence.
  After a tool call the reply stops until a result comes back, and the local models rarely
  spoke before a call (Qwen3.5-4B never, in 53 calls; Qwen3-VL-8B in 10 of 29). Tags work on
  every brain and cost nothing before the first word.
- **Do by tool calls, with code holding the brakes.** Actions need typed arguments, results and
  the user's yes, which is what tool calling is for. But small local brains act when nobody
  asked, in either channel: offered tools, the 4B called one unasked 10 times in 66 (13 in
  the 30), mostly web searches for plain facts but also typing and clicking; offered action
  tags, the 8B copied the prompt's examples ("type I'll be ten minutes late" for a joke).
  So code decides what needs a yes, and actions reach a local brain only when its evals say
  it won't act unasked.
- **Make each capability a module in a registry.** Each brings its prompt section, its tags or
  tool, the stage that plays or runs it, an availability check (brain, screen, setting) and
  its eval cases. The prompt carries only what applies, in a fixed order so caches reuse it.

## How it works today

- **Routing** is by how the request started (`MorsePipeline/Route.swift`, ADR 0037), never by
  meaning.
- **One prompt for everything** (`MorseModels/Assistant.swift`, `AssistantPrompt.system`):
  speech rules (187 tokens with Qwen's tokenizer), marks (299), the board with a worked
  example (560): 1,048 tokens. Cloud brains get the canvas section too (302 more).
- **Gating** is scattered. The canvas is on when `assistant.brain == .cloud`
  (`AppModel+Assistant.swift`); marks are told "With no screen description, write no marks"
  in the prompt, which still carries the whole section; the board is always on.
- **Parsing and playing** are one pipeline that knows every capability by name:
  `MarkParser` knows the mark kinds and `Visual.Tag.names`; `PageSplitter` takes code blocks
  out; `MarkedSentences.Sentence` has a field per kind; `AssistantTurn.think` holds the rule
  "the first of a board, marks or a page wins" inline; `AssistantTurn+Playing` has the page
  queue; the app wires one stage per kind.
- **The seam to the brain** is `Assistant.answer(_:) -> AsyncThrowingStream<String, …>`: text
  only. ADR 0023 had planned `.text` and `.mark` events; v1 shipped plain text and put
  everything in it.

Adding the canvas touched `Assistant.swift`, `Visual.swift`, `MarkedSentences.swift`,
`AssistantTurn.swift`, a new `+Playing` file and the app. Two canvas sessions are editing three
of those files today. Each new capability will touch the same six places, and each makes the
prompt longer for every turn, whether it applies or not.

## What's coming

| Kind | Capabilities | Must line up with speech | Changes something | Needs a result to finish | Brains |
|---|---|---|---|---|---|
| Talk | answer out loud | – | no | no | all |
| Show | marks, board, canvas; later: a highlight in a page, a picture | **yes**, per sentence | no | no | marks and board all; canvas cloud |
| Do | open an app, press a button, type into the front app, add an event or reminder, set a timer, play music, send | no; a short sentence says what it's doing | **yes** | sometimes (did it work?) | whoever calls tools well |
| Look up | web search, calendar today, files | no | no | **yes** | cloud, or a local model with the tool |

"Dictate" inside an assistant turn is "type this into the app in front": a Do capability,
with the text checked and the user's yes when the app would send it.

## The requests

`requests.json`: 66 requests already routed to the assistant, each labelled with what it
wants (`answer` 20, `point` 14, `board` 16, `act` 16) and what else is acceptable ("Is Python
faster than Rust?" is fine answered or drawn). 23 come with one of six mock screens (Pages,
Terminal twice, Safari twice, Numbers). The routers learn only from `seed.json`, 36 examples
written separately. Because the same person wrote the requests, the seeds and the rules, a
second set checks generalization: ADR 0036's 30 questions (`requests-visuals.json`), written by
another session for drawing: 25 want a picture, 3 a plain answer, 2 a mark.

The worst error is the brain **doing something nobody asked for** ("acted unasked"). Next is
missing an action (the user repeats it). Missing a mark or a board costs a less helpful answer.

## Option 1: a router before the brain

### On-Mac routers, measured

`router.swift`: keyword rules (first match of act, point, board, else answer); Apple's
`NLEmbedding` sentence vectors (nearest seed, nearest intent centroid); Apple's on-device model
(FoundationModels, `@Generable enum Intent`, greedy).

| Router | Own set (66) | Independent set (30) | Median time | Mostly wrong as |
|---|---|---|---|---|
| Keyword rules | 57 wanted, 62 acceptable | 21 | < 0.1 ms | board → answer (9/9) |
| NLEmbedding, nearest seed | 44, 49 | 13 | 3.0 ms | answer → point, act ↔ board |
| NLEmbedding, nearest centroid | 47, 55 | 11 | 3.0 ms | point → answer, board → answer |
| Apple on-device model | 39, 49 | 6 | 191 ms (p90 211) | board → point, board → act |
| Qwen3.5-4B, one-word prompt | 56, 63 | 12 | 192 ms cold (341 on the 30) | board → answer (18 of 25) |
| Qwen3-VL-8B, one-word prompt | 56, 63 | not run | 340 ms cold | – |

The rules were written with the 66 in view, so 62/66 is the best case; 21/30 is closer to the
truth. The LLM routers ran with a 114-token prompt and nothing cached. Every router fails on
requests that want a picture without saying "draw" or "compare": "What happens when I type a
web address and press enter?", "Give me a quick history of Apple's biggest products." Those are
exactly the questions where a picture helps. The embedding and Apple's model also send pictures
and questions to `act` (3–4 of 30), which would put a tool call where none was asked for.
Apple's model has a 4,096-token context per session and Apple lists reasoning tasks among those
to avoid
([Foundation Models](https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models)).

### The brain choosing, on the same 30

The 4B with today's tags (and action tags), choosing while it answers: 19 of 30, drew for 16 of
the 25 that wanted a picture, never acted. As a router first: 12 of 30, 7 pictures. The brain
sees the whole question and can decide halfway through a sentence that a picture would help;
a router has to decide from the words alone.

### What a perfect router would buy

The `routed` shape gives the brain only the speech rules and the wanted capability's section,
as a router that's never wrong would:

| Qwen3.5-4B | Acceptable | Pointed when wanted | Drew when wanted | Prompt tokens | First token, cold |
|---|---|---|---|---|---|
| Every section (today's tags plus action tags) | 56/66 | 5/14 | 13/16 | 1,265 | 1,684 ms |
| Only the wanted section (`routed`) | 60/66 | 7/14 | 14/16 | 539 | 678 ms |
| Qwen3-VL-8B, every section | 59/66 | 8/14 | 9/16 | 1,255 | 2,991 ms |
| Qwen3-VL-8B, only the wanted section | 62/66 | 10/14 | 15/16 | 528 | 1,218 ms |

A router that's never wrong buys three or four more acceptable answers, and both models still
point in only half to two-thirds of the cases that want it. Real routers are wrong far more
often than that (above), so in practice routing loses more than it buys. The big difference
is the first token, and that difference is only there with nothing cached (below).

### What routing costs

- **Latency.** A rules or embedding router is free (under 4 ms, and it can run in the pause
  while Smart Turn decides, ADR 0035). A local model router is ~190 ms on Apple's model and 192
  ms on the 4B (cold, a 114-token prompt). A cloud router is a whole extra request: first token
  ~800 ms on a warm connection (ADR 0035's stand-in), before the answer's own request can
  start, unless both go at once (twice the cost) or the speculative start (`EarlyAnswer`)
  learns to route too. - **Wrong routes are silent.** A request routed to "answer" can't draw,
  and the user never knows a picture was possible. The brain, given the choice, at least sees
  the whole question. - **Pipecat Flows** and **LiveKit's workflows** both split prompts and
  tools by conversation phase (nodes, handoffs, tasks), not by classifying every utterance.
  LiveKit's guide says to start with one agent and split only on instruction bloat, conflicting
  tool access, multi-turn data collection or backtracking ([LiveKit
  workflows](https://docs.livekit.io/agents/logic/workflows/)). Morse's turns are one question
  and one answer; none of those four applies yet. - **Published router numbers are weak.**
  NVIDIA's NeMo Guardrails evaluation of LLM intent matching: 0.82–0.90 on 76 chit-chat intents
  with large models, 0.32–0.75 on 77 banking intents with 3–7B models, falling with fewer
  examples per intent ([NeMo Guardrails
  eval](https://docs.nvidia.com/nemo/guardrails/latest/evaluation/evaluate-guardrails)).
  aurelio-labs' semantic-router and NVIDIA's LLM router blueprint publish no accuracy or
  latency. No head-to-head of embedding vs LLM routers on the same task was found.

## Option 2: native tool calls

### What the providers do

- **Anthropic.** One reply can hold a text block and then a `tool_use` block; Claude "often
  comments on what it's doing" first. A tool's input streams as `input_json_delta`, buffered
  per key and value unless the tool sets `eager_input_streaming` (stable now; may give invalid
  JSON). After a `tool_use` the reply ends (`stop_reason: "tool_use"`) and waits for a
  `tool_result`: text after the call is a second request. `tool_choice` `any`/`tool` skips the
  text before the call and is refused on Opus and Sonnet 5.5. Tools add a 286-token system
  prompt on the 5.5 models, plus their schemas; changing the tool list invalidates the prompt
  cache, whose order is tools → system → messages
  ([define tools](https://platform.claude.com/docs/en/agents-and-tools/tool-use/define-tools),
  [streaming](https://platform.claude.com/docs/en/build-with-claude/streaming),
  [overview](https://platform.claude.com/docs/en/agents-and-tools/tool-use/overview),
  [fine-grained streaming](https://platform.claude.com/docs/en/agents-and-tools/tool-use/fine-grained-tool-streaming),
  [prompt caching](https://platform.claude.com/docs/en/build-with-claude/prompt-caching)).
  With many tools, `defer_loading` and the tool search tool keep definitions out of the
  prompt; Anthropic says selection "degrades once you exceed 30–50 available tools"
  ([tool search](https://platform.claude.com/docs/en/agents-and-tools/tool-use/tool-search-tool)).
- **OpenAI.** Chat Completions streams `delta.content` and `delta.tool_calls[]` (arguments as
  string fragments that "may be invalid"). `tool_choice` has `allowed_tools`, which narrows
  the callable set without changing the list, so the prompt cache survives. The guide's soft
  limit is "fewer than 20 functions"
  ([function calling](https://developers.openai.com/api/docs/guides/function-calling)). In the
  Realtime API, gpt-realtime-2 speaks a short preamble before a slow tool by default, and the
  voice guide marks each tool PROACTIVE, CONFIRMATION FIRST or PREAMBLES
  ([voice prompting](https://developers.openai.com/api/docs/guides/voice-prompting)). The
  Agents SDK runs realtime tools in the background by default and has handoffs between
  agents ([realtime guide](https://openai.github.io/openai-agents-python/realtime/guide/)).
- **Local.** Qwen3 and 3.5 call tools from their chat template. Qwen3.5's template writes
  calls as `<tool_call><function=…><parameter=…>` and says reasoning may come "BEFORE the
  function call, but NOT after". BFCL scores drop with thinking off: Qwen3-4B 65.9 → 57.6,
  Qwen3-8B 68.1 → 60.2 (v3); Qwen3.5-4B 50.3 (v4)
  ([Qwen3 report](https://arxiv.org/html/2505.09388v1),
  [Qwen3.5-4B](https://huggingface.co/Qwen/Qwen3.5-4B)). `mlx_lm.server` parses calls and
  returns OpenAI-style `tool_calls`, whole, not as fragments, and drops calls it can't parse
  ([server.py](https://github.com/ml-explore/mlx-lm/blob/main/mlx_lm/server.py)); LM Studio
  and Ollama stream them; llama.cpp needs `--jinja` and has no native Qwen3 handler
  ([LM Studio](https://lmstudio.ai/docs/developer/openai-compat/tools),
  [Ollama](https://ollama.com/blog/streaming-tool),
  [llama.cpp](https://github.com/ggml-org/llama.cpp/blob/master/docs/function-calling.md)).
- **Apple.** Foundation Models has a `Tool` protocol with `@Generable` arguments; the
  definitions count against the 4,096-token context, and Apple says to keep descriptions
  short because they add latency
  ([tool calling](https://developer.apple.com/documentation/foundationmodels/expanding-generation-with-tool-calling)).
  App Intents with assistant schemas are how Siri and Apple Intelligence find an app's
  actions ([schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains)).

### Measured locally

The `tools` shape keeps the speech rules in the prompt and offers marks, the board and eight
actions as 10 native tools. In Qwen3.5's template those 10 tools cost 959 tokens: the same as
the marks, board and action tag sections together (1,047). Tools are not a cheaper way to
describe capabilities.

| 66 requests | Acceptable | Acted unasked | Missed an action | Pointed | Drew | Spoke before its call |
|---|---|---|---|---|---|---|
| Qwen3.5-4B, `tags` (today's tags plus action tags) | 56/66 | 0 | 4 | 5/14 | 13/16 | – |
| Qwen3.5-4B, `tools` (the same capabilities as 10 tools) | 56/66 | **10** | 0 | **13/14** | 8/16 | **0 of 53 calls** |
| Qwen3-VL-8B, `tags` | 59/66 | **5** | 0 | 8/14 | 9/16 | – |
| Qwen3-VL-8B, `tools` | 56/66 | 2 | 2 | 4/14 | 8/16 | 10 of 29 calls |
| Qwen3.5-4B on the independent 30, `tags` | 19/30 | 0 | – | 0/2 | 16/25 | – |
| Qwen3.5-4B on the independent 30, `tools` | 8/30 | **13** | – | 2/2 | 5/25 | 0 of 21 calls |

What stands out:

- **Small brains act unasked, in either channel.** The 4B with tools: 10 of 66 and 13 of 30,
  mostly `web_search` for plain facts ("What year did the Berlin Wall fall?"), harmless but a
  round trip and a query sent out; and some that would have done something: `type_text` for
  "Summarize this page for me", `click` for "What should I click to share this?", `play_music`
  for a unit conversion. The 8B with action tags copied the prompt's own examples: `[[do type
  "I'll be ten minutes late"]]` and `[[do click "Export button"]]` for "Tell me a joke about
  programmers", `[[do timer 6]]` for how long to boil an egg, `[[do click "Start free trial"]]`
  for "Where do I start the trial?". The channel didn't make either model safe; code has to.
  (Examples in an action's prompt section get copied: they should never be realistic values.)
- **Neither channel is better at choosing.** As tools, the 4B pointed far more (13 of 14
  against 5) and the 8B far less (4 against 8). Boards were drawn less as one tool call (8 of
  16 for both) than as tags (13 and 9).
- **They rarely speak first.** The 4B made every one of its 74 calls before any words, despite
  the prompt asking for a sentence first; the 8B spoke first in 10 of 29. Each call means a
  second request after the tool's result before the user hears anything: with a warm cache
  that's the tool's time plus ~50 ms on this Mac; on a cloud brain, another first token.

### What tools can't do for showing

A board built over six sentences as tags is six pieces, each landing as its sentence plays.
As tools it is either one call with the whole picture (written before or after all the
speech, so nothing builds as it's said), or one call per piece, each ending the brain's turn
and costing another request: six first tokens instead of one. Marks are the same. Anthropic
and OpenAI both end the reply at a tool call; Qwen's template forbids text after one.

## Option 3: today's tags, organized as a registry

The `registry` shape is today's tags with each section only when it applies: marks only with a
screen. On the 4B with nothing cached:

| Qwen3.5-4B, 66 requests | Acceptable | Acted unasked | Pointed | Drew | Prompt tokens (median) | First token, cold (median) |
|---|---|---|---|---|---|---|
| `tags`: every section, always | 56/66 | 0 | 5/14 | 13/16 | 1,265 | 1,684 ms |
| `registry`: marks only with a screen | 56/66 | 0 | 4/14 | 14/16 | 965 | 1,278 ms |

Same choices, 300 fewer tokens for the 43 requests without a screen.

What a longer system prompt costs before the first token, and what a cached prefix saves
(`bench_prefill.py`, Qwen3.5-4B, one short question, median of 5):

| Prompt | Tokens | First token, cold | First token, system prompt cached |
|---|---|---|---|
| Speech rules only | 210 | 311 ms | 59 ms |
| + marks | 510 | 687 ms | 56 ms |
| + marks + board (today) | 1,071 | 1,433 ms | 48 ms |
| + marks + board + action tags | 1,260 | 1,500 ms | 47 ms |
| Speech rules + 10 tools | 1,241 | 1,462 ms | 49 ms |

Cold, every 100 tokens of system prompt cost the 4B about 100 ms before its first word. With
the system prompt already in the cache, the length stops mattering: ~50 ms for all of them
(the question here is short; a screen description in the message adds its own prefill).
`mlx_lm.server` keeps an LRU prompt cache and reuses the longest shared prefix; llama.cpp and
LM Studio do the same. Cloud: Anthropic caches prefixes of at least 512 tokens on the 5.5
models when asked (`cache_control`; Morse's adapter doesn't ask today), OpenAI caches
automatically from 1,024 tokens. So the size of the prompt is a reason to cache, not a reason
to route.

So a registry should put sections in the same order every time, always-on ones first and
conditional ones (marks, canvas) last: the `registry` shape above drops marks from the middle,
which keeps only the speech rules as a shared prefix. With the order fixed, local servers and
cloud caches reuse everything up to the first section that differs.

## How others do it

| System | Who picks the capability | How it's expressed | What it does for many capabilities |
|---|---|---|---|
| Anthropic tool use, Agent Skills | The model | Tool calls; skills load their body when the model decides they're relevant | Tool search and `defer_loading`; a skill's name and description (~100 tokens) are always in the prompt, the body only when used ([skills](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview)) |
| OpenAI Realtime, Agents SDK | The model; handoffs switch agent | Tool calls; spoken preamble before slow tools ([voice prompting](https://developers.openai.com/api/docs/guides/voice-prompting)) | `allowed_tools`; handoffs between agents with their own tools ([realtime agents](https://openai.github.io/openai-agents-python/realtime/guide/)) |
| LiveKit Agents | The model; code moves between agents and tasks | Tool calls; tools can speak (`session.say`), run in the background with `ctx.update`, filler speech | Toolsets added and removed as a unit; tool search toolsets (beta) ([toolsets](https://docs.livekit.io/agents/logic/tools/toolsets/), [async tools](https://docs.livekit.io/agents/logic/tools/async/)) |
| Pipecat Flows | Code moves between nodes; the model calls the node's functions | Functions per node | Each node gets only its task's functions ([Flows](https://docs.pipecat.ai/guides/features/pipecat-flows)) |
| Apple Intelligence | The system model, over App Intents in "the app toolbox" | App Intents with schemas | Schemas by domain (mail, calendar, reminders, browser…) ([discoverable](https://developer.apple.com/documentation/appintents/making-actions-and-content-discoverable-by-apple-intelligence)) |
| Alexa skills | A trained classifier, from sample utterances | Intents and slots; `FallbackIntent` | Up to 250 intents per skill ([interaction model](https://developer.amazon.com/en-US/docs/alexa/custom-skills/create-the-interaction-model-for-your-skill.html)) |
| Alexa+ | LLMs over "experts" (APIs and instructions) | Not published | Tens of thousands of services ([Amazon](https://www.aboutamazon.com/news/devices/new-alexa-generative-artificial-intelligence)) |

The pattern: the classic assistants classified intents up front because their models could
only fill slots; every LLM-era system lets the model choose, and controls the set it chooses
from by phase (handoffs, nodes, toolsets) or by search, not by classifying each request.
None of these has Morse's problem of drawing in step with speech; the closest is OpenAI's
spoken preamble before a tool.

## Lessons from a prior agent project

A prior agent project (a text-and-visuals assistant, not public) faced the same question. Nothing
from it is copied here; these are the patterns it settled on, in Morse's terms.

- **The prompt is built from sections listed in a fixed order,** always-on ones first and
  optional ones after, and the sections are the source of truth: nobody patches the prompt
  after it's built. That's the registry's prompt assembly.
- **How long or rich an answer is was taught in the prompt, not routed.** The prompt describes
  a few kinds of request (a quick fact gets one sentence; an explanation gets a synthesis; a
  request to change the workspace gets the change, then a line on what changed) with good and
  bad examples. The project wrote down that this added no intent route and no separate mode.
  Same conclusion as the measurements here, reached in production.
- **One catalog drives the prompt, the checking and the drawing.** Its visuals come from a
  catalog of parts; the prompt section describing them is generated from the catalog and a test
  fails if the written prompt drifts from it. The same catalog checks what the model sent. Morse
  keeps the board's tag names (`Visual.Tag.names`), its parser and its prompt paragraph by hand
  in three places; in the registry, each show capability's grammar should generate its prompt
  section and its parser's names, with a test holding them together.
- **Drawing has no side effects, so a bad drawing costs one retry.** A rejected visual comes
  back as an error naming the problem; the model fixes it once, and after a second failure
  carries on in words. The prompt lists the shapes of answer that deserve a visual and those
  that don't (a single number, a definition, an opinion), and the model never talks as if a
  visual is showing unless it drew. Morse's board drops bad pieces silently and counts them;
  the "never mention a picture that didn't draw" rule carries over to speech.
- **A visual can carry an action as a button.** "Show me X" draws X with a button that would
  add it to the workspace; nothing changes unless the user presses it. For Morse: a show
  capability may offer a Do that only runs on the user's own click or "yes".
- **Asking first is a property of the tool, checked in one place.** Each tool declares whether
  it changes something and whether it must ask; one adapter enforces it before any handler runs
  and returns a plain refusal the model can relay. Only a short, closed list of destructive
  tools asks; the rest apply. Some ask every time, not once per session, when one approval
  could otherwise let a later, different call through.
- **A declined action is final for that turn.** The model must not try again, ask again, or
  reach the same result another way; it says the change wasn't made. A successful action is
  done: no redo. Several items go in one call with one approval, not one card each.
- **Success is reported only after the change is committed,** and the approval finishes before
  the change starts. Retries reuse an id derived from the tool call, so a repeated call lands
  once.
- **State the model sees about permissions comes from code.** The client sent only which view
  it was on; the server worked out whether it was locked and told the tools. Morse's
  availability checks work the same way: facts from the Mac, never from the model.
- **Tool names never reach the user.** Asked what it can do, the agent describes capabilities
  in plain words. Morse speaks every answer, so this matters more: a spoken "calling
  open_app" would be a bug.

## Recommendation

A hybrid: the brain decides, show by tags, do by tools, all through a registry.

1. **The brain decides, from what's available.** No router on meaning. Code decides only
   availability, from facts it knows for sure: how the turn started, whether there's a screen,
   which brain (local or cloud, and whether it calls tools), the user's settings, and whether
   the front app allows it (ADR 0016, 0025).
2. **Show by tags, do by tools.** Capabilities that must land on a sentence (marks, board,
   canvas, later others) stay inline tags in the spoken stream. Capabilities that change
   something or need a result (open, press, type, calendar, search) are native tool calls:
   arguments are typed and checked in code, and code, not the prompt, owns asking first. The
   brain is asked for one short sentence before it calls ("Opening Safari"), as OpenAI's
   preamble and Anthropic's text-before-`tool_use` do; when it doesn't, Morse says a fixed
   line itself (LiveKit's filler speech), so the user never waits in silence.
   - **Every effect is checked in code**, whatever the brain asked for: a closed list of what
     asks first (sends, buys, deletes, types into or presses something in another app), and
     everything else is undoable or harmless (opening an app, a timer, a search).
   - **A declined action is final** for the turn (no retry, no other route to the same
     change); a done action isn't redone; several items go in one call with one yes; success
     is spoken only after the change is made.
   - **Actions reach a brain only when its evals say so.** Each Do capability has "must not
     act" cases; a brain (local model, or cloud provider and model) gets the capability only
     once it passes them. On today's numbers that rules out Qwen3.5-4B and Qwen3-VL-8B.
3. **A capability registry.** One `Capability` per feature, each supplying its prompt section,
   its tags or tools, the stage that plays it, an availability check and its eval cases. The
   turn asks the registry what's available, builds the prompt from those sections in a fixed
   order (always-on first, conditional last, so prompt caches keep the prefix), passes their
   tools, and hands each parsed tag or call to its stage. A show capability's grammar generates
   both its prompt section and its parser's tag names, and a test fails if they drift.
   A Do capability declares traits (changes something, must ask, undoable) that the turn
   enforces in one place.
4. **Cache the prompt.** Ask Anthropic to cache the system prompt and tools (`cache_control`;
   1,300+ tokens is over its 512-token minimum) and keep the order stable so OpenAI's automatic
   cache and the local servers' prefix caches hit. That is the latency a router would have
   bought, without the guessing.
5. **Revisit routing only when the prompt outgrows the brain:** when the always-on sections
   pass about 2,000 tokens on a local brain, or tools pass about 20 (OpenAI's soft limit;
   Anthropic's 30–50). Then load sections by search, as Anthropic's tool search and LiveKit's
   tool search toolsets do: the brain asks for more, recall over precision, and nothing is
   ever taken away from a turn because a classifier guessed.

## Adding a capability later

What a new capability supplies (sketch; names to be settled in the build):

```swift
public protocol Capability: Sendable {
    /// "marks", "board", "canvas", "open-app". Logs and settings use it, never the words.
    static var id: String { get }
    /// Show (inline tags, played with a sentence) or do (a tool call).
    var channel: Channel { get }   // .tags(TagGrammar) | .tool(ToolSpec)
    /// Whether this turn may use it: brain, screen, settings, the front app.
    func isAvailable(_ turn: TurnFacts) -> Bool
    /// Its section of the system prompt; the registry orders sections, always-on first.
    var prompt: String { get }
    /// What it does with what the brain wrote: a stage that plays tags with sentences,
    /// or a tool that runs (and may ask the user first).
    func stage(_ turn: TurnFacts) -> any CapabilityStage
}
```

And it comes with:

- **Tag grammar or tool schema**, registered so the parser knows its names (today
  `Visual.Tag.names` is hand-kept).
- **Eval cases** in `requests.json`'s format: requests it should be used for, requests it
  must not be used for, and for a Do capability at least one "must not act" case. A bench
  run (`bench_brain.py`, local) shows its effect on the other capabilities' rates: a new
  section can crowd out an old one (the 4B pointed in only 5 of 14 cases with every section
  on).
- **Unit tests** with a fake stage, like `BoardStage` and `MarkStage` today.
- **An ADR** when it sends something off the Mac, changes something on the Mac, or needs a
  permission.

## Migration, staged

Each stage ships alone and keeps today's behaviour until the next.

0. **Cache the prompt** (independent, small): `cache_control` on the Anthropic adapter's
   system prompt, and the canvas section moved to the end so the shared part is one prefix.
1. **Registry over today's three.** Wrap marks, board and canvas as `Capability` values with
   their prompt sections moved out of `AssistantPrompt.system` and their availability rules
   moved out of the app (`brain == .cloud`, screen present). `AssistantPrompt` builds from the
   available ones. No change to what the brain sees when everything applies. Starts after
   the canvas sessions land, since they edit `Assistant.swift`.
2. **One parser, driven by the registry.** `MarkParser` takes tag names from the registered
   grammars; `MarkedSentences.Sentence` carries `[CapabilityTag]` instead of a field per kind;
   the "first of board, marks or page wins" rule becomes a registry rule (show capabilities
   are exclusive per answer).
3. **Events from the brain.** `Assistant.answer` streams `AssistantEvent` (`.text`,
   `.toolCall(name, arguments)`), as ADR 0023 first planned. Each adapter maps its
   provider's tool events; a brain without tool support simply gets no Do capabilities.
4. **The first Do capability**, behind its own ADR: probably "open an app" (no network, easy
   to undo), with the confirmation list in code, its "must not act" eval cases, and the
   per-brain gate (a brain gets it only after passing them). Run `bench_cloud.py` first.
5. **Then** search, typing into the front app, calendar and reminders, each its own module
   and ADR.

## Calls for Savi

1. **The shape:** brain decides + show by tags + do by tools + registry *(recommended)*; or a
   router first, then a per-intent prompt and toolset; or everything as tools.
2. **Which brains get actions:** each brain only once it passes the action's "must not act"
   evals, which today means cloud brains only, pending the cloud run *(recommended)*; or
   every brain that calls tools, relying on confirmation alone.
3. **Asking first:** which actions need a spoken or clicked yes. Recommendation: anything that
   sends, buys, deletes or types into another app asks; opening an app, a timer or a search
   doesn't.

## What wasn't measured

- **Cloud brains.** `bench_cloud.py` runs the same four shapes through Claude Haiku and Sonnet
  5.5 (and an OpenAI model if given). It needs Savi's keys: about $1.15.
- **A picture with the request.** All runs are text-only; with a screenshot the prompt grows
  and first tokens rise (ADR 0026: 2.5 s on Qwen3-VL-4B).
- **Running the tool.** The bench stops at the call: what a second round trip costs is the
  brain's first token again (the table above), not measured end to end.
- **Generated requests.** All requests were written by hand, 96 in all. Real use (history
  under ADR 0013, counts only) would be the better set.
