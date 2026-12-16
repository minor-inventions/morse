# Morse docs

Every doc in the repo, what it's for, and when to read it. Add a line here in the same PR
that adds a doc.

## Start here

| Doc | What it's for | Read it when |
|---|---|---|
| [README.md](../README.md) | What Morse is, how to install it, what it does, privacy in short, how to build it | First |
| [guide.md](guide.md) | For users: every feature and setting, the assistant, Control, coding review, and the full privacy list | When you want to know how something works |
| [development.md](development.md) | Building from source, every `just` recipe, how a dictation moves through the code, where things live | Before your first build |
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
| [adr/README.md](adr/README.md) | Decisions, one per file: when one is required, statuses, numbering, and the index | Before changing anything a decision covers, and before writing one |
| [research/assistant.md](research/assistant.md) | Morse as a voice assistant that answers about the screen and draws on it: prior art, dictation vs question, seeing the screen, local and cloud models, voices, the overlay, privacy, measured numbers, the proposed stages and phases, and every decision for Savi | Before building any part of the assistant (ADRs 0023–0028) |
| [research/assistant-latency.md](research/assistant-latency.md) | Where the assistant's wait goes on Savi's setup: the brain's first token measured, prompt caching checked on OpenAI and Anthropic, Fish Audio's first sound, the early start's saving and cost, and where the slow 10% comes from | Before working on the assistant's speed |
| [research/cleanup-latency.md](research/cleanup-latency.md) | Where cleanup's time goes, measured against OpenAI | Before working on cleanup speed |
| [research/cleanup-models.md](research/cleanup-models.md) | Which local model should clean up dictation: what other projects measured and other apps ship, and Qwen3 1.7B against Qwen3.5 2B, Gemma 4 E4B and Apple's model on Morse's cleanup set | Before changing the local cleanup model |
| [research/model-providers.md](research/model-providers.md) | Which speech, language and voice providers Morse could support, by API shape | Before adding a provider |
| [research/cohere-transcribe.md](research/cohere-transcribe.md) | Cohere Transcribe 2 and Nano against Parakeet on Morse's test sets: accuracy split as the scoreboard does, speed on Core ML, MLX and transformers, memory, noise, what adopting it would take | Before adding or switching a speech engine |
| [research/assistant-locator.md](research/assistant-locator.md) | Pointing exactly: the locator (Accessibility, then text read off the picture) against v2's pixels, Set-of-Mark numbers, a local grounding model and OpenAI's computer-use model, on mock windows and ScreenSpot-Pro's macOS screens; hits, wrong marks, latency; the debug snapshot | Before changing how Morse finds what to point at (ADR 0032) |
| [research/speech-providers.md](research/speech-providers.md) | Parakeet against Deepgram and newer local speech models, measured on one Mac; what LiveKit is for | Before adding a speech engine, or planning the assistant or a remote stage |
| [research/speech-landscape.md](research/speech-landscape.md) | Every cloud speech-to-text and voice provider worth considering, open models on the Mac measured here, LiveKit's lists, a ranked shortlist and the order to add them (ADR 0034) | Before adding a speech provider, a voice, or a local speech model |
| [research/wake-word.md](research/wake-word.md) | Saying "hey Morse" instead of pressing the key: six detector families measured on one Mac, the mic dot, energy, how dictation ends, "Morse" vs "Hey Morse", hand tests | Before building the wake word, or any always-listening feature |
| [research/open-source-and-free-runners.md](research/open-source-and-free-runners.md) | Making the repo public so betas and checks run on GitHub's free `xcode-27` runner: which Xcode each free image has and when 27.3 lands, what it costs, a history scan for secrets and personal details, the beta workflow's settings in public, and a step-by-step path | Before changing repo visibility, where betas build, or adding CI checks on PRs |
| [design/pill-motion.md](design/pill-motion.md) | How the pill moves between states, the [listening meter and speech bubble](adr/0075-the-companion-stays-beside-the-voice-cues.md), Reduce Motion and how to film each transition | Before changing the pill or adding a state to it |
| [design/marks.md](design/marks.md) | The assistant's marks: the look options and the pick, each mark's shape, the motion, timing and the film | Before changing how Morse points or draws, or starting the whiteboard |
| [design/board.md](design/board.md) | The assistant's board and canvas: the tags the brain writes, the look, layouts, motion, when they show, and the films | Before changing how Morse draws a new picture (ADR 0036) |
| [design/system.md](design/system.md) | The design system: Look's tokens and shared parts, how to use them, the literal check, and the link to the full reference | Before building or changing any UI (ADR 0061) |
| [brand/](brand/) | The [companion](adr/0072-morse-uses-the-companion-across-its-icons.md) in all four states as SVG and the wordmark as PNG, drawn by `just brand` | When you need the logo |

