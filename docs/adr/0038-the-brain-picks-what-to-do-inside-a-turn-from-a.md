---
status: superseded
superseded-by: [0055]
date: 2026-12-09
deciders: [Savi]
area: [pipeline, performance, privacy]
supersedes: []
extends: [0023, 0036, 0037]
related: [0016, 0025, 0026, 0028, 0032, 0035, 0039]
code: [Packages/MorseKit/Sources/MorseModels/Capability.swift, Packages/MorseKit/Sources/MorseAgent/Capabilities/, Packages/MorseKit/Sources/MorseModels/Assistant.swift, Packages/MorseKit/Sources/MorseAgent/, Packages/MorseKit/Sources/MorseOverlay/MarkParser.swift, Packages/MorseKit/Sources/MorseOverlay/Visual.swift, docs/research/assistant-capabilities.md, research/assistant/capabilities/]
note: "Savi accepted on 2026-12-09, all three calls as recommended: the brain decides (show by tags, do by tools, a registry); actions only for brains that pass the must-not-act evals, so cloud only for now; sending, buying, deleting or typing into another app asks first, opening an app, a timer and a search don't. The cloud must-not-act run (bench_cloud.py) is still pending on his keys. Stage 1 built: marks, the board and the canvas are modules (`MorseAgent/Capabilities/`) behind `Capability` (`MorseModels/Capability.swift`); the prompt and the parser come from them, checked byte for byte against the prompts and 345 recorded replies from before (`evals/assistant/`)."
---

# 38. The brain picks what to do inside a turn, from a registry of capabilities; show by inline tags, do by tool calls

**Context.** The assistant can talk, point (marks, ADR 0028/0032), draw a board and, on cloud
brains, write a canvas page (ADR 0036). Actions are next: open an app, press a button, type
into the front app, search, add to the calendar. Today every capability is a paragraph in one
system prompt (1,048 tokens on Qwen's tokenizer, 1,350 with the canvas) and an inline tag that
one parser and one turn know by name. Gating is scattered (the canvas by `brain == .cloud` in
the app; marks by a sentence in the prompt). Adding the canvas touched six files. Savi asked
whether capabilities should be tools the brain picks, or whether a classifier should pick an
intent first. Whether a request is for the assistant at all stays with how it started (ADR
0037); this ADR is about what happens inside a turn.

The research ([`docs/research/assistant-capabilities.md`](../research/assistant-capabilities.md),
`research/assistant/capabilities/`) labelled 66 assistant requests (answer, point, board, act)
and ran them on this Mac:

- **Routers before the brain don't generalize.** Keyword rules, Apple's sentence embedding,
  Apple's on-device model and Qwen3.5-4B as a one-word router scored 62, 55, 49 and 63 of 66
  acceptable on the set they were written next to, and 21, 11, 6 and 12 of 30 on ADR 0036's
  questions, written by another session. They miss pictures the words don't name ("What
  happens when I type a web address and press enter?"). On those 30 the same 4B, choosing
  while it answered, drew for 16 of the 25 that wanted a picture; routed first, 7. A cloud
  router adds a whole first token (~800 ms, ADR 0035) before the answer can start.
- **A perfect router helps little, and caching does its one real job.** Given only the wanted
  section, the 4B got 60 of 66 acceptable against 56 with every section (the 8B 62 against
  59). Its first token fell from 1,684 to 678 ms, but only with nothing cached: with the system
  prompt cached, the 4B's first token is ~50 ms at any prompt length (311 → 1,500 ms cold).
- **Tool calls can't line up with speech.** After a tool call the reply stops until a result
  comes back (Anthropic, OpenAI) and Qwen3.5's template forbids text after a call, so a board
  built sentence by sentence would be one request per piece. The 4B made all 74 of its calls
  before saying anything; the 8B spoke first in 10 of 29. Ten tools cost 959 tokens in
  Qwen3.5's template: the same as the tag sections they'd replace.
- **Tool calls are what actions need**: typed arguments code can check, a result the brain
  can read, a place for code to ask first. Anthropic and OpenAI have them; local Qwen through
  `mlx_lm.server`, LM Studio and Ollama.
- **Small local brains act unasked in either channel.** With tools the 4B called one unasked
  10 times in 66 and 13 in 30 (mostly web searches for plain facts, but also typing and
  clicking); with action tags the 8B did 5 times, copying the prompt's own examples ("type
  I'll be ten minutes late" for a joke).
- **A prior agent project of Savi's reached the same shape in production:** a prompt built
  from ordered sections, answer length taught in the prompt rather than routed, visuals from
  a catalog that also generates their prompt section and checks their input, and asking
  first declared per tool and enforced in one place (details in the research, no code or
  text copied).
- **Everyone else lets the model choose** and controls what it chooses from by phase or by
  search (LiveKit toolsets and handoffs, Pipecat Flows nodes, OpenAI `allowed_tools`,
  Anthropic tool search and Skills). Only pre-LLM assistants (Alexa skills) classified first.

**Decision.** (Proposed; Savi decides the calls below.)

1. **The brain decides what a turn does, from what's available.** Code never guesses meaning
   inside a turn. It decides availability from facts it knows: how the turn started, whether
   there's a screen, which brain and whether its adapter calls tools, the user's settings,
   and whether the front app allows looking (ADR 0016, 0025).
2. **Show by inline tags; do by tool calls.**
   - *Show* capabilities change nothing and must land on the sentence they go with: marks,
     board, canvas, and later ones like them. They stay tags in the spoken stream (ADR 0023,
     0028, 0036), work on every brain and cost nothing before the first word.
   - *Do* capabilities change something or need a result: open, press, type, calendar,
     reminders, search, send. They are native tool calls. Arguments are typed and checked in
     code. Code, never the prompt, decides what needs the user's yes: a closed list (sends,
     buys, deletes, types into or presses something in another app). The brain is asked for
     a short sentence before it calls; when it gives none, Morse says a fixed line itself.
     A brain gets a Do capability only after it passes that capability's "must not act"
     evals. Each new one gets its own ADR (it acts on the Mac, and may send something off it).
