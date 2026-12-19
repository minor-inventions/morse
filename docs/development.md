# Developing Morse

Building Morse from source, where the `just` recipes are, how a dictation flows through the code, and
where things live. The rules for changing code are in [AGENTS.md](../AGENTS.md); every
other doc is listed in [README.md](README.md).

## Build it

You need macOS 15 or later on Apple Silicon, Xcode 27.1 or later, and:

```bash
brew install xcodegen just
```

```bash
xcodebuild -downloadComponent MetalToolchain
```

The second is Apple's Metal compiler (about 840 MB), which builds the GPU code Cohere Nano
runs on (MLX).

```bash
just run
```

The checks run on GitHub, on every pull request: formatting and the guards, the unit tests
and an unsigned app build, as three jobs at once; a pull request that changes docs alone
skips the tests and the build, and one that changes only the app, its packages and docs skips
the scripts' own tests (`scripts/checks-scope.sh`). A pull request merges through the
merge queue (`gh pr merge --auto --squash`), which runs every check on exactly the commit that
will land on main and merges only if they pass; a push to main runs no checks, only the beta
and the cache warmer below. Nothing runs before a push. `just test` gives quick feedback while
you work, and `just check` runs everything CI runs on this Mac, at background priority so it
stays usable (`just check static` for the quick part, `--unsigned` without a signing
identity).

CI compiles only what a change touched: a push to main that changes code saves a build of the
tests and the app, with our own code compiled from scratch (`.github/workflows/warm.yml`).
The workflow checks that GitHub saved each completed stage under that commit's cache key.
A missing save appears in the job summary and fails the run. Any failure opens a GitHub
issue linking to the run. Merges and betas don't wait for it. Pull requests and the merge
queue start from the newest saved build,
with every file's time set by its git history so unchanged code isn't rebuilt
(`.github/actions/check-stage`, `scripts/ci-mtimes.py`). A change to `Package.swift` or
`project.yml` builds all of our own code again, which `scripts/guards.sh` keeps named
`Morse*` or `morse-*`; a change to the third-party packages or the products we use of them
(`scripts/package-pins.sh`) builds everything again, keeping only the package downloads.

The test and build job summaries report which object files survived the build. **Warm** means
CI reused both package and Morse objects. **Our code only** means only package objects
survived. **Everything** means no package objects survived. An unexpected full rebuild
raises a warning. Failed stages report **incomplete**.

`just run` generates `Morse.xcodeproj` from `project.yml`, builds a signed Debug app and
launches it. The project defaults to the maintainers' Apple Development team (`7V37E9XS66`). To run
your own build, set `DEVELOPMENT_TEAM` in `project.yml` to your team and use a matching
Apple Development identity. Use the same identity across builds to keep macOS Microphone
and Accessibility grants.

Every build made here is **Morse Dev** (`Morse Dev.app`, bundle id `fyi.savi.morse.dev`,
process `Morse Dev`), a separate app from the downloaded Morse (`fyi.savi.morse`), so each
keeps its own privacy switches (ADR 0088). It has its own preferences, Keychain items and
`~/Library/Application Support/Morse Dev` folder. On its first start it copies Morse's
settings, history and words, once; API keys and ChatGPT sign-ins don't come over, so enter
them again in Settings. When Morse is running, Dev opens without global shortcuts,
a key listener or a pill. To use Dev’s shortcuts again, start it with Morse closed.
Opening Morse still quits Dev. Snapshots and films draw the pill and key labels with
input and the mic off, including the hands-free example. The live runners
(`live-test`, `live-test-release`, `live-do`, `do-suite`) need exclusive shortcuts
and stop if Morse is running on the test Mac.

For unattended pill frames use `just snapshots <folder> MORSE_SNAPSHOT_FILM=only`.
The helper opens Dev in the background. Full stills, popovers, sheets and window
traces use native windows and can change focus. Run those only on a free desktop.

For a signed startup check, `just run --here MORSE_SNAPSHOT_FILM=only` without a
snapshot folder opens Debug in the background with input off and skips the pill,
recording and speech model preparation. Quit Morse Dev after the check.

