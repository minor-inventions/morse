# Morse docs

Every doc in the repo, what it's for, and when to read it. Add a line here in the same PR
that adds a doc.

## Start here

| Doc | What it's for | Read it when |
|---|---|---|
| [README.md](../README.md) | What Morse is, how to install it, what it does, privacy in short, how to build it | First |
| [guide.md](guide.md) | For users: every feature and setting, the assistant, Do it, and the full privacy list | When you want to know how something works |
| [development.md](development.md) | Building from source, where the `just` recipes are, how MorseDictation turns speech into a paste, where things live | Before your first build |
| [AGENTS.md](../AGENTS.md) | The judgment calls no check makes, and where things are. `CLAUDE.md` links to it. The checked rules are in `scripts/guards.sh` and the other checks `scripts/check.sh` runs | Before changing any code |
| [CONTRIBUTING.md](../CONTRIBUTING.md) | How outside contributors can help | Before opening an issue or PR |
| [SCOPE.md](../SCOPE.md) | What's being built now, next, and not at all | Before proposing a feature |
| [.out-of-scope/](../.out-of-scope/README.md) | Ideas we've said no to, one file each, with why | Before proposing a feature |
| [VISION.md](../VISION.md) | Where Morse is going: dictation, then "show me", then "do it" | To understand the long game |
| [SECURITY.md](../SECURITY.md) | How to report a vulnerability privately | When you find one |

## In docs/