3. **A capability registry.** One `Capability` per feature, supplying its id, channel (a tag
   grammar or a tool schema), prompt section, availability check, the stage that plays or runs
   it, and eval cases. The turn asks the registry what's available, builds the prompt from
   those sections in a fixed order (always-on first, so prompt caches reuse the prefix), passes
   their tools, and hands each parsed tag or call to its stage. Show capabilities stay
   exclusive per answer (today's "first of a board, marks or a page wins"), as a registry rule.
   A show capability's grammar generates its prompt section and its parser's tag names, held
   together by a test. A Do capability declares traits (changes something, must ask,
   undoable), enforced in one place before it runs; a declined action is final for the turn,
   a done one isn't redone, and success is spoken only after the change is made.
4. **The brain's seam becomes events.** `Assistant.answer` streams `.text` and
   `.toolCall(name, arguments)`, as ADR 0023 first planned. A brain whose adapter has no tool
   calling gets no Do capabilities.
5. **Cache, don't route, for speed.** Sections go in a fixed order, always-on first, so
   provider and local prefix caches hit; the Anthropic adapter asks for caching
   (`cache_control`).
6. **No router now.** Revisit only when always-on sections pass about 2,000 tokens on a local
   brain or tools pass about 20. Then sections and tools are found by search the brain asks
   for (as Anthropic's tool search and LiveKit's tool search toolsets do): never removed from a
   turn because a classifier guessed.

**How a capability is added later.** It supplies the `Capability` parts above; its tag names or
tool schema register with the parser; it adds eval cases to `research/assistant/capabilities/`
(requests it should handle, requests it must not, and for a Do capability at least one "must
not act"); it gets unit tests with a fake stage; and `bench_brain.py` shows whether its section
crowds out the others. It needs an ADR when it acts on the Mac, sends anything off it, or needs
a permission.

**Migration.** (0) Prompt caching on the Anthropic adapter, independent. (1) Wrap marks, board
and canvas as capabilities; prompt sections and availability move out of `AssistantPrompt` and
the app, with no change to what the brain sees when all apply; after the canvas sessions land.
(2) One parser driven by registered grammars; `MarkedSentences.Sentence` carries capability
tags instead of a field per kind. (3) Brain events with tool calls in each adapter. (4) The
first Do capability, "open an app", behind its own ADR, with the per-brain eval gate; the
cloud run (`bench_cloud.py`, about $1.15 on Savi's keys) first. (5) Search, typing, calendar,
each its own module.

No new network call, permission or dependency. Tool definitions sent to a cloud brain are new
text in the request the user already chose (ADR 0026); they hold no user data. Logs keep
counts per capability, never words.

**Calls for Savi:**

1. **The shape.**
   - Brain decides; show by tags, do by tools; a registry. *(recommended)*
   - A router first, then a per-intent prompt and toolset.
   - Everything as tools, marks and board included.
2. **Which brains get actions.**
   - Each brain only after it passes the action's "must not act" evals: today that means
     cloud brains only, pending the cloud run. *(recommended)*
   - Every brain that calls tools, relying on confirmation alone.
3. **What asks first.**
   - Anything that sends, buys, deletes or types into another app asks; opening an app, a
     timer, a search don't. *(recommended)*
   - Every action asks.

**Consequences.** A new capability is one module, not edits in six shared files; the prompt
carries only what applies and keeps a stable prefix for caches. Speech-synced drawing keeps
working on every brain. Actions get typed, checkable calls and a confirmation rule in code.
It costs a refactor of `AssistantTurn` and the parser (stages 1–3) before the first action,
and two ways for a capability to reach Morse instead of one. Small local brains still
under-use show capabilities (the 4B pointed in 5 of 14) whichever way they're offered, and
may not get actions for a while; that's a model problem this doesn't solve. Revisit if the
always-on prompt passes ~2,000 tokens, tools pass ~20, or the cloud run shows cloud brains
acting unasked.