## Elsewhere

| Doc | What it's for | Read it when |
|---|---|---|
| [.agents/skills/](../.agents/skills/) | Commands Savi starts by name: `/grill-me`, `/to-spec`, `/to-tickets`, `/concept-loop`, `/release`, `/qa` | Before a feature, a design or a release |
| [evals/](../evals/) | Test sets for `just eval`: what `say` speaks and the expected text | Before changing the pipeline or a word list |

## Decisions (ADRs)

The index of decisions, with status, date and area, is in [adr/README.md](adr/README.md#index),
along with when an ADR is required and how to write one. `scripts/adr-check.sh` writes it.

The dictation proposals cover [starter phrases and cleanup](adr/0049-starter-phrases-and-cleanup.md),
[clipboard recovery and privacy](adr/0050-keep-interrupted-dictation-on-this-mac.md)
and [local recording trials](adr/0051-local-dictation-trials.md).
The [assistant provider proposal](adr/0052-choose-an-assistant-model-by-connection-and-mode.md)
explains model selection, ChatGPT sign-in and how Morse keeps accounts separate.
[Models by task](adr/0077-choose-models-by-task-and-clean-text-with-a-chat.md)
covers plan cleanup, local models, downloads and sign-in checks.
[One glass window](adr/0074-one-glass-morse-window-for-history-and-settings.md)
covers Settings, the sidebar and the menu bar commands.
[Allo in Morse](adr/0078-use-allo-throughout-morse.md) covers the bundled
fonts and how dictations preserve typed characters.
The [Antigravity proposal](adr/0053-ask-an-installed-antigravity-agent-by-voice.md)
explains which text goes to the CLI and how its history differs from Morse history.
The [Claude Code proposal](adr/0054-ask-the-installed-claude-code-agent-by-voice.md)
covers the installed agent’s login, billing, model selection and file mentions.
[Pointing and diagrams](adr/0055-morse-points-and-draws-beside-what-you-point-at.md)
and [walkthroughs](adr/0056-walkthroughs-check-one-step-at-a-time.md) cover what the
assistant can see and when it checks a step. [Coding review](adr/0057-reviewed-coding-tasks-and-project-notes-stay-und.md)
covers sharing files, applying changes and running tests.
[Codex](adr/0058-stream-codex-answers-and-review-edits-on-the-mac.md) covers streaming
and the installed CLI’s ChatGPT login.
The [beta proposal](adr/0059-morse-builds-signed-opt-in-betas-from-main.md)
covers opt-in updates, signing in Actions and the switch that enables publishing.
The [hosted runner decision](adr/0073-betas-and-checks-build-on-github-s-free-macs-now.md)
builds betas and pull request checks on GitHub's free `xcode-27` runner now that the
repository is public, and bans self-hosted runners.
The [Control proposal](adr/0069-morse-control-acts-in-a-visible-session.md)
covers routine commands, previewing suggestions, window identity, provider consent and Cua Driver.
[Control delivery](adr/0071-cua-delivers-control-actions.md) explains why Morse
checks the target on the Mac and uses Cua for input.