Only `scripts/release.sh` builds Morse, and it refuses to ship Morse Dev. Tools run from the repo
(`just eval --cleanup`, `just do`) read Morse Dev's settings and keys once it has run on this
Mac, Morse's before that. If a switch is on but Morse still says no, Allow… clears its own
entry and opens the page with the drag panel (`PrivacyEntry`, `PrivacyHelper`).
`MORSE_SNAPSHOT_PRIVACY=1 just snapshots <folder>` opens Screen Recording for real and
pictures the panel beside System Settings. Debug builds transcribe 2–4× slower, so for daily
use run `just install`, which puts a Release build in /Applications as `Morse Dev.app`.

`just` lists every recipe, and each one's comment in the `justfile` says what it does and
its options.

## How a dictation works

```
key down  → record (16 kHz mono, MorseAudio)
key up    → too quiet? stop here: silence never reaches a model
          → Parakeet on the Neural Engine, listening for your words (MorseSpeech, FluidAudio),
            or Cohere Nano on the GPU if you picked it (MorseSpeech, MLX), its numbers
            written back the way you said them ("2 minutes" → "two minutes")
          → spelling: starter words, project names, learned fixes, your words
          → text rules like localhost:3000 (terminals, editors, AI chats only)
          → optional cleanup and reply checks
          → check the starting process before sending ⌘V (MorseDictation)
```

`MorseDictation` runs everything from the audio to the text, and both the app and `just eval`
use it. Earlier builds measured about 230–265 ms from release to paste without cleanup.
The feature owns the cleanup prompt, when to send it, backup requests and checks on
the answer. MorseModels owns the connections, credentials and provider wire formats.
The stages and their order are in `Packages/MorseKit/Sources/MorseDictation/Pipeline.swift`.
Each dictation is traced from key release to ⌘V in `MorseAudio/Trace.swift`: span names and
milliseconds, never text.

## Where things live

- `App/`: the thin Mac app (menu bar, pill, Settings, hotkey). `App/AppModel/` hosts
  dictation and connects the keys, permissions, pill and history to
  `MorseShell/Dictation/DictationSession.swift`. The session runs each take, checks
  privacy and routes the result to the chat draft or the original app. `App/Do/` wires ⌃⇧Space to the agent: push-to-talk, its capsule and countdown,
  Settings → Assistant → Computer use.
- `Packages/MorseKit/Sources/MorseDo/` is the computer-use agent behind ⌃⇧Space: the line
  command grammar and its streaming parser, the planner's turn, the run, the dry run, the
  live executor (Background mode through Cua Driver, Drive mode with real input, `open`) and
  the safety gate before it (ADR 0087). `AgentSession` is one request in the app, and `PushToTalk` the key's take before it. `just do --dry-run --text "…"`
  runs it from a terminal, `--live`/`--drive` carry it out.
- `Packages/MorseKit/Sources/MorseDecide/` answers the assistant's quick typed checks (was
  that said to Morse, which thing, did the step work, is it risky, is the plan stale): rules
  from Accessibility first, then the decision model if the user picks one (OpenAI or OpenRouter).
  `just decide-eval` scores them on `evals/decisions/`. The agent's safety gate asks it
  whether a step is risky. To score an OpenRouter model, pass
  `--backend openrouter --model <id>` with `OPENROUTER_API_KEY` in the environment.
  This sends the labelled cases and their synthetic pictures and can incur charges.
  Setting the key alone never starts an OpenRouter evaluation.
- `Packages/MorseKit/`: all the logic, split into targets that test without the app.
  `Packages/MorseKit/Package.swift` lists them and what depends on what, in layers: shared
  services (models and sign-ins, speech, voice, audio, keys, the screen, drawing), which
  know nothing about any feature; features (dictation, the assistant), which use services
  and never each other. `MorseShell` connects both features and owns take privacy,
  the shared pill, history, insights, setup and updates. Speech engines own their transcript
  types and vocabulary matching. Dictation decides which words and code rules to apply. `scripts/boundaries.py` checks the layers in `just check`.
- `evals/`: test sets for `just eval`, `evals/decisions/` for `just decide-eval` and
  `evals/do/` for `just do-suite`.
- `scripts/`: the release script, the live test, the drawing of the mark, and the
  checks (`check.sh` and the guards it runs).
- `docs/`: the plan, decisions and research. Start at [docs/README.md](README.md).

## Tests and evals

