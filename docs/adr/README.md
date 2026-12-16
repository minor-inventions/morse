# Decisions

One file per decision, numbered, in this folder. An ADR records a choice that would be
expensive to undo or that a future session could undo by accident without knowing why it
was made. Accepted ADRs are binding: if a change you're making contradicts one, stop and
propose a new ADR instead of working around it. The research behind these rules, with
sources, is in [`docs/research/adr-practice.md`](https://github.com/minor-inventions/morse/blob/e83d904/docs/research/adr-practice.md).

`scripts/adr-check.sh` (part of `just check`) holds the format, the links and the index
below to these rules. `scripts/adr-new.sh "<decision>"` starts a new one.

## When an ADR is required

Write one when a change does any of these:

- **Sends something off the Mac**: a new kind of network call, a new host, or more data in
  an existing call (`scripts/network-guard.sh` fails without an ADR change).
- **Changes privacy or storage**: what's kept on disk, for how long, where, what gets logged,
  what the clipboard holds.
- **Adds a dependency**: a Swift package, a vendored binary, a model download, a system
  framework with its own permission.
- **Asks for a new permission or entitlement**: Microphone, Accessibility, Screen Recording,
  Input Monitoring, sandbox or hardened-runtime exceptions.
- **Picks or replaces an engine**: a speech engine, a cleanup provider kind, a voice. (A new
  provider under ADR 0008's rules or a vendor under ADR 0012 is a row in that ADR.)
- **Moves a module boundary**: a new MorseKit target, what may import what, a protocol
  engines plug into.
- **Changes how releases or updates work**: signing, notarization, the update feed, what a
  tester build can do that a dev build can't.
- **Sets a rule other code must follow**: a latency budget, a text stage, a UI rule like
  the pill or the mark.
- **Is hard to reverse** for any other reason: a file format users' data is in, a license,
  a default people will get used to.

The test underneath, from Nygard and Zimmermann: does it touch structure, a quality the user
feels (speed, privacy, accuracy), a dependency, an interface, or how we build? Would a
session six weeks from now undo it if nobody wrote it down?

No ADR for: bug fixes, refactors that keep behaviour, tests, a new word-list entry or text
rule inside ADR 0005's stages, copy and layout changes inside ADR 0007 and 0011, docs, a
`just` recipe, a dependency version bump with no new permission or network use. If you're
unsure, write the ADR. Short ones are fine.

## When to read them

- **Before changing an area.** Look up the area in the index below, or search:
  `grep -l 'area:.*privacy' docs/adr/*.md`. Each ADR lists the code it covers under `code:`.
- **While you work.** `scripts/adr-check.sh` (and `just check`) prints
  `read ADR 0013 (…) before changing …` for every ADR whose `code:` paths your branch
  touches. That's a hint, not a failure. Read the ADR before pushing.
- **When the network guard fires**, read ADR 0003, 0008 and 0010 first: they say what may
  leave the Mac today.
- **Proposed ADRs** are plans, not rules. **Superseded and deprecated** ones are history;
  follow the `superseded-by` link.

## Format

Copy [`template.md`](template.md), or let `scripts/adr-new.sh` do it. Frontmatter first, then
a `# N. Title` heading (the decision as a sentence), then **Context**, **Decision** and
**Consequences**, each a short paragraph or list. Optional sections other ADRs used:
**Considered.**, **Not doing.**, **Network.** Write only what's true at that commit.

```yaml
---
status: proposed          # proposed | accepted | rejected | deprecated | superseded
date: 2026-12-08          # when it was written; status changes don't move it
deciders: [coordinator]   # coordinator and/or Savi (see "Who decides")
area: [network, privacy]  # from the list below
supersedes: []            # ADRs this one replaces
superseded-by: []         # set on the old ADR when a new one replaces it
extends: []               # ADRs this one builds on without replacing
related: []               # ADRs worth reading alongside
code: [Packages/MorseKit/Sources/MorseModels/]  # paths it governs (files or folders)
note: steps 1 and 2 built  # optional, shown in the index
---
```

Lists are always `[a, b]` on one line. ADR numbers in links are four digits. Required:
`status`, `date`, `deciders`, `area`. The check rejects unknown keys, so a typo can't hide.

Areas: `platform`, `license`, `dependencies`, `network`, `privacy`, `storage`,
`permissions`, `speech`, `cleanup`, `text`, `pipeline`, `performance`, `ui`, `brand`,
`release`, `process`. A new area goes in this list and in `scripts/adr-check.sh` together.

## Lifecycle

- **Proposed**: written, not agreed. A branch's new ADR starts here.
- **Accepted**: the decider agreed (Savi's reply in chat, a spec issue, a `grill-me`
  answer, or the coordinator for engineering calls) and the PR says so. A proposed ADR can
  merge as proposed (0012 did).
- **Rejected**: considered and turned down. Kept, so nobody proposes it again without
  reading why.
- **Deprecated**: no longer applies, and nothing replaces it.
- **Superseded**: a newer ADR replaced it.

**Accepted ADRs don't get rewritten.** After an ADR is accepted, change only:

- its frontmatter: status, links, `code:` paths, `note:`;
- a typo or a broken link;
- a row in a list the ADR says will grow (0008's provider table, 0012's vendor list);
- a proposed step marked built, as 0009 did.

A different decision is a new ADR. To replace one, the new ADR lists the old number under
`supersedes:`, and the old one gets `status: superseded` and `superseded-by:` with the new
number. Its body stays as it was. The check fails if either side is missing. To add to one
without replacing it, use `extends:`; the index shows "extended by" on the old one.
`scripts/adr-check.sh` prints a note when an accepted ADR's text changes on your branch, so
a reviewer can see which of these it was.

## Who decides

- **Savi** decides product, provider and privacy calls: anything a user would notice, any
  data leaving the Mac, which companies Morse talks to, what gets stored. Ask through the
  coordinator; don't mark these accepted on your own.
- **The coordinator** session decides engineering calls: module boundaries, build and check
  tooling, internal formats, test strategy. It can accept those itself and says so in the PR.
- A coding session proposes. It writes the ADR, sets `deciders:` to whoever must agree, and
  leaves it `proposed` until they do.

## Numbering

Four digits, in order, never reused. Run `scripts/adr-new.sh "<decision>"` instead of
picking a number by hand. It takes a lock in the repo's shared `.git` folder and hands out
one more than the highest number in any branch (local or fetched), any worktree's
`docs/adr/` on disk (so uncommitted ADRs count), and any open PR. It writes the file before
letting go of the lock. Two sessions on this Mac can't get the same number, which is how
0011 collided before (one became 0012).

A session on another machine can still race one here. If main takes your number first,
`scripts/adr-check.sh` fails with `number 0015 is already origin/main's …`, and
`scripts/adr-new.sh --renumber 0015` moves yours to the next free number and fixes links to
it by file name. Mentions like "ADR 0015" in prose it lists for you to check by hand.

Why not dates or slugs instead of numbers (log4brains' answer to the same collision): every
doc, skill, commit and code comment here says "ADR 0008", and short numbers are what people
say out loud. Keeping them and catching the race in the check costs one script.

Gaps are allowed while the missing number is on an open branch; the check prints them as a
note. A number whose branch was abandoned stays unused.

## Index

Written by `scripts/adr-check.sh --fix` from each ADR's frontmatter and heading. Don't edit
it by hand; `just check` fails if it's out of date.

<!-- adr-index:start (scripts/adr-check.sh --fix writes this table) -->
| ADR | Decision | Status | Date | Area |
|---|---|---|---|---|
| [0001](0001-native-swift.md) | Native Swift, not Tauri/Rust | Accepted | 2026-11-23 | platform, dependencies |
| [0002](0002-mit-license.md) | MIT license | Accepted | 2026-11-23 | license |
| [0003](0003-cleanup-network-call.md) | Cleanup is Morse's first network call | Accepted; extended by 0008, 0009, 0026, 0077 | 2026-11-23 | network, privacy, cleanup |
| [0004](0004-bottom-pill.md) | A pill at the bottom of the screen, always there | Superseded by 0065; extended by 0028, 0031; "The 120 ms size change below is out of date: ADR 0031 set 200 ms to grow, 240 to change shape and 180 to shrink, and ADR 0061 moves those to 200, 250 and 150." | 2026-11-24 | ui |
| [0005](0005-text-stages.md) | The text half of the pipeline is a short list of fixed stages | Accepted; extended by 0009, 0017, 0023, 0049 | 2026-11-24 | text, pipeline |
| [0006](0006-latency-trace.md) | How Morse measures latency | Accepted; extended by 0046 | 2026-11-24 | performance |
| [0007](0007-brand-in-content.md) | Native chrome, Morse's own look in the content | Superseded by 0062 | 2026-11-24 | ui, brand |
| [0008](0008-text-to-cloud-language-model.md) | Text to a cloud language model | Accepted; extends 0003; extended by 0009, 0026, 0077 | 2026-11-25 | network, privacy, cleanup |
| [0009](0009-fast-cleanup.md) | Fast cleanup: a latency budget, and how the stage meets it | Accepted; extends 0003, 0005, 0008; extended by 0077; steps 1 and 2 built; later steps proposed | 2026-12-07 | cleanup, performance, pipeline |
| [0010](0010-update-checks.md) | Morse checks for updates once a day | Accepted; extended by 0015, 0047, 0059 | 2026-12-07 | network, release, dependencies |
| [0011](0011-visual-language.md) | One dot and one dash: Morse's mark, icon and menu bar states | Superseded by 0070; extended by 0028, 0061, 0065, 0066; "Colour and type are now ADR 0061's tokens. The window's display face is the system face; New York is only in the wordmark picture." | 2026-12-07 | ui, brand |
| [0012](0012-speech-provider-layer.md) | Speech in and speech out are plug-ins; cloud ones connect straight from the Mac | Accepted; extended by 0023, 0027, 0030, 0034; "Accepted 2026-12-10 with the docs catch-up: Savi accepted ADR 0034 on 2026-12-09, which extends this one, and the code follows it (SpeechToText and the voice protocols, engines in MorseSpeech, a cloud voice with the user's own key in ADR 0033). No cloud speech-to-text engine is built yet. The body's \"Status: proposed\" is from when it was written." | 2026-12-07 | speech, network, dependencies |
| [0013](0013-local-history.md) | Local history, and where the privacy line now sits | Accepted; extended by 0016, 0025, 0026, 0046, 0050, 0057; replaces the rule "never log or store what the user said" | 2026-12-07 | privacy, storage |
| [0014](0014-pinned-model-downloads.md) | Speech models come from a fixed commit, checked against hashes Morse ships | Accepted; extended by 0030, 0077 | 2026-12-08 | network, dependencies, speech |
| [0015](0015-release-keychain.md) | Release keys live in a keychain of their own that locks itself | Superseded by 0083; extends 0010; extended by 0048, 0060 | 2026-12-08 | release, process |
| [0016](0016-secure-input-counts-only-when-the-app-in-front-h.md) | Secure input counts only when the app in front holds it | Accepted; extends 0013; extended by 0025, 0050 | 2026-12-08 | privacy |
| [0017](0017-code-words-get-written-the-way-they-re-spelled-b.md) | Code words get written the way they're spelled, by a local stage after the rules | Accepted; extends 0005; extended by 0019, 0025; "Savi approved the field-text read on 2026-12-08, going with the coordinator's recommendation." | 2026-12-08 | text, pipeline, privacy |
| [0018](0018-wake-word.md) | A wake word can start dictation, chosen by Savi from four open decisions | Accepted; extended by 0020, 0024, 0035; "Savi, 2026-12-08: decisions 1-3 as recommended (off by default, \"Hey Morse\", ends on a 2 s pause, \"done\" or the key). Decision 4: a model trained on \"hey Morse\"; LiveKit WakeWord (clean license; Savi opens the LiveKit Cloud account for training). Building waits for his account and his voice recordings. The body's \"Status: proposed. Nothing is built\" is from when it was written; the wake word is built since ADR 0020, on LiveKit's stock \"hey Jarvis\" model, and since ADR 0037 it only asks the assistant." | 2026-12-08 | privacy, speech, permissions, performance |
| [0019](0019-misheard-code-words-are-matched-to-real-names-in.md) | Misheard code words are matched to real names in the project or on screen | Accepted; extends 0017; extended by 0022, 0045; "Savi approved scanning the front terminal shell's git repo on 2026-12-08." | 2026-12-08 | text, pipeline, privacy |
| [0020](0020-wake-word-in-the-app.md) | The wake word runs in the app on LiveKit WakeWord, with its model inside the app | Accepted; extends 0018; extended by 0035, 0037; "Savi accepted on 2026-12-09: ONNX Runtime as a dependency and the app growing from 32 MB to 70 MB. 2026-12-10: after the wake phrase, quiet now means below 0.004 (was `Audio.quiet`, 0.01) or twice the room's level, whichever is higher (`DictationEnd.speakingFloor`): on Savi's mic his last words came in under 0.01 and were heard as the pause (ADR 0035's note, research/turn-taking `mine`). After the key, with no room measured, it stays `Audio.quiet`." | 2026-12-08 | privacy, speech, permissions, performance |
| [0021](0021-cohere-transcribe-2-could-join-parakeet-as-a-loc.md) | Cohere Transcribe 2 could join Parakeet as a local speech engine; Savi picks which, if any | Accepted; extended by 0030; "Savi picked option 3 on 2026-12-09: Nano through MLX, opt-in; no 2B; Parakeet stays the default. Built in ADR 0030." | 2026-12-08 | speech, dependencies, performance |
| [0022](0022-the-claude-app-s-code-tab-project-gives-names-an.md) | The Claude app's Code-tab project gives names, and a blurred "dot swift" is matched | Accepted; extends 0019; "Savi approved using the Claude app's Code-tab project folder the way a terminal's is used on 2026-12-08 (\"start it now\")." | 2026-12-08 | text, pipeline, privacy |
| [0023](0023-the-assistant-is-a-chain-of-replaceable-stages-i.md) | The assistant is a chain of replaceable stages in MorseKit | Accepted; extends 0005, 0012; extended by 0036, 0038, 0040; "Savi, 2026-12-09: accepted as recommended, phases v1 speak, v2 point, v3 whiteboard. v1 built: Route, See, Think, Speak and the glue; Draw waits for v2." | 2026-12-08 | pipeline, platform, performance |
| [0024](0024-the-way-a-request-starts-decides-dictation-or-as.md) | The way a request starts decides dictation or assistant, never a guess from the words alone | Superseded by 0037; extends 0018; extended by 0035; "Savi, 2026-12-09: all three calls as recommended (⌥⇧Space and \"<wake phrase>, ask …\"; nothing focused means the assistant for woken requests; no guessing model). Built in v1, except the fix phrases and the shorter end-of-question pause." | 2026-12-08 | pipeline, privacy, ui |
| [0025](0025-morse-looks-at-the-screen-only-when-asked-access.md) | Morse looks at the screen only when asked, Accessibility first and one screenshot when allowed | Accepted; extends 0013, 0016, 0017; extended by 0035, 0055, 0056, 0069; "Savi, 2026-12-09: calls 1-3 as recommended (text on screen by default, a picture only when turned on; the front window; the screen with every question). Built in v1; the looking state reuses the pill and mark until the concept-loop." | 2026-12-08 | privacy, permissions, network, ui |
| [0026](0026-the-assistant-s-model-is-a-provider-the-user-pic.md) | The assistant's model is a provider the user picks, and only the question and what Morse saw leave the Mac | Accepted; extends 0003, 0008, 0013; extended by 0035, 0040, 0052, 0053, 0054, 0056, 0058; "Savi, 2026-12-09: cascaded; OpenAI-compatible and Anthropic adapters; a local server rather than in-process; assistant turns in history. Built in v1, without Apple's on-device model." | 2026-12-08 | network, privacy, dependencies, performance |
| [0027](0027-morse-speaks-answers-through-a-replaceable-voice.md) | Morse speaks answers through a replaceable voice, local by default, and stops the moment you interrupt | Accepted; extends 0012; extended by 0033, 0034, 0035, 0040; "Savi, 2026-12-09: Kokoro through FluidAudio with Apple's voice while it downloads; stop with the key, Esc or the wake word; duck other audio; no follow-up listening. Built in v1, except ducking (see Decided)." | 2026-12-08 | speech, dependencies, privacy, performance |
| [0028](0028-morse-draws-on-the-screen-in-a-click-through-ove.md) | Morse draws on the screen in a click-through overlay, from a small drawing protocol | Accepted; extends 0004, 0011; extended by 0032, 0036, 0055; "Accepted for v2 (pointing) on 2026-12-09: Savi took calls 3 and 4 as recommended and left the look to the CTO. The whiteboard's details stay open for v3." | 2026-12-08 | ui, brand, privacy |
| [0030](0030-cohere-nano-runs-on-mlx-in-morsespeech-as-a-spee.md) | Cohere Nano runs on MLX in MorseSpeech, as a speech model users pick | Accepted; extends 0012, 0014, 0021; "Savi picked ADR 0021's option 3 on 2026-12-09; this records how it was built." | 2026-12-08 | speech, dependencies, network, performance |
| [0031](0031-the-pill-is-one-shape-that-grows-changes-and-shr.md) | The pill is one shape that grows, changes and shrinks between states | Accepted; extends 0004; extended by 0061, 0063, 0064, 0065, 0066, 0072, 0075; "Savi tried it on his Mac and approved it on 2026-12-09." | 2026-12-08 | ui |
| [0032](0032-the-talker-talks-the-locator-locates-marks-name.md) | The talker talks, the locator locates: marks name things, Morse finds them on screen | Accepted; extends 0028; extended by 0055; "Savi deferred to the coordinator on 2026-12-09; accepted, including no mark for unlabeled icon-only buttons until v3. 2026-12-10 (Savi's call through the Chief session, \"shrink the picture\"): the brain gets a 768-pixel copy of the picture (`PictureSize.forBrain`), the locator keeps the 1,568-pixel one (and Set-of-Mark's numbered copy goes full size), and a pixel spot is read against the copy sent. Same answers on 30 picture questions, first word about 360 ms sooner (docs/research/assistant-latency.md §2c)." | 2026-12-08 | ui, privacy, storage |
| [0033](0033-cloud-voices-the-user-opts-into-with-their-own-k.md) | Cloud voices the user opts into with their own key, Fish Audio first | Accepted; extends 0027; "Savi, 2026-12-09: cloud voices the user opts into with their own key, Fish Audio first." | 2026-12-08 | speech, network, privacy, performance |
| [0034](0034-users-pick-speech-providers-with-their-own-keys.md) | Users pick speech providers with their own keys, from a ranked shortlist, added in a set order | Accepted; extends 0012, 0027; "Savi accepted every recommendation on 2026-12-09: speech-to-text OpenAI-compatible batch first, then ElevenLabs Scribe and AssemblyAI; voices ElevenLabs next, then the OpenAI-shaped preset list, then Inworld or Cartesia; Phonon 31m as a second local voice; Parakeet Ultra as a trial; measure the clouds first. The body's \"Status: proposed\" is from when it was written." | 2026-12-08 | speech, network, privacy, dependencies |
| [0035](0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md) | A woken turn ends when an on-Mac model hears the user finish, and the answer starts while they talk | Accepted; extends 0018, 0020, 0024, 0025, 0026, 0027; extended by 0037, 0040, 0046; "Savi hand-tested and accepted on 2026-12-09. 2026-12-10: Savi turned the speculative start on by default (decision 6), through the Chief session, after docs/research/assistant-latency.md measured about 0.3 s saved and about $0.0004 per cancelled request; `defaults write fyi.savi.morse assistantEarlyQuestions -bool NO` turns it off. Bar for the next two weeks: median wait ≤ 1.4 s and p90 ≤ 2.2 s on his own turns (`just turn-times`) by 2026-12-24. Tuned on 2026-12-10 on Savi's own 40 recorded questions (research/turn-taking `mine`): Smart Turn's threshold 0.7 → 0.9 (`SmartTurn.defaultThreshold`), and talking counts from 0.004 instead of 0.01 (`DictationEnd.speakingFloor`; twice the room still wins), because his quiet last words were heard as the pause and 5 of 29 finished questions lost them. Now 27 of 29 end at 0.6 s, none lose words, 2 of 10 thinking pauses are cut (was 1). The quick pause stays 0.6 s. Estimated wait with the early start: 1.38 s median and p90." | 2026-12-08 | speech, performance, dependencies, network, privacy, pipeline |
| [0036](0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md) | Morse draws new pictures on a board of its own, from a small catalog the brain fills in as it speaks | Superseded by 0055; extends 0028, 0023; extended by 0038, 0039, 0040, 0041; "Savi decided on 2026-12-09: the board now, then a canvas panel for strong cloud brains (panel opens at once with title and loading state, spoken intro while the page is written, page streams in, later sentences light up its parts). Decisions 2-4 take the recommendations: over the middle of the front window's display, leaves 3 s after the voice, keeps the small dim title. Names in the body are from before ADR 0038's registry: Question.canvas is now TurnFacts.cloud, and CanvasCapability is offered only for a cloud brain (MorseAgent/Capabilities/)." | 2026-12-08 | ui, pipeline |
| [0037](0037-the-wake-word-is-the-assistant-s-and-each-action.md) | The wake word is the assistant's, and each action has its own key the user sets | Superseded by 0066; replaces 0024; extends 0020, 0035; extended by 0038, 0040, 0051, 0056; "Savi accepted on 2026-12-09, all six calls as recommended, with one change: no one-time pill hint for the assistant key (minimal UI); the Assistant page names the key instead. Built in this PR." | 2026-12-09 | pipeline, ui, privacy |
| [0038](0038-the-brain-picks-what-to-do-inside-a-turn-from-a.md) | The brain picks what to do inside a turn, from a registry of capabilities; show by inline tags, do by tool calls | Superseded by 0055; extends 0023, 0036, 0037; extended by 0042, 0043, 0057; "Savi accepted on 2026-12-09, all three calls as recommended: the brain decides (show by tags, do by tools, a registry); actions only for brains that pass the must-not-act evals, so cloud only for now; sending, buying, deleting or typing into another app asks first, opening an app, a timer and a search don't. The cloud must-not-act run (bench_cloud.py) is still pending on his keys. Stage 1 built: marks, the board and the canvas are modules (`MorseAgent/Capabilities/`) behind `Capability` (`MorseModels/Capability.swift`); the prompt and the parser come from them, checked byte for byte against the prompts and 345 recorded replies from before (`evals/assistant/`)." | 2026-12-09 | pipeline, performance, privacy |
| [0039](0039-cloud-brains-draw-rich-pages-on-the-canvas-by-de.md) | Cloud brains draw rich pages on the canvas by default, in a wider sandbox that still loads and runs nothing | Superseded by 0055; extends 0036; extended by 0042; "Accepted 2026-12-10 with the docs catch-up: built (#121) and extended by ADR 0042, which Savi accepted on 2026-12-09; its brief v3 replaced the brief text. Names in the body are from before ADR 0038's registry: AssistantPrompt.cloud and AssistantPrompt.system are now AssistantPrompt.core plus each available capability's section (AssistantPrompt.instructions); AssistantPrompt.canvas is CanvasCapability.brief(page:), in MorseAgent/Capabilities/CanvasBrief.swift; Question.canvas is TurnFacts.cloud, and CanvasCapability is available only for a cloud brain, BoardCapability only for one on this Mac." | 2026-12-09 | ui, pipeline |
| [0040](0040-a-conversation-keeps-a-few-turns-in-memory-liste.md) | A conversation keeps a few turns in memory, listens briefly after each answer, and ends on a closer, a timeout or a new app | Accepted; extends 0023, 0026, 0027, 0035, 0036, 0037; extended by 0044, 0052, 0053, 0054, 0055, 0056, 0058 | 2026-12-09 | privacy, speech, pipeline, ui, performance, network |
| [0041](0041-the-board-and-the-canvas-are-one-glass-panel-siz.md) | The board and the canvas are one glass panel, sized to fit, in the system's light or dark | Accepted; extends 0036; extended by 0055, 0061; "Savi picked direction B (canvas on glass) on 2026-12-09, asking for more glass and the panel sized to fit." | 2026-12-09 | ui |
| [0042](0042-cloud-canvases-draw-the-thing-itself-in-a-semant.md) | Cloud canvases draw the thing itself in a semantic palette now, and can ask for one generated illustration later from a provider the user picks | Accepted; extends 0039, 0038; extended by 0055; "Savi accepted call 1 on 2026-12-09 (canvas brief v3 with semantic colors first). Calls 2 and 3 (the image capability and its providers) are deferred until brief v3 is live; decision 2 stays a proposal until then. No paid bench runs for now: he tests live. Decision 1 is built (brief v3, CanvasTheme hues, tests)." | 2026-12-09 | ui, pipeline, privacy |
| [0043](0043-the-assistant-s-first-actions-open-an-app-set-a.md) | The assistant's first actions open an app, set a timer and search the web with Exa, as tool calls, only for brains that pass the must-not-act evals | Accepted; extends 0038; extended by 0057, 0069 | 2026-12-09 | pipeline, privacy |
| [0044](0044-morse-cancels-its-own-echo-with-an-on-mac-model.md) | Morse cancels its own echo with an on-Mac model in conversations on speakers | Accepted; extends 0040 | 2026-12-09 | speech, privacy, performance, dependencies, pipeline |
| [0045](0045-code-editors-give-the-project-of-the-file-their.md) | Code editors give the project of the file their front window shows | Accepted; extends 0019; "Accepted by Chief on 2026-12-10 under Savi's delegation of engineering and merge calls; Savi may overrule." | 2026-12-10 | text, pipeline, privacy |
| [0046](0046-the-assistant-s-turn-timings-are-kept-on-the-mac.md) | The assistant's turn timings are kept on the Mac while history is | Accepted; extends 0006, 0013, 0035; "Savi accepted on 2026-12-10, through the Chief session: \"accept 0046\"." | 2026-12-10 | performance, privacy, storage |
| [0047](0047-releases-and-the-update-feed-live-in-the-minor-i.md) | Releases and the update feed live in the minor-inventions org | Accepted; extends 0010; extended by 0059 | 2026-12-11 | release |
| [0048](0048-copies-of-the-release-keys-live-in-a-github-envi.md) | Copies of the release keys live in a GitHub environment only `main` can use | Accepted; extends 0015; extended by 0059, 0067, 0073, 0083 | 2026-12-11 | release, process |
| [0049](0049-starter-phrases-and-cleanup.md) | Filter starter phrases and protect code in cleanup | Proposed; extends 0005 | 2026-12-11 | text, cleanup, pipeline |
| [0050](0050-keep-interrupted-dictation-on-this-mac.md) | Keep interrupted dictation on this Mac | Proposed; extends 0013, 0016 | 2026-12-11 | privacy, storage, pipeline |
| [0051](0051-local-dictation-trials.md) | Keep dictation trials local and deliver takes in order | Proposed; extends 0037 | 2026-12-11 | pipeline, privacy, speech |
| [0052](0052-choose-an-assistant-model-by-connection-and-mode.md) | Choose an assistant model by connection and model ID | Proposed; extends 0026, 0040; extended by 0053, 0054, 0058, 0077 | 2026-12-13 | network, privacy, storage, pipeline |
| [0053](0053-ask-an-installed-antigravity-agent-by-voice.md) | Ask an installed Antigravity agent by voice | Proposed; extends 0026, 0040, 0052; extended by 0054 | 2026-12-13 | network, dependencies, privacy, storage, pipeline |
| [0054](0054-ask-the-installed-claude-code-agent-by-voice.md) | Ask the installed Claude Code agent by voice | Proposed; extends 0026, 0040, 0052, 0053; extended by 0057 | 2026-12-13 | network, dependencies, privacy, storage, pipeline |
| [0055](0055-morse-points-and-draws-beside-what-you-point-at.md) | Morse points and draws beside what you point at | Proposed; replaces 0036, 0038, 0039; extends 0025, 0028, 0032, 0040, 0041, 0042; extended by 0056, 0069 | 2026-12-14 | ui, pipeline, privacy, network |
| [0056](0056-walkthroughs-check-one-step-at-a-time.md) | Walkthroughs check one step at a time | Proposed; extends 0025, 0026, 0037, 0040, 0055; extended by 0069 | 2026-12-14 | ui, pipeline, privacy, network |
| [0057](0057-reviewed-coding-tasks-and-project-notes-stay-und.md) | Reviewed coding tasks and project notes stay under your control | Proposed; extends 0013, 0038, 0043, 0054; extended by 0058 | 2026-12-14 | ui, pipeline, privacy, storage, network |
| [0058](0058-stream-codex-answers-and-review-edits-on-the-mac.md) | Stream Codex answers and review edits on the Mac | Proposed; extends 0026, 0040, 0052, 0057; extended by 0069 | 2026-12-14 | network, dependencies, privacy, pipeline, ui |
| [0059](0059-morse-builds-signed-opt-in-betas-from-main.md) | Morse builds signed opt-in betas from main | Proposed; extends 0010, 0047, 0048; extended by 0067, 0068, 0073, 0082, 0083 | 2026-12-14 | release, network, process |
| [0060](0060-builds-for-savi-s-macs-are-made-and-signed-on-th.md) | Builds for Savi's Macs are made and signed on the check host | Accepted; extends 0015 | 2026-12-14 | release, process |
| [0061](0061-one-design-system-tokens-and-shared-parts-in-loo.md) | One design system: tokens and shared parts in Look, checked by just guards | Superseded by 0078; extends 0011, 0031, 0041; extended by 0062, 0063, 0064, 0065, 0066, 0069, 0070, 0072, 0074, 0075, 0077; "Savi approved the design system direction on 2026-12-14 (relayed by the coordinator), after reviewing the design-system artifact with its audit and before/after drawings. ADR 0078 carries forward every rule except the typeface." | 2026-12-14 | ui, brand |
| [0062](0062-one-window-surface-a-flush-sidebar-an-integrated.md) | One window surface: a flush sidebar, an integrated title row and near-neutral paper | Superseded by 0063; replaces 0007; extends 0061; "Savi picked option B (near-neutral paper) from the two surfaces drawn in the design-system artifact on 2026-12-14 and asked for the migration." | 2026-12-14 | ui, brand |
| [0063](0063-a-quieter-history-window-and-a-distinct-speaking.md) | A quieter history window and a distinct speaking pill | Superseded by 0064; replaces 0062; extends 0031, 0061; "Savi chose to remove search and approved the wordmark below the controls and full-halo speaking glass on 2026-12-14." | 2026-12-14 | ui, brand |
| [0064](0064-the-speaking-pill-follows-the-sound-of-morse-s-v.md) | The speaking pill follows the sound of Morse’s voice | Superseded by 0065; replaces 0063; extends 0031, 0061; "Savi asked to keep animated bars for both voices instead of the text face on 2026-12-14." | 2026-12-14 | ui, brand |
| [0065](0065-the-dot-shows-whose-voice-drives-the-bars.md) | The dot shows whose voice drives the bars | Superseded by 0066; replaces 0004, 0064; extends 0011, 0031, 0061; "Savi chose the left dot for input and right dot for Morse after reviewing the timer-free hover design." | 2026-12-14 | ui, brand |
| [0066](0066-one-dot-for-every-listening-mode.md) | One dot for every listening mode | Superseded by 0072 0074; replaces 0037, 0065; extends 0011, 0031, 0061; extended by 0069, 0070; "Savi asked to remove the second question dot after seeing it on a woken take." | 2026-12-14 | ui, brand |
| [0067](0067-betas-build-on-savi-s-own-macs-as-self-hosted-ru.md) | Betas build on Savi's own Macs, as a runner user of their own | Superseded by 0073; extends 0059, 0048; extended by 0068 | 2026-12-14 | release, process |
| [0068](0068-betas-build-only-when-asked-on-a-runner-set-up-b.md) | Betas build only when asked, on a runner set up by one script | Superseded by 0082; extends 0059, 0067; extended by 0073, 0083; "The runner, its morsebeta user and scripts/beta-runner-setup.sh are gone: ADR 0073 builds betas on GitHub's hosted xcode-27 runner. The on-demand trigger and publishing rules below still hold." | 2026-12-14 | release, process |
| [0069](0069-morse-control-acts-in-a-visible-session.md) | Morse Control acts in a visible session | Proposed; extends 0025, 0043, 0055, 0056, 0058, 0061, 0066; extended by 0071 | 2026-12-14 | pipeline, privacy, permissions, dependencies, network, ui, release |
| [0070](0070-the-morse-app-icon-uses-the-control-companion.md) | The Morse app icon uses the Control companion | Superseded by 0072; replaces 0011; extends 0061, 0066 | 2026-12-15 | ui, brand |
| [0071](0071-cua-delivers-control-actions.md) | Cua delivers Control actions and Morse checks the target | Proposed; extends 0069 | 2026-12-15 | pipeline, permissions, dependencies, privacy, ui |
| [0072](0072-morse-uses-the-companion-across-its-icons.md) | Morse uses the companion across its icons | Superseded by 0075; replaces 0066, 0070; extends 0031, 0061; extended by 0074 | 2026-12-15 | ui, brand |
| [0073](0073-betas-and-checks-build-on-github-s-free-macs-now.md) | Betas and checks build on GitHub's free Macs now that Morse is public | Accepted; replaces 0067; extends 0059, 0068, 0048; extended by 0076, 0079, 0080, 0082 | 2026-12-15 | release, process |
| [0074](0074-one-glass-morse-window-for-history-and-settings.md) | One glass Morse window for history and settings | Accepted; replaces 0066; extends 0061, 0072; extended by 0078; "Savi approved Settings in the main window and chose More glass after comparing both finishes on 2026-12-15." | 2026-12-15 | ui, brand, storage |
| [0075](0075-the-companion-stays-beside-the-voice-cues.md) | The companion stays beside the voice cues | Proposed; replaces 0072; extends 0031, 0061 | 2026-12-15 | ui, brand |
| [0076](0076-app-timers-take-a-sleeper-so-tests-move-time-by.md) | App timers take a Sleeper so tests move time by hand | Accepted; extends 0073 | 2026-12-15 | process, performance |
| [0077](0077-choose-models-by-task-and-clean-text-with-a-chat.md) | Choose models by task and clean text with a ChatGPT plan or on this Mac | Proposed; extends 0003, 0008, 0009, 0014, 0052, 0061 | 2026-12-15 | ui, cleanup, privacy, storage, network, dependencies |
| [0078](0078-use-allo-throughout-morse.md) | Use Allo throughout Morse | Accepted; replaces 0061; extends 0074; "Savi chose Allo throughout Morse after comparing native Mac captures with SF Pro and with Allo on headings alone. All token, shared component, motion and guard rules from ADR 0061 remain binding." | 2026-12-15 | ui, brand, dependencies |
| [0079](0079-without-savi-s-signing-identity-the-pre-push-hoo.md) | Without Savi's signing identity the pre-push hook runs the unsigned check | Superseded by 0080; extends 0073 | 2026-12-15 | release, process |
| [0080](0080-pull-requests-are-checked-on-ci-only-in-parallel.md) | Pull requests are checked on CI only, in parallel jobs | Accepted; replaces 0079; extends 0073 | 2026-12-15 | process, release |
| [0081](0081-agents-get-a-short-root-file-rules-live-in-check.md) | Agents get a short root file, rules live in checks, and skills are commands | Accepted | 2026-12-15 | process |
| [0082](0082-betas-ship-after-every-merge-that-changes-the-ap.md) | Betas ship after every merge that changes the app | Accepted; replaces 0068; extends 0059, 0073; "Asked for by the maintainer on 2026-12-15: betas should follow merges the way Snip Snap's do." | 2026-12-15 | release, process |
| [0083](0083-stable-releases-publish-a-tested-beta-again-from.md) | Stable releases publish a tested beta again, from GitHub, with no Mac involved | Accepted; replaces 0015; extends 0048, 0059, 0068 | 2026-12-15 | release, process |
<!-- adr-index:end -->
