# Developing Morse

Building Morse from source, the `just` recipes, how a dictation flows through the code, and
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
and an unsigned app build, as three jobs at once; a pull request that changes docs alone skips the tests
and the build, and every push to main runs them all (ADR 0080). Nothing runs before a push. `just test` gives quick feedback while you
work, and `just check` runs everything CI runs on this Mac, at background priority so it
stays usable (`just check static` for the quick part, `--unsigned` without a signing
identity).

`just run` generates `Morse.xcodeproj` from `project.yml`, builds a signed Debug app and
launches it. The project defaults to Savi's Apple Development team (`7V37E9XS66`). To run
your own build, set `DEVELOPMENT_TEAM` in `project.yml` to your team and use a matching
Apple Development identity. Use the same identity across builds to keep macOS Microphone
and Accessibility grants. Debug builds transcribe 2–4× slower, so for daily use run
`just install`, which puts a Release build in /Applications.

| Command | What it does |
|---|---|
| `just` | Lists every recipe |
| `just check-host-setup <user@host>` | Once per Mac: build and run the app on another Mac of yours over SSH, so this one stays usable. Checks that Mac has what it needs and says what to fix ([docs/check-host.md](check-host.md)) |
| `just beta` | Maintainers: build and publish a beta of `main` now on GitHub's free Xcode 27 runner, and print the run's URL ([RELEASING.md](RELEASING.md)) |
| `just check` | What CI runs: format check, no audio files in git, no new network call without an ADR, the architecture rules (`scripts/guards.sh`), unit tests, signed app build, no compiler warnings. `static`, `tests` or `build` runs only those; `--unsigned` builds without signing. At background priority, so the Mac stays usable |
| `just test` | Unit tests for `Packages/MorseKit` |
| `just prepare-cua` | Fetch and verify Cua Driver 0.76.1 and its notices for builds in this worktree |
| `just test-control-package` | Check the helper and its notices in temporary Debug and Release bundles |
| `just test-control-visual` | Click and drag on a synthetic canvas with no accessible buttons. Requires a prepared driver and existing Accessibility and Screen Recording access for the test host. |
| `just test-control` | Try real controls in isolated native and WebKit windows. Requires `just prepare-cua` and Accessibility for the test host. |
| `just test-control-voice` / `just test-control-planner` | Test local Parakeet with synthetic speech or the on-device model with Apple Intelligence available |
| `just test-control-interface` | Exercise the Debug bar and both fixture windows after `just prepare-cua`. Prefix with `MORSE_CONTROL_SPEECH=1` to include a synthetic recording. |
| `just control-snapshots <folder>` | Render the Control bar in both appearances without starting Morse or recording your screen |
| `just checkout-demo` | Run the offline checkout example with two scripted proposals and a real temporary Swift package. Catch a new express failure, undo, then check both totals |
| `just marks-film <folder> checkout` | Film the failing test, spoken captions and side-by-side totals offscreen. Requires ffmpeg for MP4 and GIF |
| `just run` / `just install` | Debug build and launch / Release build into /Applications. One at a time per Mac: a second one waits. With a check host, `run` happens there and `install` builds there once and installs on both Macs; `--here` keeps them on this Mac |
| `just eval` | Spoken test prompts through the real pipeline: code words right, word accuracy, speed. `--model cohere-nano` for the other engine. Add `--local-cleanup apple` or `--local-cleanup qwen` to score a local model without using your settings (Qwen3 downloads if missing); `qwen3.5-2b`, `gemma4-e4b` or `gemma4-e2b` downloads a candidate the app doesn't offer (`docs/research/cleanup-models.md`) |
| `just scoreboard` | Speed and accuracy for the next release, checked against budgets. History in `docs/quality/scoreboard.md` |
| `just must-not-act` | The assistant's evals for acting: requests where it must not open, time or search anything. A brain may act only with none (ADR 0043) |
| `just speech-bench` | Compares Parakeet, other local engines and Deepgram on the eval clips. Synthetic clips use the same voice and speaking rate as `just eval`. `--cloud` measures the cloud speech providers and voices with your own keys, after showing the cost. Research only |
| `just test-e2e` | `say` speaks a prompt and Parakeet and Cohere Nano transcribe it; also checks Cohere Nano's memory and speed |
| `just live-test` | Drives the real app with recordings in place of the mic, into TextEdit or `--app <name>`. Takes over the keyboard. App results: [docs/qa/compat-matrix.md](qa/compat-matrix.md) |
| `just logs` | Streams the app's logs |
| `just turn-times` | Where your last 20 assistant waits went, step by step: waiting to be sure you'd finished, the brain's first words, the voice. Timings only, kept on your Mac |
| `just format` | Fixes formatting |
| `just beta`, `just stable <beta>` | Build and publish a beta of `main` on GitHub now (merges that change the app ship one by themselves); publish a beta, unchanged, as the stable release |
| `just release-dry-run` | Rehearses a beta build on this Mac with your own identity and a throwaway key. Never ship it |