`just test --filter ClaudeCLI` exercises the Assistant prototype offline. Tests inject a
fake executable, temporary home and synthetic launch environment. The Claude Code
connection runs [`claude auth status`](https://code.claude.com/docs/en/cli-reference)
with closed stdin at discovery and before each observation is sent. The picker shows
the sign-in method reported by Claude Code. A saved login and an API key can coexist
when the CLI identifies the key as active. Morse does not read credential files or
initiate login. An unsuccessful status check, an unknown method or a change in the
reported identity stops the request before the next text or image is written.

Model discovery sends no task. Each new streaming process must agree with the status
check on provider and compatible authentication sources. A first-party Claude.ai
login can omit both source fields in the session when the email matches the status
check, neither side reports a key and there is no conflicting credential or custom
endpoint in the launch environment. An explicit null, `none` or unknown token source
cannot establish this login. Morse also checks hook policy,
tool servers and the selected model. These are separate checks. They cannot detect a
change hidden behind identical metadata or prove which account will be charged.

An explicit Assistant request starts a child on its first observation. It keeps the
conversation in one private working directory across turns. A refused step or correction
that interrupts a reply discards that stream before the next look. The child receives the
fixed grammar as an argument and task text, controls, corrections and optional JPEG on
stdin. Morse reads streamed commands and owns Guide, Drive, permissions and execution.
Completion, failure or cancellation closes the pipes and removes the temporary directory.
There is no standby process, Cleanup or Decisions adapter. Latency and eligibility for
automatic calls are unverified.

The installed app follows the configured Beta update channel, including on restart.
A build number cannot distinguish Beta from Stable. Leaving Beta cancels discovery
and requests, clears the active account and catalog from Morse and keeps the saved
model name for a future review. The CLI’s sign-in is unchanged. A standalone Debug
build of Morse Dev also offers this connection. Release builds with the Dev bundle ID,
companions, snapshots and live-test runs skip it. Morse looks for an executable at
`~/.local/bin/claude`, `/opt/homebrew/bin/claude`, `/usr/local/bin/claude`, then
`~/.local/share/mise/installs/claude/latest/claude`. It never searches the shell path.
The first match stays pinned until restart or leaving Beta. Rejoining discovers the\nexecutable again. Loading models is explicit. Each new task
omits earlier chat, including the text of a completed task when answering a question.
The provider and model choice are stored separately from the Anthropic API connection.
After a restart, the model needs a fresh catalog and confirmation. Tests inject their
own installation roots.

For an isolated smoke test of the Debug Morse Dev executable, run
`just snapshots /tmp/morse-trial --here MORSE_SNAPSHOT_CLAUDE=1 --no-wait`.
The locked snapshot recipe runs only this fixture in the foreground, with a
temporary home and synthetic sign-in. It exits before opening windows or
registering shortcuts, leaving any running copy alone. Check `claude-code.txt`
in the output folder for model selection, a synthetic chat reply, prior-chat
exclusion and the restored preference check. This exercises the app’s request
builder, planner, dry-run executor and chat history. It does not test clicking
the UI, real accounts, screen access or microphone input.

`just test --filter LiveModeTests` covers the independent Live call path. Claude
Code suspends Live while selected, preserving the user's saved preference.

[Anthropic’s terms for running Claude
Code](https://code.claude.com/docs/en/legal-and-compliance) describe hosting the unmodified
binary with all sign-in choices and direct billing. Anthropic describes
[`claude -p`](https://code.claude.com/docs/en/headless) as an Agent SDK interface.
[SDK guidance](https://platform.claude.com/docs/en/agent-sdk/overview) restricts offering
Claude login or plan limits without prior approval. Here the user explicitly runs
a task through their own local installation. Morse offers no login, credential relay,
hosted service or plan entitlement. The CLI handles authentication and payment choices.
These sources do not specifically address repeated observations inside one local
planner task. Distribution is subject to [Anthropic’s Commercial
Terms](https://www.anthropic.com/legal/commercial-terms) or another applicable agreement.
The tests exercise selected auth and provider settings
with fakes. They cannot verify every login method, actual billing, managed settings,
attachment handling, logs, history or remote sharing.

Safe mode can still list bundled plugins. Morse ignores the plugin inventory and
checks hook policy and MCP servers before sending input. Claude Code sends its
startup event after the first input. Before forwarding a reply, Morse checks the
model, requires empty tool, skill and MCP server lists and rejects plugin errors.
It also refuses tool calls and permission requests. These checks cannot establish
which plugins ran or protect input already sent to the CLI.

`just test` runs the unit tests in a few seconds and needs no permissions. While working on
one area, run one suite: `just test --filter <Name>`.

Tests wait on order, never on the clock, so they pass on a slow or busy Mac. A timer in the
app (a mark's linger, the cleanup timeout) takes a `Sleeper`; its test passes a `ManualClock`
and moves time with `advance(by:)`. Anything else waits for a condition. A `Task.sleep` left
in a test needs `// timing-ok: <why>` on its line or the one above, and `scripts/guards.sh`
checks that.

`just eval` scores dictation on 30 synthetic prompts (spoken by `say`) and downloads the
speech model once. `--set evals/holdout.json` uses prompts no word list was written against,
and `--set evals/prose.json` checks that everyday sentences come through unchanged.
`--no-code-words` skips the code-words stage, and `--nearby <file>` uses a file's code names
as if they were on screen.
`--local-cleanup apple` or `--local-cleanup gemma4-e2b` scores a local cleanup model without
using your settings (Gemma 4 E2B downloads if missing); `qwen` (the Qwen3 1.7B Morse used
to download), `qwen3.5-2b` or `gemma4-e4b` downloads a model the app doesn't offer
(`docs/research/cleanup-models.md`). Morse deletes Qwen3 from the shared model folder once
E2B loads, so with Morse running set `MORSE_TEXT_STORE` to another folder for `qwen`.
`--set evals/corrections.json` with `--local-cleanup` scores 15 spoken self-corrections, and
`--all` also prints a local model's reply the checks turned down. `just test-corrections`
sends the same sentences as text, without speech, to Gemma 4 E2B and Apple Intelligence, and
prints each reply and which check would refuse it.
`just record-evals` records your own voice in one sitting of about 15 minutes: the 30
dictation prompts (`just eval --mine`), 40 questions for the assistant and 10 messy dictations
(`just eval --mine messy`). The clips stay in Application Support and never go in the repo.

`just do-suite` is Do it's task suite (`evals/do/suite.json`): each request is said to Morse
Dev with `say` in place of the mic, three runs each, on the real screen with the planner picked
in Settings. It prints whether each run ended as expected with the right page in front, and a
table of each phase from the key's release (transcript, observe, the planner's first byte and
first line, the gate, the first step) as medians, read from `agent-steps.jsonl`. A run that
fails prints its trace: the planner's lines and what came of each, which only live-test builds
write, to live-do's own temporary folder, deleted once read. The suite works in a new Chrome
window that it closes at the end; `--decider` and `--drive` hold for its launch only. A macOS
dialog (a permission or password prompt) covers the page and fails every run behind it, so the
suite stops when one stays up for 5 s, names the process showing it and its buttons, and leaves
it for you to answer; it looks through Accessibility, so it can miss one. When it
ends, or on ⌃C, Morse Dev quits, since it would go on tracing. `just live-do "<request>"` says
one request the same way. Run it before landing a change to Do it.

## Releases

Releases build, sign and publish only on GitHub, and nothing about them needs a particular
Mac. Every merge to `main` that changes the app ships a beta once its checks
pass, and `just beta` starts one now. The Morse beta workflow runs on GitHub's
hosted `xcode-27` runner, free for public repositories. It builds `main` with the newest Xcode 27.x on that
image, then signs, notarizes and publishes it with the keys in the `beta-release`
environment, which only `main` can use. `just stable 0.4.0-beta.N` publishes
that beta's DMG, unchanged, as the stable release. Downloads and the feed are published to
[minor-inventions/morse-releases](https://github.com/minor-inventions/morse-releases). The
rest is in [RELEASING.md](RELEASING.md).

## Contributing

Morse is open source and takes pull requests. Read [CONTRIBUTING.md](../CONTRIBUTING.md),
then [AGENTS.md](../AGENTS.md) for the rules and [SCOPE.md](../SCOPE.md) for what's being built
now. Every pull request runs `just check --unsigned` on GitHub's Xcode 27 runner; a
run from an outside contributor starts once a maintainer approves it. Eight tests that
need a real Mac's speed or GPU (`.needsRealMac`) skip on that virtual runner.
