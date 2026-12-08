# Morse docs

Every doc in the repo, what it's for, and when to read it. Add a line here in the same PR
that adds a doc.

## Start here

| Doc | What it's for | Read it when |
|---|---|---|
| [README.md](../README.md) | What Morse is, how to install and use it, how to build it | First |
| [AGENTS.md](../AGENTS.md) | Commands, code layout and the rules for working on Morse. `CLAUDE.md` links to it | Before changing any code |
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
| [RELEASING.md](RELEASING.md) | One-time signing setup, and the steps to cut a release | Before running `just release` |
| [troubleshooting.md](troubleshooting.md) | For users: permissions, the mic, the key, paste not working | When Morse won't listen or paste |
| [qa/compat-matrix.md](qa/compat-matrix.md) | Which apps dictation works in, what was tested how, bugs found, hand tests | Before a release, or a change to pasting, places or password handling |
| [quality/scoreboard.md](quality/scoreboard.md) | Speed and accuracy, one row per release, and the budgets `just scoreboard` holds them to | Before a release, or to see if a change made Morse slower or less accurate |
| [adr/](adr/) | Decisions, one per file (index below) | Before changing anything a decision covers |
| [research/cleanup-latency.md](research/cleanup-latency.md) | Where cleanup's time goes, measured against OpenAI | Before working on cleanup speed |
| [research/hex-comparison.md](research/hex-comparison.md) | Hex, the closest open-source dictation app, compared with Morse, and what's worth taking from it | Before borrowing from Hex, or planning paste, cleanup or word-list work |
| [research/model-providers.md](research/model-providers.md) | Which speech, language and voice providers Morse could support, by API shape | Before adding a provider |
| [research/repo-structure.md](research/repo-structure.md) | How the repo's shape and tooling compare with hex and other agent-built repos, what trips agents up here, and a ranked list of fixes with five ready-to-start briefs | Before changing the gate, the hooks, AGENTS.md or the skills, or splitting a hot file |
| [research/speech-providers.md](research/speech-providers.md) | Parakeet against Deepgram and newer local speech models, measured on one Mac; what LiveKit is for | Before adding a speech engine, or planning the assistant or a remote stage |
| [brand/](brand/) | The mark as SVG and the wordmark as PNG, drawn by `just brand` | When you need the logo |

## Elsewhere

| Doc | What it's for | Read it when |
|---|---|---|
| [.agents/skills/README.md](../.agents/skills/README.md) | The dev workflow skills (grill-me, to-spec, tdd, pr, …) | Before starting a feature, bug or design |
| [evals/](../evals/) | Test sets for `just eval`: what `say` speaks and the expected text | Before changing the pipeline or a word list |

## Decisions (ADRs)

| ADR | Decision | Status |
|---|---|---|
| [0001](adr/0001-native-swift.md) | Native Swift, not Tauri/Rust | Accepted |
| [0002](adr/0002-mit-license.md) | MIT license | Accepted |
| [0003](adr/0003-cleanup-network-call.md) | Cleanup is Morse's first network call: one switch, off by default | Accepted; extended by 0008 and 0009 |
| [0004](adr/0004-bottom-pill.md) | A pill at the bottom of the screen, always there | Accepted |
| [0005](adr/0005-text-stages.md) | The text half of the pipeline is a short list of fixed stages | Accepted |
| [0006](adr/0006-latency-trace.md) | How Morse measures latency | Accepted |
| [0007](adr/0007-brand-in-content.md) | Native chrome, Morse's own look in the content | Accepted |
| [0008](adr/0008-text-to-cloud-language-model.md) | Which cloud language models cleanup may send text to | Accepted |
| [0009](adr/0009-fast-cleanup.md) | Fast cleanup: a latency budget, and how the stage meets it | Step 1 accepted; later steps proposed |
| [0010](adr/0010-update-checks.md) | Morse checks for updates once a day | Accepted |
| [0011](adr/0011-visual-language.md) | One dot and one dash: the mark, icon and menu bar states | Accepted |
| [0012](adr/0012-speech-provider-layer.md) | Speech in and out are plug-ins; cloud ones are bring-your-own-key, straight from the Mac; LiveKit later | Proposed |
| [0013](adr/0013-local-history.md) | Local history; the privacy line is "what you say stays on your Mac" | Accepted; replaces "never log or store what the user said" |
| [0014](adr/0014-pinned-model-downloads.md) | Speech models come from a fixed commit, checked against hashes Morse ships | Accepted |

A new ADR takes the next number, starts with its date and status, and gets a row here.