Each recipe's options are in its comment in the `justfile`.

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
          → check the starting process before sending ⌘V (MorseInsert)
```

`MorsePipeline` runs everything from the audio to the text, and both the app and `just eval`
use it. Earlier builds measured about 230–265 ms from release to paste without cleanup
([ADR 0009](adr/0009-fast-cleanup.md)). The text stages are explained in
[ADR 0005](adr/0005-text-stages.md), and how speed is measured in
[ADR 0006](adr/0006-latency-trace.md).

## Local dictation trials

These launch variables default to off. Set one to `1` in the app’s launch environment
to try it. They add no saved preferences.

- `MORSE_LONG_PROMPTS` tries local transcription during pauses. An uncertain join
  falls back to the full recording. Cleanup still waits until recording ends.
- `MORSE_STOP_PHRASE` listens for “stop dictation” as a separate final sentence after
  a tap of the dictation key. It needs a pause and a second local confirmation.
- `MORSE_OVERLAP` allows one more recording while a complete dictation finishes.
  Results stay in order. Switching the second recording to Ask waits for the
  first result. A start while the microphone is draining or Morse is recovering
  partial text can be ignored.

Joining consecutive takes with a space is a test-only example. Morse cannot verify
that the cursor stayed in the same field.

## Where things live

- `App/`: the thin Mac app (menu bar, pill, Settings, hotkey). `App/AppModel/` is the
  app's state, one file per concern: keys, dictation, paste, history, setup, problems,
  the pill. `App/Control/` owns the glass bar, pointer companion and microphone.
- `Packages/MorseKit/Sources/MorseControl/` resolves commands, checks each step and
  uses Cua for input and macOS Accessibility to verify the target and result.
  `Tools/control-fixtures/` supplies isolated test windows.
- `Packages/MorseKit/`: all the logic, split into targets that test without the app.
  `Packages/MorseKit/Package.swift` lists them and what depends on what.
- `evals/`: test sets for `just eval`.
- `scripts/`: the release script, the live test, the drawing of the mark, and the
  checks (`check.sh` and the guards it runs).
- `docs/`: the plan, decisions and research. Start at [docs/README.md](README.md).

## Tests and evals

`just test` runs the unit tests in a few seconds and needs no permissions. While working on
one area, run one suite: `just test --filter <Name>`.

Tests wait on order, never on the clock, so they pass on a slow or busy Mac. A timer in the
app (a mark's linger, the cleanup timeout) takes a `Sleeper`; its test passes a `ManualClock`
and moves time with `advance(by:)`. Anything else waits for a condition. A `Task.sleep` left
in a test needs `// timing-ok: <why>` on its line or the one above, and `scripts/guards.sh`
checks that (ADR 0076).

`just eval` scores dictation on 30 synthetic prompts (spoken by `say`) and downloads the
speech model once. `--set evals/holdout.json` uses prompts no word list was written against,
and `--set evals/prose.json` checks that everyday sentences come through unchanged.
`--no-code-words` skips the code-words stage, and `--nearby <file>` uses a file's code names
as if they were on screen.
`just record-evals` records your own voice in one sitting of about 15 minutes: the 30
dictation prompts (`just eval --mine`), 40 questions for the assistant (for tuning when it
decides you've finished, `research/turn-taking`) and 10 messy dictations
(`just eval --mine messy`). The clips stay in Application Support and never go in the repo.

## Releases

Releases build, sign and publish only on GitHub, and nothing about them needs a particular
Mac (ADR 0083). Every merge to `main` that changes the app ships a beta once its checks
pass, and `just beta` starts one now (ADR 0082). The Morse beta workflow runs on GitHub's
hosted `xcode-27` runner, free for public repositories. It builds `main` with the newest Xcode 27.x on that
image, then signs, notarizes and publishes it with the keys in the `beta-release`
environment, which only `main` can use (ADR 0073). `just stable 0.4.0-beta.N` publishes
that beta's DMG, unchanged, as the stable release. Downloads and the feed are published to
[minor-inventions/morse-releases](https://github.com/minor-inventions/morse-releases). The
rest is in [RELEASING.md](RELEASING.md).

## Contributing

Morse is open source and takes pull requests. Read [CONTRIBUTING.md](../CONTRIBUTING.md),
then [AGENTS.md](../AGENTS.md) for the rules and [SCOPE.md](../SCOPE.md) for what's being built
now. Every pull request runs `just check --unsigned` on GitHub's Xcode 27 runner; a
run from an outside contributor starts once a maintainer approves it. Eight tests that
need a real Mac's speed or GPU (`.needsRealMac`) skip on that virtual runner.
