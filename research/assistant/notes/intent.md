# Dictation vs command vs question: how to route an utterance in Morse

Research date 2026-12-08. Web sources linked inline; anything not confirmed in a source is
marked UNVERIFIED. Repo context read: `AGENTS.md`, ADR 0005 (text stages, "intents and
commands" reserved as stage 4), ADR 0009 (cleanup latency), ADR 0018 (wake word: "Hey
Morse", off by default, ends on a 2 s pause / "done" / the key), `MorsePipeline/Pipeline.swift`
(`Mode`, `Context`, `Outcome.paste|skip`), `MorseContext/Places.swift`
(`terminal | codeEditor | aiChat | prose`), `evals/*.json`, `VISION.md`.

## TL;DR

1. **No shipping dictation product guesses between dictation and assistant.** Every one
   uses an explicit switch: a second hotkey (Wispr Flow Command Mode, Willow Assistant,
   Superwhisper per-mode shortcuts), a spoken prefix (Wispr's "Hey Flow …", "ask
   Perplexity …"), a spoken mode switch (macOS Voice Control, Talon, Windows Voice Access),
   or a closed list of end-of-utterance commands ("send it" in Aqua). The ones that mix
   commands into dictation (Voice Control's default, Voice Access's default, Talon's new
   mixed mode) use a *closed grammar*, not open intent classification, and they all ship an
   escape hatch because the grammar still misfires.
2. **Morse's main users break naive question/command detection.** People dictating into
   Claude Code, Cursor or ChatGPT *are* dictating questions and imperatives ("why is this test
   failing?", "run the tests and fix what breaks"). In `terminal`, `codeEditor` and `aiChat`
   places, a question-shaped utterance is almost always dictation. Question words, "can you"
   and imperative verbs are signals of *addressee* only in prose places, and even there
   emails are full of "can you send me…".
3. **The expensive boundary is dictation vs assistant; command vs question is cheap.** Once
   an utterance is known to be for the assistant, the cloud LLM that answers it can decide
   command vs question with a tool call at no extra latency. So spend the design effort on
   the first split and make it explicit.
4. **Recommendation: Design A (explicit triggers, zero ML) now; add Design B's "fix it after"
   recovery; keep an on-device classifier as a measured hint only (never an auto-router)
   until an eval proves it.** Details and latency budgets below.

## 1. What shipping products do

| Product | How the user says "this is not dictation" | Separate key or phrase per mode? | Notes |
|---|---|---|---|
| **macOS Voice Control** | Spoken mode switch: "Command Mode", "Dictation Mode", "Spelling Mode". In Dictation mode (default) anything that isn't a command is typed; in Command mode non-commands are ignored, with a crossed-out icon in the field. [Apple](https://support.apple.com/guide/mac-help/use-voice-control-commands-mh40719/26/mac) | Mode phrases | Commands are a closed, fixed grammar; in default mode commands *and* dictation are live together. |
| **Windows Voice Access** | Three modes: commands-only, dictation-only, and default (both). "Commands mode", "Dictation mode", "Default mode". Escape hatch: "Type <command words>" inserts them as text. [Microsoft command list](https://support.microsoft.com/en-us/topic/voice-access-command-list-dac0f091-87ce-454d-8d57-bef38d3d8563), [Dictate text](https://support.microsoft.com/en-US/Accessibility/windows/voice-access/dictate-text-with-voice) | Mode phrases | PCWorld: mixing confuses it "when you use words that can be interpreted both as words and as actions"; some edits only work in one mode. [PCWorld](https://www.pcworld.com/article/1981483/using-windows-voice-access-%D0%B8-dictation.html) |
| **Talon** | Command / dictation / sleep modes switched by voice ("dictation mode", "command mode"). Talon 1.0 (Sep 2026) adds "mixed mode" and a model for "command recognition + rejection". [Talon wiki](https://talon-wiki-refactor.netlify.app/Customization/Talon%20Framework/modes), [changelog](https://talonvoice.com/dl/latest/changelog.html) | Mode phrases | Expert tool; command-first, with an explicit rejection model for misfires. |
| **Wispr Flow** | **Separate hold hotkey** for Command Mode (Fn+Ctrl on Mac). Also a **spoken prefix**: a dictation that starts with "Hey Flow" or "ask Perplexity" followed by a space/comma runs as a command (desktop, when Command Mode is on). With a selection it rewrites it; with none it inserts at the cursor; questions open Perplexity in the browser. Off by default (Settings → Experimental). [Wispr docs](https://docs.wisprflow.ai/articles/4816967992-how-to-use-command-mode) | Both: own key **and** prefix phrase | Closest analogue to Morse's plan. Note that the prefix is *in-band*: the trigger is the first words of the utterance. |
| **Superwhisper** | Modes (prompts) chosen by per-mode shortcut, cycling shortcut while recording, menu bar, per-app auto-activation, or deep link. No voice switching. [Superwhisper docs](https://superwhisper.com/docs/modes/switching-modes) | Separate key per mode (since v2.12) | Routing by *app*, not by content. |
| **VoiceInk Power Mode** | Settings auto-switch by front app or browser URL; ⌥+number picks a mode in the recorder. [VoiceInk](https://tryvoiceink.com/docs/power-mode) | Per-app + key | Again: by app, not content. |
| **Aqua Voice** | "Send it" spoken command, only counted if it is the *last thing said* ("Tell them I'll send it tomorrow" stays text). Edit Mode = select text + hold key. No assistant/question mode; no voice undo. [aquavoice.com/llms.txt](https://aquavoice.com/llms.txt), [blog](https://aquavoice.com/blog/introducing-send-it) | Key for edit; position rule for "send it" | Good pattern for in-band commands: position + closed list. |
| **Willow** | "Right Command" key assigned to Willow Assistant; separate "Hey Willow" activation hotkey. [Willow changelog](https://willowvoice.featurebase.app/changelog/introducing-custom-hotkeys-hey-willow-improvements-v1213) | Separate key | Details of question handling UNVERIFIED. |
| **Monologue (Every)** | Modes are writing styles (email, docs, notes, code); no assistant found. [Every](https://every.to/on-every/introducing-monologue-effortless-voice-dictation) | n/a | |
| **Siri / Alexa / Google** | One wake phrase, then the whole utterance is a request; there is no dictation-into-front-app mode to confuse it with. Siri accepts "Siri" or "Hey Siri" and back-to-back requests (iOS 17). [TechCrunch](https://techcrunch.com/2023/06/05/you-no-longer-need-to-tell-siri-hey/). Follow-ups without the wake word: Google Continued Conversation listens ~8 s and uses voice + sensor signals to decide if you're continuing; audio is discarded if no command heard. [Google](https://support.google.com/googlenest/answer/7685981?hl=en), [Pixel](https://support.google.com/assistant/answer/10004407) | One phrase, everything is a request | Apple invests heavily in "device-directed speech detection" (acoustic + ASR text + LLM) to drop the trigger phrase; that's a research-grade problem, not a heuristic. [Apple ML](https://machinelearning.apple.com/research/llm-device-directed-speech-detection) |

**Answer to "do any use separate wake phrases or keys per mode?"** Keys: yes, routinely (Wispr,
Willow, Superwhisper, VoiceInk). Wake phrases per mode: none found as *separate wake words*;
instead products use **one wake phrase plus an in-band prefix** (Wispr "Hey Flow" / "ask
Perplexity", Voice Access "Type …", Voice Control mode phrases). Morse's own VISION already
says stage 2 is "a second key: ask about what's on screen".

## 2. Classification options

Context for budgets: Morse pastes ~230–265 ms after key release with no cleanup (ADR 0009).
With the wake word, the utterance only ends after a **2 s pause** (ADR 0018), so on that path
an extra 20–100 ms is invisible; on the key path it is not.

### (a) Phrase patterns / grammar

- *Closed command list, whole-utterance or end-of-utterance match* ("new line", "undo that",
  "scratch that", "send it", "open Safari"): <1 ms, very high precision if the list is
  short and each entry must be the *entire* utterance or the last words before the pause
  (Aqua's rule). This is exactly ADR 0005's rule style ("a trigger ordinary English doesn't
  produce… when unsure, do nothing").
- *Open patterns for questions* (starts with what/why/how/can you/could you, ends with "?"):
  recall is decent, **precision is poor in Morse's places**. Dictated prompts to AI tools are
  questions by design; emails contain "Can you send me…"; Morse's own `evals/cleanup.json`
  already contains dictations "Do you know how long the migration will take?" and "Can you
  send me the slides from yesterday?" that must be pasted. Imperatives fail the same way
  ("run the migration and tell me what breaks" is a Claude Code prompt).
- Punctuation: Parakeet v3 emits punctuation and capitalization natively
  ([model card, v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2)); whether its "?"
  is reliable on short utterances is UNVERIFIED. Dialogue-act research shows how much text
  classifiers lean on the question mark: 97.7% accuracy on questions *with* "?" vs 46.6%
  without on MRDA ([arXiv 1803.00831](https://arxiv.org/pdf/1803.00831)). So "?" tells you
  *it's a question*, not *who it's for*.

### (b) Small local classifier

| Option | Latency (sources) | Comments |
|---|---|---|
| Sentence embedding (MiniLM-L6 class) + logistic regression | 1–2 ms p50 on M4 Max via ONNX/llama.cpp ([rust-embedding-bench](https://awesome.ecosyste.ms/projects/github.com%2Fjerrythomas%2Frust-embedding-bench)); 7.6 ms p50 batch-1 on a desktop CPU ([arXiv 2608.21570](https://arxiv.org/pdf/2608.21570)) | Cheapest learned option. Needs ONNX Runtime (ADR 0018 already proposes it as a dependency for the wake word) or a Core ML conversion. Few-shot training works: SetFit gets competitive results from 8–16 examples per class ([HF blog](https://huggingface.co/blog/setfit)). |
| Apple `NLEmbedding` / `NLContextualEmbedding` + LR, or Create ML `MLTextClassifier` with the OS-shipped BERT embedding | No published latency (UNVERIFIED; expect single-digit to tens of ms). OS-shipped model, nothing to download. [Apple docs](https://developer.apple.com/documentation/naturallanguage/nlcontextualembedding), [Create ML](https://developer.apple.com/documentation/createml/creating-a-text-classifier-model) | Zero new dependency — fits "no vendor SDK" rules well. A forum report of BERT training failing in 2026 ([thread](https://developer.apple.com/forums/thread/813259)). |
| Fine-tuned DistilBERT / ModernBERT in Core ML on the ANE | Apple's ANE-optimized DistilBERT: up to 10× faster, 14× less memory than baseline; latency ~flat across seq len 32–128; absolute ms only in charts ([Apple ML](https://machinelearning.apple.com/research/neural-engine-transformers)). A Core ML NLP classifier measured 31–52 ms/message on-device, tokenization dominating ([arXiv 2611.31688](https://arxiv.org/pdf/2611.31688)). | Better accuracy than embeddings+LR for subtle cases; adds a model file and a training pipeline. |
| Apple Foundation Models framework, `@Generable enum Route { dictate, command, question }` | Apple: ~0.6 ms TTFT per prompt token and ~30 tok/s on iPhone 15 Pro ([Apple ML](https://machinelearning.apple.com/research/introducing-apple-foundation-models)). A ~150-token prompt ≈ 90 ms prefill + 1–3 output tokens; Mac numbers UNVERIFIED (likely faster). Schema compilation and model load can cost seconds unless prewarmed ([forum](https://developer.apple.com/forums/thread/791993), [Instruments doc](https://developer.apple.com/documentation/foundationmodels/analyzing-the-runtime-performance-of-your-foundation-models-app)). | No training, zero download, constrained decoding guarantees a valid enum. Only on Apple-Intelligence Macs with it enabled. Needs `prewarm()` when the wake word fires. Accuracy on this task UNVERIFIED. |
| 0.5–1B local LLM (Qwen2.5-0.5B via MLX/llama.cpp) | M3 16 GB: ~2,000 prefill tok/s, ~70 gen tok/s; 510 ms TTFT at 1k context ([oMLX bench](https://omlx.ai/benchmarks/808rdko0)). A 150-token prompt ≈ 75 ms + a few tokens. | ~400 MB–1 GB RAM resident, a runtime dependency, and worse than a fine-tuned encoder at single-label classification. Not worth it just for routing. |

### (c) Cloud LLM decides via tool call

Cost: the provider's first-token wait, 500–870 ms p50–p90 on GPT-6 Luna (ADR 0009), plus the
text leaving the Mac. As a *router for every utterance* this breaks Morse twice: dictation
can't go to the cloud unless the user turned cleanup on (privacy rule), and it would
quadruple release → paste. As a *splitter inside assistant mode* it's free: the request is
going to the model anyway, so give it tools (`run_command(name, args)`, `answer(text)`,
`paste(text)`) and let it choose. This is how Wispr's Command Mode works in practice (one
LLM call interprets the instruction; output is either a rewrite, an insertion or a search).

### (d) Contextual signals

| Signal | What it's worth |
|---|---|
| Focused element is an editable text field (AX `AXFocusedUIElement` role/`AXEditable`) | Strongest single prior **toward dictation**. If nothing editable is focused, pasting does nothing useful anyway, so routing to the assistant is cheap. Readable with the Accessibility permission Morse already has (UNVERIFIED for every app; Electron and terminals report differently). |
| Place = `terminal` / `codeEditor` / `aiChat` | Questions and imperatives here are prompts → dictation. Already computed by `MorseContext`. |
| Selection exists | Wispr/Aqua treat "key + selection" as *edit the selection*. Strong signal for an edit command. |
| Which trigger started it (dictation key, assistant key, wake word) | Deterministic. The best signal of all because the user chose it. |
| Pause right after the wake word ("Hey Morse … [pause] … text" vs "Hey Morse, what's…") | Weak and personal. Siri/Google don't route on it. Don't use alone. |
| Prosody (rising pitch) | Research shows acoustic features add only a few points on question detection without "?" (46.6 → 50.2% in the MRDA study above). Not worth it. |

## 3. Fail-safe design

**Asymmetric costs.** Rank the four errors for Morse's users:

1. *Assistant **acts** when user meant to dictate* (runs "delete the branch" because they
   were dictating a prompt about deleting a branch) — worst, possibly irreversible.
2. *Question/command text **pasted and submitted*** into a terminal or chat — bad only if the
   app auto-submits; Morse pastes without pressing Return, so the user sees it first. Mild.
3. *Assistant **answers** when user meant to dictate* — annoying, costs a re-say, plus the
   text was sent to a cloud model the user didn't intend for dictation (privacy cost).
4. *Dictation pasted when user wanted an answer* — mild; recoverable in one phrase.

So: **default to dictation**, and make the other direction need an explicit act. This
matches VUI guidance: implicit confirmation when confidence is high and errors are cheap,
explicit confirmation when confidence is low or the action can't be undone
([Nuance Mix](https://docs.nuance.com/mix/best-practices/dialog-planning/confirm/)); always a
clearly marked exit/undo ([Nielsen heuristics for voice](https://uxdesign.cc/10-usability-heuristics-for-voice-user-interface-design-69ad9ea4f166)).
It also matches VISION's "asks before it does anything you can't undo".

False activation is a real, measured problem even for the big players: smart speakers
misactivated ~0.95 times/hour on TV audio, 1.43 per 10,000 words
([Dubois et al., PETS 2020](https://petsymposium.org/popets/2020/popets-2020-0072.php)); Siri's
shorter "Siri" trigger fires more often than "Hey Siri"
([MacRumors](https://www.macrumors.com/how-to/ios-force-siri-to-listen-for-hey-siri/)).
ADR 0018's own numbers: 0.7–2.0 false wakes/hour for the trained detector. A false wake
that routes to *dictation* pastes junk (visible, undoable); one that routes to an *action*
is worse. Another reason actions need explicit triggering.

Patterns, from cheapest to strongest:

- **Escape hatches in both directions** (Voice Access "Type …"): "Hey Morse, type open
  Safari" pastes the words even in assistant mode.
- **Fix-it-after**, using local history (ADR 0013): after a paste, "Hey Morse, answer that"
  (or a pill button "Ask instead", ⌥↩) sends the *last dictation* to the assistant and, if
  the field still ends with it, removes it with ⌘Z (UNVERIFIED that ⌘Z undoes a paste in
  every app; terminals don't). After an answer, "paste it" / "Paste instead" pastes the
  transcript (not the answer) at the cursor.
- **Show-then-act for commands**: the pill shows "Open Safari? ↩" for irreversible or
  surprising actions; reversible, closed-list ones ("new line", "undo that") run at once.
- **Context default**: with a text field focused, dictate; with nothing editable focused,
  a question-shaped utterance can go to the assistant (still with the pill showing the
  transcript and "Paste instead").
- **Separate trigger** (key or prefix): removes the classification problem for the
  dangerous direction entirely.

## 4. Recommended designs for Morse

### Design A — Explicit triggers, zero ML (recommended to ship first)

- **⌥Space and "Hey Morse" (as accepted in ADR 0018) = dictation, always.** No
  classification, latency unchanged (≤300 ms key path; pause + ~230 ms wake path).
- **Assistant trigger = a second key** (VISION's "second key"; e.g. hold Right ⌘ or
  ⌥⇧Space) **or an in-band prefix after the wake word**. The prefix counts only as the
  *first word after the wake phrase* (Wispr's rule). Suggested: **"ask …"** for questions
  ("Hey Morse, ask what's on my screen") and a bare imperative from the closed command list
  for actions ("Hey Morse, open Safari" only if "open <app>" is on the list). "Type …"
  forces dictation. Whether "ask" survives Parakeet (→ "as", "asked") is UNVERIFIED; the
  eval decides, and a two-syllable alternative ("question …") is the fallback.
- **Closed list of in-band editing commands inside dictation**, matched only as the whole
  utterance or the last words before the end pause (Aqua's rule): "new line", "new
  paragraph", "scratch that"/"undo that", "send it" (presses Return). Lives as ADR 0005
  stage 4, each with an id, tests and an eval fire count, exactly like `TextRule`s.
- **Inside assistant mode, the cloud LLM splits command vs question with tool calls**
  (option c). Commands that change things show a confirm chip in the pill; read-only ones
  (open an app, show something) run.
- Latency budget: grammar match <1 ms; assistant answer = provider first token (~0.5–0.9 s,
  ADR 0009) — within VISION's "spoken answer starts in under a second" only with a fast
  provider and streaming TTS.
- Risks: users must learn a key or a word. That's what every shipping product asks.

### Design B — Context default + fix-it-after (add on top of A)

- Utterances from the dictation triggers still never *act*. But when **no editable field
  is focused** (Finder, desktop, a web page without a focused input), a dictation can't
  paste anywhere, so Morse shows it in the pill with **"Ask Morse"** and **"Copy"**
  instead of failing silently. Optional: if it's question-shaped (closed patterns + "?"),
  pre-select "Ask Morse" — still one tap/keypress to send.
- "Answer that" / "Paste instead" recovery in both directions (section 3).
- Latency: AX focused-element read, a few ms (UNVERIFIED; measure with the trace, ADR 0006).
  No model.

### Design C — Learned hint (only after an eval proves it; never auto-acts)

- Embedding + logistic regression (MiniLM-class, ~1–8 ms) or the Foundation Models
  `@Generable` enum (~100 ms prewarmed, UNVERIFIED on Mac) gives P(assistant) using text +
  place + focused-field + selection as features.
- Used only to **suggest**: when P(assistant) is high on a dictation trigger *and* no text
  field is focused, pre-select "Ask Morse" (Design B). When it's high but a field is
  focused, paste anyway and show "Ask instead?" for 3 s. It never runs a command.
- Ship bar (proposed): on the eval below, dictation → assistant misroutes ≤ 0.5% in
  `terminal`/`codeEditor`/`aiChat` places, and it must beat the zero-ML rule of Design B on
  the prose set. If it doesn't, don't ship it. Dependency/engine choice needs an ADR.

**Not recommended:** routing every utterance by an open classifier or by the cloud model.
It contradicts the privacy rule (dictation going to a cloud model unasked), adds 0.5–1 s to
every paste, and the misroute direction that matters (acting on dictation) has no undo.

## 5. How to evaluate

Add `evals/intent.json` in the existing shape (`id`, `say`, `expected`) plus:
`place` (terminal|codeEditor|aiChat|prose|none), `focusedField` (bool), `selection` (bool),
`trigger` (dictateKey|assistantKey|wake), `route` (dictate|command|question), and for
commands the expected `command` id. Run through the real pipeline with `say` voices like the
other sets, so ASR errors on prefixes ("ask" → "as") are counted. Report a **cost-weighted
confusion matrix**, not accuracy: weight dictate→command ×10, dictate→question ×3,
question→dictate ×1, command→dictate ×1. Add a budget line to `docs/quality/budgets.json`
(e.g. dictate→command misroutes = 0). Keep a held-out half, as with `holdout.json`. For
Design A most rows test the prefix/grammar and the "type" escape; for Design C the same set
scores the classifier, with every dictation-trigger row in a code place expected `dictate`.

### Draft labeled utterances (40)

T = trigger: D = dictation key / plain "Hey Morse", A = assistant key or prefix. Place: term,
code, chat, prose (email/docs/Notes), none (no field focused). "Route" is what the *user
meant*. ★ = hard/ambiguous.

| # | Utterance (as spoken after the trigger) | T | Place | Route | Why it's here |
|---|---|---|---|---|---|
| 1 | Can you send me the report by Friday? | D | prose (email) | dictate ★ | Question form, addressed to a person |
| 2 | Why is this test failing on CI but not locally? | D | term | dictate ★ | Prompt to Claude Code |
| 3 | Run the migrations and tell me what breaks. | D | term | dictate ★ | Imperative prompt, not a Morse command |
| 4 | Open the settings file and add a dark mode flag. | D | code | dictate ★ | "Open" verb inside a prompt |
| 5 | Explain how LLMs work like I'm five. | D | chat | dictate ★ | Would be a question if said to Morse |
| 6 | Explain how LLMs work. | A | none | question | Same words, explicit trigger |
| 7 | What's on my screen right now? | A | any | question | Screen question (VISION stage 2) |
| 8 | What's on the screen in the demo, can you describe it for the notes? | D | prose | dictate ★ | Screen words, dictated |
| 9 | Open Safari. | A | none | command | |
| 10 | Open Safari. | D | prose | dictate ★ | User dictating a how-to; Design A pastes it |
| 11 | New line | D | prose | command | Closed-list, whole utterance |
| 12 | Put a new line after each item in the list. | D | term | dictate ★ | Contains "new line" mid-sentence |
| 13 | Undo that | D | prose | command | Closed-list |
| 14 | We had to undo that change last week. | D | prose | dictate ★ | Contains "undo that" |
| 15 | Scratch that | D | any | command | |
| 16 | Thanks, see you tomorrow. Send it. | D | chat | dictate + command (send) | Aqua-style final "send it" |
| 17 | Tell them I'll send it tomorrow. | D | chat | dictate ★ | "send it" not final |
| 18 | Type open Safari | A | prose | dictate | Escape hatch |
| 19 | What time is it in Tokyo? | A | none | question | |
| 20 | What time is it in Tokyo when the call starts? | D | prose (Slack) | dictate ★ | |
| 21 | How do I revert the last commit without losing changes? | D | term | dictate ★ | Prompt to Claude Code |
| 22 | How do I revert the last commit without losing changes? | A | term | question | Same words, assistant |
| 23 | Summarize this page. | A | none (Safari) | question | Screen-based |
| 24 | Summarize this page in three bullets for the PR description. | D | chat | dictate ★ | |
| 25 | Make this more formal. | A | prose + selection | command (rewrite) | Wispr-style edit |
| 26 | Make this more formal before we send it. | D | prose | dictate ★ | |
| 27 | Hey, can you help me with something? | D | chat | dictate ★ | Opener to a person/AI chat |
| 28 | Could you take a look at the logs and see if anything stands out? | D | term | dictate ★ | |
| 29 | Close all my Finder windows. | A | none | command | |
| 30 | Delete the old release branch. | A | term | command (confirm) | Destructive → confirm chip |
| 31 | Delete the old release branch once the tag is pushed. | D | term | dictate ★ | Same verb, prompt |
| 32 | Is it going to rain this afternoon? | A | none | question | |
| 33 | Is it going to rain this afternoon? I might skip the run. | D | prose (Messages) | dictate ★ | |
| 34 | Remind me to call mom at six. | A | none | command | Needs a reminders action |
| 35 | Remind me to call mom at six. | D | prose (Notes) | dictate ★ | Writing a to-do |
| 36 | The function returns null when the list is empty. | D | code | dictate | Plain statement |
| 37 | Let's move the standup to ten thirty. | D | prose | dictate | |
| 38 | What does this error mean? | A | term | question | Screen + terminal |
| 39 | What does this error mean? | D | chat | dictate ★ | Prompt to ChatGPT |
| 40 | Search the docs for rate limits. | A | none | command (search) | |
| 41 | Morse, what's on my screen? | D (wake) | prose | question ★ | User forgets the prefix: tests the "Ask instead" recovery, expected paste + hint |
| 42 | Ask what's on my screen | D (wake prefix) | prose | question | Prefix rule; also an ASR test ("ask" → "as") |

Proportions to aim for in the real set: ~60% dictate (half of those ★ hard negatives in code
places), ~20% command, ~20% question; every command and question also appears in a
dictated form, so a classifier can't win on vocabulary alone.

## Open / unverified

- Parakeet v3's "?" reliability on short utterances: measure with the set above.
- Foundation Models classification latency and accuracy on Mac: needs a prewarmed run with
  Instruments; no published Mac numbers found.
- Reading the focused element via AX across Electron apps, terminals and browsers: measure
  per app in `docs/qa/compat-matrix.md` terms.
- Whether ⌘Z reliably removes a Morse paste per app (for "answer that" recovery).
- Willow's question handling, Monologue assistant features: not found in public docs.
