---
status: accepted
date: 2026-11-24
deciders: [Savi]
area: [text, pipeline]
code: [Packages/MorseKit/Sources/MorsePipeline/, Packages/MorseKit/Sources/MorseCore/Revision.swift, Packages/MorseKit/Sources/MorseCore/TextRules.swift, Packages/MorseKit/Sources/MorseCore/CodeRules.swift, Packages/MorseKit/Sources/MorseCore/SpokenRules.swift, Packages/MorseKit/Sources/MorseContext/Places.swift]
---

# 5. The text half of the pipeline is a short list of fixed stages

Date: 2026-11-24. Status: accepted.

**Context.** After the speech model writes what it heard, Morse changes the text in a few
ways: it spells the user's words their way (#19, #24, #41), fixes patterns no word list can
hold (`localhost:3000`, `API_KEY`, `@State`, #41), and can send it to a cleanup model (#10).
Each was added on its own, the patterns ran in every app (Notes too), and nothing recorded
what changed what. More is coming: spoken flags and numbers now, assistant commands later.
Models will get better and some of this will stop being needed, so the shape has to make
adding and removing a step cheap, and has to say who wins when two steps disagree.

**Decision.** After speech, text goes through these stages, in this order, in
`Pipeline.run`:

1. **Spelling** from the word sources: starter list, then the project's names, then the
   user's words and learned fixes (later sources win).
2. **Rules**: small deterministic fixes in code, like `dash dash release` → `--release`.
3. **Cleanup** by the user's model, only in Clean mode.
4. Later, **intents and commands** ("send it", "undo that"), when the assistant stage starts.

Each stage gets the text and the `Context` (the front app, what kind of place it is, the
project's words) plus the `Mode`, and returns a `Revision`: the new text and a list of
`Change`s, each naming its source (`words`, or a rule's id like `flags`) and the span it
wrote, in the final text. Changes feed eval reports ("`flags` fired 6 times"), debugging,
and later click-to-fix ("this word came from rule X, turn it off here"). Changes hold ids
and offsets only, never the words, and logs only ever get ids and counts.

**Places.** `MorseContext` sorts the front app into one of four places, from its bundle ID:
`terminal`, `codeEditor`, `aiChat` (the Claude and ChatGPT apps) or `prose`. Anything it
doesn't know is `prose`. The pipeline and `just eval --place` can set it directly.

**Rules.** A rule is a `TextRule`: a stable `id`, the places it applies in, and a pure,
synchronous function from text to edits. Every rule today applies in the three code places
and is off in prose, so when Morse isn't sure, it leaves text alone. Each rule needs a
trigger that ordinary English doesn't produce ("underscore" between two names, "dash"
before a single letter, a number word right after "port"), and each has tests for what it
must change and what it must leave alone ("a dash of salt", "in five minutes"). When unsure,
a rule does nothing: a missed conversion is cheaper than a wrong one.

**Who wins.** Earlier stages win. A rule never edits inside a span the spelling stage
wrote, so the user's own words and fixes always beat rules. Edits are trimmed to the
characters that actually change before that check, so `localhost` from a word list doesn't
stop the port rule adding `:3000` after it. Cleanup sees the rules' output and can undo
them; that's the user's model and the user's choice.

**What cleanup may not change** (added 2026-12-07). The model's reply is checked before it's
pasted. A reply that is empty, cut off or adds to what was said is dropped (`Pipeline.adds`).
So is one that changes the meaning (`MeaningGuard`, next to `CleanupGate`): "don't deploy"
pasted as "deploy", or "port 3000" as "port 300", is worse than an "um" left in. Either way
the text as heard is pasted, and the popover says why. The guard compares:

- **Numbers, by value.** "3" and "three", "1st" and "first", "twenty five" and "25",
  "3,000" and "3000", "3:00" and "three" all match, so writing numbers as digits is allowed.
  A reply may never bring in a number that wasn't said. It may drop one only when
  `CleanupGate` found a self-correction ("at 3, no, at 4" → "at 4"). Anything it can't
  read the same on both sides ("three point five" against "3.5") counts as a change: a
  false alarm costs one uncleaned dictation, a missed one costs a wrong number.
- **Negations, by count.** not, no, never, nothing, nobody, none, neither, nor, nowhere,
  cannot and every "n't". "Do not" → "don't" keeps the count. More negations than were said
  is never allowed; fewer only after a self-correction, where the "no" taken back is meant
  to go. "No no no" counts once, so a repeat can be cut.

**Removing rules.** Every rule has an id, its own tests, and a line in `just eval`'s fire
counts. When cleanup or a better speech model gets a rule's cases right without it, run
the evals with the rule removed. If code words and the prose set don't get worse, delete
the rule and its tests in one PR.

**Not doing.** No plugin system, no user-defined rules, no rule editor, no DSL. Rules are
few, and a wrong rule pastes wrong text into every terminal, so each one goes through
review with tests. The user's way to change text is their word list and click-to-fix.
Revisit if rules pass about 20, or if people ask for rules a word list can't express.
Also out of scope here: places for websites in a browser (a browser counts as prose for
now), keeping changes through cleanup (after cleanup the text is the model's), and
per-place word lists.

**Consequences.** #41's patterns no longer run in prose apps; in Notes, "localhost 3000"
stays as said. Adding a rule is one `TextRule` value, its tests, and eval numbers. The
stage costs well under a millisecond per dictation (numbers in the PR).