| Doc | What it's for | Read it when |
|---|---|---|
| [PLAN.md](PLAN.md) | The plan from 2026-11-23: research, stack, the four weeks, risks. A status section at the top says what has shipped | To see where the roadmap stands |
| [security/threat-model.md](security/threat-model.md) | What an attacker or a careless bug could do through each permission, file, key and dependency; what stops it; the privacy promise checked against the code; ranked briefs for what's open | Before touching permissions, the clipboard, keys, history, downloads, updates or releases |
| [check-host.md](check-host.md) | Running `just run`, `snapshots`, `live-test` and `install` on another Mac of yours over SSH: setup, signing, grants | Before `just check-host-setup`, or when something runs somewhere unexpected |
| [RELEASING.md](RELEASING.md) | How betas and stable releases build and publish on GitHub, and where the keys are | Before running `just beta` or `just stable` |
| [troubleshooting.md](troubleshooting.md) | For users: permissions, the mic, the key, paste not working | When Morse won't listen or paste |
| [qa/compat-matrix.md](qa/compat-matrix.md) | Which apps dictation works in, what was tested how, bugs found, hand tests | Before a release, or a change to pasting, places or password handling |
| [quality/scoreboard.md](quality/scoreboard.md) | Speed and accuracy, one row per release, and the budgets `just scoreboard` holds them to | Before a release, or to see if a change made Morse slower or less accurate |
| [adr/README.md](adr/README.md) | The few decisions that are hard to reverse, why each was made, and when to write one | Before changing what one covers (`scripts/adr-check.sh` says), and before writing one |
| [research/intent.md](research/intent.md) | Local request classification, capability checks, training data and evaluation results | Before changing assistant routing |
| [research/mail-search.md](research/mail-search.md) | Can Morse find a message in Apple Mail without Full Disk Access: Spotlight measured from a signed build (no Mail results), outside reports, which route Milestone 3 should take, and the AppleScript timings still to measure | Before building Mail search or replies |
| [research/assistant.md](research/assistant.md) | History (Ask was removed once Do it replaced it): Morse as a voice assistant that answers about the screen and draws on it: prior art, dictation vs question, seeing the screen, local and cloud models, voices, the overlay, privacy, measured numbers, the proposed stages and phases, and every decision for Savi | Before building any part of the assistant |
| [research/assistant-latency.md](research/assistant-latency.md) | Historical (before the 2026-12-16 cuts): where the assistant's wait went on Savi's setup: the brain's first token measured, prompt caching checked on OpenAI and Anthropic, Fish Audio's first sound, the early start's saving and cost, and where the slow 10% comes from | Before working on the assistant's speed |
| [research/cleanup-latency.md](research/cleanup-latency.md) | Where cleanup's time goes, measured against OpenAI | Before working on cleanup speed |
| [research/cleanup-models.md](research/cleanup-models.md) | Which local model should clean up dictation: what other projects measured and other apps ship, and Qwen3 1.7B against Qwen3.5 2B, Gemma 4 E4B and E2B, and Apple's model on Morse's cleanup set, before and after the local check was fixed, E2B on spoken self-corrections, and what reading its instructions once saves | Before changing the local cleanup model or its check |
| [research/local-control-picker.md](research/local-control-picker.md) | Whether Gemma 4 E2B can pick the one control a short request means, on made-up screens: right picks, wrong presses and time against matching names | Before letting a local model press anything |
| [research/computer-use-direction.md](research/computer-use-direction.md) | What to improve in Do it: the planner's own picking score, what Skyfall's and Microsoft's training took, app routes against the screen, Skydive and macOS 27.3 | Before training a local model or choosing what Do it learns next |
| [research/request-datasets.md](research/request-datasets.md) | Public data on what people ask a computer to do, its terms, and how Morse handles 150 such phrases | Before writing a Do it test set or training on requests |
| [research/model-providers.md](research/model-providers.md) | Which speech, language and voice providers Morse could support, by API shape | Before adding a provider |
| [research/cohere-transcribe.md](research/cohere-transcribe.md) | Cohere Transcribe 2 and Nano against Parakeet on Morse's test sets: accuracy split as the scoreboard does, speed on Core ML, MLX and transformers, memory, noise, what adopting it would take | Before adding or switching a speech engine |
| [research/assistant-locator.md](research/assistant-locator.md) | History (the locator went with Ask): pointing exactly: the locator (Accessibility, then text read off the picture) against v2's pixels, Set-of-Mark numbers, a local grounding model and OpenAI's computer-use model, on mock windows and ScreenSpot-Pro's macOS screens; hits, wrong marks, latency; the debug snapshot | Before changing how Morse finds what to point at |
| [research/speech-providers.md](research/speech-providers.md) | Parakeet against Deepgram and newer local speech models, measured on one Mac; what LiveKit is for | Before adding a speech engine, or planning the assistant or a remote stage |
| [research/speech-landscape.md](research/speech-landscape.md) | Every cloud speech-to-text and voice provider worth considering, open models on the Mac measured here, LiveKit's lists, a ranked shortlist and the order to add them | Before adding a speech provider, a voice, or a local speech model |
| [research/wake-word.md](research/wake-word.md) | History (Morse dropped the wake word on 2026-12-16): saying "hey Morse" instead of pressing the key, six detector families measured on one Mac, the mic dot, energy, how dictation ends | Before any always-listening feature |
| [research/open-source-and-free-runners.md](research/open-source-and-free-runners.md) | Making the repo public so betas and checks run on GitHub's free `xcode-27` runner: which Xcode each free image has and when 27.3 lands, what it costs, a history scan for secrets and personal details, the beta workflow's settings in public, and a step-by-step path | Before changing repo visibility, where betas build, or adding CI checks on PRs |
| [design/pill-motion.md](design/pill-motion.md) | How the pill moves between states, the listening meter, the assistant's chat card, Reduce Motion and how to film each transition | Before changing the pill or adding a state to it |
| [design/visual-answers.md](design/visual-answers.md) | Visual answer routing, rendering, interaction and storage | Before adding diagrams or charts to assistant replies |
| [design/marks.md](design/marks.md) | The marks guide mode draws: the look options and the pick, each mark's shape, the motion, and when marks show and go | Before changing how Morse points or draws |
| [design/system.md](design/system.md) | The design system: Look's tokens and shared parts, how to use them, the literal check, and the link to the full reference | Before building or changing any UI |
| [brand/](brand/) | The companion in all four states as SVG and the wordmark as PNG, drawn by `just brand` | When you need the logo |

## Elsewhere

| Doc | What it's for | Read it when |
|---|---|---|
| [iPhone](../iPhone/README.md) | Local voice control experiment, permissions and test coverage | Before working on the iPhone app or its Live Activity |
| [.agents/skills/](../.agents/skills/) | Commands a person starts by name: `/grill-me`, `/to-spec`, `/to-tickets`, `/concept-loop`, `/release`, `/qa` | Before a feature, a design or a release |
| [evals/](../evals/) | Test sets for `just eval`: what `say` speaks and the expected text; `decisions/`, the decision model's labelled checks for `just decide-eval`; `looks/`, when a text answer should ask to see the screen | Before changing the pipeline, a word list or the decision rules |

## Decisions (ADRs)

[adr/README.md](adr/README.md) keeps the few decisions the code can't explain by itself:
hard to reverse, surprising without context, and the result of a real trade-off; the
files beside it are those decisions. What Morse promises users, including everything that leaves the Mac, is in
[guide.md](guide.md); the checked rules are in `scripts/guards.sh` and the tests.
