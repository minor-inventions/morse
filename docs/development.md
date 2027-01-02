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

GitHub runs the portable repository checks on Linux and requests two Macs for code changes.
One runs unit tests. The other runs formatting, the Mac guards and applicable script tests
while restoring the unsigned app build cache, then builds the app. Changes confined to docs, research, Tools
or iPhone skip both Mac builds, script fixtures and cache warming. Selected release, automation
and live test scripts still run the script fixtures but skip both Mac builds on PRs.
App and package changes alone skip script fixtures. Static guards always run and the merge
queue runs everything (`scripts/checks-scope.sh`). For same-repository PRs to main, opening, reopening,
marking ready or pushing enables auto-merge (`.github/workflows/auto-merge.yml`). Keep unfinished
work in draft. Forks and Dependabot need a maintainer to enable auto-merge. Required checks
must pass and all review threads must be resolved, including Greptile findings. Standalone
summary comments do not block a merge.

GitHub blocks `pull_request_target` on public repositories, so two workflows share the
work. `pr-ready.yml` runs on the pull request with no secrets and only signals.
`auto-merge.yml` answers that signal from main, without checking out PR code. Its
`auto-merge` environment allows only the main branch. Set `MORSE_AUTO_MERGE_TOKEN`
there to a fine-grained token for this repository with Contents and Pull requests
read/write. Renew it before expiry. The built-in workflow token can suppress the
queue's check runs. If the job fails, a maintainer can use `gh pr merge --auto --squash`.

Greptile reviews cost money, so it reviews only pull requests labeled `greptile-review`
(`.github/pull_request_template.md` says which changes get it, and whose). It’s optional: to use it,
get your GitHub account access in Greptile and add yourself there. The filter is in `greptile.json`,
read from the pull request’s own branch, and in Greptile’s own review settings for branches
without that file. Adding the label starts the review; later pushes don’t start another. The
`greptile` check (`.github/workflows/greptile.yml`) passes at once without the label, and with it
waits for the review to finish. If none arrives, or a big change needs a second one, remove the
label and add it back. Leave it off to merge without a review, as when Greptile is down.

The merge queue runs every check on exactly the commit that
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
To shrink transfers, the warmer keeps only the checked-out release of FluidAudio and
mlx-audio-swift in their Git stores. A different package key fetches fresh copies of
those two if their history was trimmed (`scripts/ci-trim-packages.sh`).

The test and build jobs install Metal while restoring the cache. If the download fails,
CI tries it once more before compiling. A failed retry stops the job.

The test and build job summaries report which object files survived the build. **Warm** means
CI reused both package and Morse objects. **Our code only** means only package objects
survived. **Everything** means no package objects survived. An unexpected full rebuild
raises a warning. Failed stages report **incomplete**.

`just run` generates `Morse.xcodeproj` from `project.yml`, builds a signed Debug app and
launches it. The project defaults to the maintainers' Apple Development team (`7V37E9XS66`). To sign
with your own team, put `DEVELOPMENT_TEAM = YOUR_TEAM_ID` in `~/.config/morse/signing.xcconfig`
on the Mac that builds, and have a matching Apple Development identity there. Every worktree's
local builds use it; release builds don't. Use the same identity across builds to keep macOS
Microphone and Accessibility grants.

When you change the Mac app’s package pins, run `just build` and regenerate the
bundled notices from those checkouts. Review the diff for changes to license terms
and any additional notices in newly vendored code.

```sh
notices=$(mktemp) && python3 scripts/package-notices.py > "$notices" &&
    cp "$notices" App/SwiftPackageNotices.txt && rm "$notices"
```

Every build made here is **Morse Dev** (`Morse Dev.app`, bundle id `fyi.savi.morse.dev`,
process `Morse Dev`), a separate app from the downloaded Morse (`fyi.savi.morse`), so each
keeps its own privacy switches (ADR 0088). It has its own preferences, Keychain items and
`~/Library/Application Support/Morse Dev` folder. A normal launch leaves Morse's settings, history
and dictionary alone. To copy those and usage totals once, run
`just run --here MORSE_IMPORT_RELEASE=1` on the Mac with your data. Use this only
with code you trust. Existing Dev settings and files win, so opt in on the first
run if you want the full copy. Earlier imports stay in Dev. API keys and ChatGPT
sign-ins stay separate.

When Morse is running, Dev opens without global shortcuts,
a key listener or a pill. To use Dev’s shortcuts again, start it with Morse closed.
Opening Morse still quits Dev. Snapshots and films draw the pill and key labels with
input and the mic off, including the hands-free example. The live runners
(`live-test`, `live-test-release`) need exclusive shortcuts
and stop if Morse is running on the test Mac. Each listen requires a fresh recording.
If it never arrives or cannot be read, the take fails. Only `live-test` and
`live-test-release` with `--speakers` use the real microphone.

To revisit first launch in a standalone Debug build without resetting the first-run flag,
use `just run --here MORSE_SHOW_SETUP=1`. It uses real permissions and connections.
For the light and dark setup fixtures, including permission recovery, use
`just snapshots <folder> MORSE_SNAPSHOT_SETUP=1`. To test a real restart without changing
any permissions, run `just run --here MORSE_TEST_REOPEN=setup`. The new process should
resume setup once using the current grants. Use `MORSE_TEST_REOPEN=1` to exercise
the restart without resuming setup.

### Finding interaction bugs

On a free local Mac run `just hunt`, or one suite with `just hunt windows` or `just hunt dictation`. This uses signed
Debug snapshots on this Mac, can change focus and stops if Morse Dev is already open.
It uses the app lock and synthetic examples. It does not exercise live dictation.

`windows` checks window reuse, Settings, closing and reopening, menu resizing,
copying by click and Return, choosing the second row with ⌘C, and opening Morse.
Copies use a private clipboard. `dictation` moves a made-up pointer over the pill and clicks it: hovering in and
out, Finish, Cancel and the recovery buttons, with pictures in light and dark.

Each run creates a directory under `.context/hunts/` with a JSON report, a log per
attempted launch and available evidence. Add `--json` for machine-readable stdout.
A nonzero exit means a check failed or could not complete. Read the first failure and
the suite log before treating missing later steps as separate bugs.

To inspect saved evidence without launching anything, run
`just hunt windows --inspect PATH` on a folder containing `window-trace.txt` and
`popover-shrunk.png`, or `just hunt dictation --inspect PATH` on one containing `run.log` and the
`pill-dictation-*` pictures. Older runs can lack checks added since recording.
For new scenarios follow `.agents/skills/bug-hunt/SKILL.md`. Test the runner with
`python3 scripts/test_hunt.py`. CI runs these script tests, not the interactive sessions.

### Snapshots

`just snapshots <folder>` draws every window, sheet and pill state with made-up data. Add one of these
to draw a single area: `MORSE_SNAPSHOT_SEARCH=1`,
`MORSE_SNAPSHOT_SETUP=1`, `MORSE_SNAPSHOT_MEETINGS=1`, `MORSE_SNAPSHOT_SUMMARIES=1`, `MORSE_SNAPSHOT_NOTCH=1`,
`MORSE_SNAPSHOT_DICTATION=1`, `MORSE_SNAPSHOT_WAITING=1` or `MORSE_SNAPSHOT_AGENTS=1`.

The `pill-dictation-*` frames cover the bottom pill: transcription and
reduced motion, insertion and clipboard fallback. A simulated pointer checks hover
entry, immediate exit, rapid re-entry and a lost exit event without moving the Mac's
cursor. Recovery frames cover switching apps, failed transcription, both microphone
interruption outcomes, and ordinary and private paste permissions. Synthetic clicks
exercise Open Settings, Dismiss, Finish and Cancel in the panel with stubbed
actions and no microphone input.

For unattended pill frames use `just snapshots <folder> MORSE_SNAPSHOT_FILM=only`.
The helper opens Dev in the background. Full stills, popovers, sheets and window
traces use native windows and can change focus. Run those only on a free desktop.

For a signed startup check, `just run --here MORSE_SNAPSHOT_FILM=only` without a
snapshot folder opens Debug in the background with input off and skips the pill,
recording and speech model preparation. Quit Morse Dev after the check.

Only `scripts/release.sh` builds Morse, and it refuses to ship Morse Dev. Tools run from the repo
(`just eval --cleanup`) read Morse Dev's settings and keys once it has run on this
Mac, Morse's before that. Allow… opens the drag panel without resetting any switches. If a switch is on
but access is missing, reopen the app before manually replacing a stale entry (see the [guide](guide.md)).
`MORSE_SNAPSHOT_PRIVACY=1 just snapshots <folder>` opens Accessibility for real and
pictures the panel beside System Settings. Debug builds transcribe 2–4× slower, so for daily
use run `just install`, which puts a Release build in /Applications as `Morse Dev.app`.

`just` lists every recipe, and each one's comment in the `justfile` says what it does and
its options.

## How a dictation works

```
key down  → record (16 kHz mono, MorseAudio)
key up    → too quiet? stop here: silence never reaches a model
          → Cohere Nano on the GPU (MorseSpeech, MLX), its numbers written back the way you
            said them ("2 minutes" → "two minutes"), or, if you picked it, Parakeet Ultra on the
            Neural Engine, listening for your words (MorseSpeech, FluidAudio)
          → spelling (MorseText): starter words, project names, learned fixes, your words
          → text rules like localhost:3000 (terminals, editors, AI chats only)
          → optional cleanup and reply checks
          → decide whether to paste (MorseDictation), recheck the process and send ⌘V (MorseMacPaste)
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
  privacy and sends the result to the original app.
  `AppModel+Search.swift` opens `FileSearchWindow` from its shortcut.
- `Packages/MorseKit/`: all the logic, split into targets that test without the app.
  `Packages/MorseKit/Package.swift` lists them and what depends on what, in layers: shared
  services (models and sign-ins, speech, audio, keys, the screen), which
  know nothing about any feature. Dictation, meetings and search use these services
  and never each other. `MorseShell` connects the features and owns take privacy,
  the shared pill, history, insights, setup and updates. Its `HistoryStore` coordinates retention,
  writes and deletion. `MorseText` owns transcript edits, vocabulary matching and formatting.
  The rules themselves are in `Core/`.
  Dictation decides which words and code rules to apply. `scripts/boundaries.py` checks
  the layers and keeps `MorseText` independent of model runtimes in `just check`.
- `Packages/MorseKit/Sources/MorseSearch/` finds apps, files, photos and recordings. `AppInventory` lists
  the apps, `AppSearch` matches a name or a description, and only an app from that list can be opened.
- `ProviderAccounts` in `MorseModels` owns the accounts, keys and model lists. Dictation cleanup chooses
  from them with `CleanupSettings`. A new feature that needs a model should too.
- `Core/`: what every platform's Morse shares, in [Blood](https://github.com/anomalyco/blood)
  (ADR 0098). `MorseText` calls it through the C interface in `Core/src/cabi.blood`. The `just`
  recipes build it into `Packages/MorseKit/Binaries/` when it changed (`scripts/core.sh`), and the
  first time download the pinned compiler, about 140 MB (`scripts/blood.sh`). After a fresh clone, run a recipe
  before opening the package in Xcode. `just core-test` runs its tests, on a Mac or Linux.
  A feature there is a state machine: a state, an event and a time give the next state and what to do.
  `key.blood`, the dictation key, is the one to copy. `land.blood` decides where finished words go, `hear.blood` what counts as speech, `take.blood` runs one dictation from microphone to words, and `call.blood` decides when a meeting is offered, recorded and over. Its tests try every event from every kind of valid state, on
  and around every time limit, so its promises hold for any order of events. Each app reports events and does
  what comes back. `scripts/shared-rules.py` fails on a new Swift file unless `Core/swift.txt` says why it has
  to be on the Mac. It also checks that Swift calls the exported Core functions. On Linux, `Omarchy/build.sh test`
  checks Blood's call graph for shared entry points reachable from the Mac bridges and the Omarchy app.
  This covers each Core namespace, each `Machine.handle` and the Highlights functions used by the Mac.
  Review both interfaces and look for decisions added to existing files. A shared call alone can't prove the same behavior.
- `Command/`: `morse search`, `show` and `mcp` for both apps, in Blood. The ranking is in `Core/src/search.blood`.
  `scripts/build-command.sh test` runs its tests. `MORSE_MEETINGS` points it at a folder of made-up meetings.
- `Omarchy/`: dictation and meeting notes on Omarchy, in Blood, on top of `Core/`. See its
  [README](../Omarchy/README.md). `Omarchy/build.sh test` runs its tests, on Linux only.
- `evals/`: test sets for `just eval`.
- `scripts/`: the release script, the live test, the script that draws the mark, and the
  checks (`check.sh` and the guards it runs).
- `docs/`: the plan, decisions and research. Start at [docs/README.md](README.md).

## Tests and evals

`just test --filter ClaudeCLI` exercises the Claude Code connection offline. Tests inject a
fake executable, temporary home and synthetic launch environment. The Claude Code
connection runs [`claude auth status`](https://code.claude.com/docs/en/cli-reference)
with closed stdin at discovery and before each text is sent. The picker shows
the sign-in method reported by Claude Code. A saved login and an API key can coexist
when the CLI identifies the key as active. Morse does not read credential files. **Sign in with
Claude** runs `claude auth login --claudeai`, which opens the browser, and only when the user clicks it.
Only a reported Claude.ai login can be chosen (`ProviderSettings.claudeSignInProblem`); for any other the
picker says why and lists no models. An unsuccessful status check, an unknown method or a change in the
reported identity stops the request before the text is written.

Model discovery sends nothing the user said. Each new streaming process must agree with the status
check on provider and compatible authentication sources. A first-party Claude.ai
login can omit both source fields in the session when the email matches the status
check, neither side reports a key and there is no conflicting credential or custom
endpoint in the launch environment. An explicit null, `none` or unknown token source
cannot establish this login. Morse also checks hook policy,
tool servers and the selected model. These are separate checks. They cannot detect a
change hidden behind identical metadata or prove which account will be charged.

**Send to Claude** on a past dictation is the only thing that uses it. Each request starts one child in a private
temporary folder, passes the polishing instructions as an argument and the dictation on stdin, and reads
the reply. Completion, failure or cancellation closes the pipes and removes the folder. There is no
standby process, and automatic cleanup never uses it.

The installed app offers this while the Beta or Development update channel is selected, including on restart.
A build number cannot distinguish Beta from Stable. Switching to Stable cancels discovery
and requests, clears the active account, the catalog, the chosen model and its saved record, so
coming back starts with choosing again (`ProviderSettings.setClaudeCodeAvailable`). Moving between Beta and Development keeps them. The CLI’s sign-in is unchanged. A standalone Debug
build of Morse Dev also offers this connection. Release builds with the Dev bundle ID,
snapshots and live-test runs skip it. Morse looks for an executable at
`~/.local/bin/claude`, `/opt/homebrew/bin/claude`, `/usr/local/bin/claude`, then
`~/.local/share/mise/installs/claude/latest/claude`. It never searches the shell path.
The first match stays pinned until restart or a switch to Stable. Coming back discovers the
executable again. Loading models is explicit.
The provider and model choice are stored separately from the Anthropic API connection.
After a restart, a saved choice counts only once the installation, account and model match
(`ProviderSettings.restoreClaudeChoice`). Tests inject their
own installation roots.

[Anthropic’s terms for running Claude
Code](https://code.claude.com/docs/en/legal-and-compliance) describe hosting the unmodified
binary with all sign-in choices and direct billing. Anthropic describes
[`claude -p`](https://code.claude.com/docs/en/headless) as an Agent SDK interface.
[SDK guidance](https://platform.claude.com/docs/en/agent-sdk/overview) restricts offering
Claude login or plan limits without prior approval. Here the user explicitly runs
a request through their own local installation. Morse can start the CLI’s own login, and offers no
login of its own, credential relay, hosted service or plan entitlement. The CLI handles authentication and payment.
Distribution is subject to [Anthropic’s Commercial
Terms](https://www.anthropic.com/legal/commercial-terms) or another applicable agreement.
The tests exercise selected auth and provider settings
with fakes. They cannot verify every login method, actual billing, managed settings,
logs, history or remote sharing.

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
`--local-cleanup openwhispr` or `--local-cleanup apple` scores local cleanup without
using your settings. For OpenWhispr, download Text Edit 0.8B from **Local models** first.
`just eval` builds the worker. Set `MORSE_TEXT_STORE` to use another model directory.
To compare older models, `gemma4-e2b`, `qwen`, `qwen3.5-2b` and `gemma4-e4b` download
their pinned weights if missing (see [cleanup research](research/cleanup-models.md)).
`--set evals/corrections.json` with `--local-cleanup` scores 15 spoken self-corrections, and
`--all` also prints a local model's reply the checks turned down. `just test-corrections`
runs the sentences as text through OpenWhispr and Apple Intelligence, prints replies and
checks, and measures Gemma's instruction caching separately.
For the first take in an ordinary text field, add `--inline-edits` to both
plain and cleanup evaluations. This enables the same spoken repairs as the app.
Leave it off to reproduce historical scoreboard runs. Terminal rules still apply.
To compare cleanups on the same words, `just eval --model cohere-nano --hear clips.ndjson` writes
down what the speech model said in clips you list as `{"id": …, "said": "/path/to/clip.wav"}`, one
to a line. `just eval --local-cleanup openwhispr --replay heard.ndjson` runs those words
through the pipeline as the app would and shows any reply the checks turned down. `--check`
runs the checks on another cleanup's `reply` to each `said`. The output holds transcripts, so keep it
out of the repo.
`--print-trials` prints a line starting with `trial ` and a JSON object with
the prompt ID, status and final text on success. Like `--all`, it can expose
transcripts. Keep private runs local. The scoreboard JSON never includes that text.

**Offline Dictation Derby**

Use a checkout of [Dictation Derby](https://github.com/minor-inventions/dictation-derby)
with Diagnostics v1. From the Morse root, point `DERBY` at that checkout.

```sh
DERBY=../dictation-derby
mkdir -p .build
python3 scripts/derby.py "$DERBY" --gemma > .build/derby.json
python3 "$DERBY/diagnostics.py" .build/derby.json
```

The adapter checks the frozen v1 manifest and WAV hashes, resamples copies
to 16 kHz, and runs the release evaluator in prose with inline edits. Omit
`--gemma` to disable cleanup. Add `--model parakeet-ultra` to compare speech
models. Missing models download on first use. Only synthetic output goes
into this report. This tests text quality without microphone, app shortcut,
insertion or human editing time. Keep it separate from live rankings.

**Names and quantities.** The separate `detail-v1` set pairs similar names
and counts in two synthetic voices. Run from the Morse root with the same
Derby checkout variable as above.

```sh
python3 scripts/derby.py "$DERBY" --protocol detail-v1 > .build/plain.json
python3 scripts/derby.py "$DERBY" --protocol detail-v1 --roster > .build/roster.json
python3 "$DERBY/details.py" .build/plain.json
python3 "$DERBY/details.py" .build/roster.json
```

The roster is an assisted condition. Every clip gets the same nine synthetic
dictionary entries, including all six names and three distractors. The runner
never reads your personal dictionary. Inspect the pairs where only one name
was right, and check whether a distractor replaced the other name. Review
changed context separately. A correct number with a different noun can still
be a bad dictation. Neither condition is an independent human holdout.

To isolate a wrong name, repeat the roster run with `--roster --no-boost`.
This keeps the text replacements while turning off acoustic rescoring.
`--no-vocabulary` removes both the starter dictionary and rescoring. These
conditions are labeled separately in the report. For a number error on
Parakeet Ultra, compare the English and multilingual modes of the same
weights without cleanup or vocabulary. Multilingual skips English number
formatting. Identical substitutions in both outputs point upstream of that
formatting step. The pipeline still runs, so this is not raw model output.

```sh
for model in parakeet-ultra parakeet-multilingual; do
  python3 scripts/derby.py "$DERBY" --protocol detail-v1 --no-vocabulary \
    --model "$model" > ".build/$model.json"
  python3 "$DERBY/details.py" ".build/$model.json"
done
```

### Public evaluations

Run `just eval-all` with `uv` and the usual build tools for the Cohere Nano baseline.
Use `just eval-all all` for every speech model on the current platform. On Mac you can also pass
`parakeet-ultra`, `parakeet-multilingual` or `tinyasr` individually. TinyASR only supports dictation.
The search test runs once on published transcripts, independently of the speech models.
Omarchy supports Cohere Nano and expects
`~/.local/share/morse/cohere-nano.gguf` from the installer. Allow several GB for the first download.
The command uses published data at fixed revisions. Speech recognition, search and scoring run locally.
Dictation uses the starter vocabulary with cleanup off. Personal recordings and dictionaries stay out.

- **Dictation** covers 744 recordings. The sets below contribute 151 Voice Arena clips, all 300
  VoiceCodeBench calls, all 250 DisfluencySpeech test clips and 43 Streaming Dictation clips.
  The developer score checks 215 annotated commands, flags, paths, environment variables and code
  symbols in 96 of those calls. Morse looks for the published written form, including case and
  symbols, anywhere in the ordinary dictation output. Word error rate ignores many of those differences.
- **Meeting transcription** uses ten minutes each from 12 [AMI meetings](https://huggingface.co/datasets/edinburghcstr/ami).
  Morse groups the recorded turns into mic and call tracks. It skips simulated speaker cues, echo
  and added noise. Six validation and six test meetings score separately.
  Mac meeting recognition uses audio alone. Omarchy also applies the starter vocabulary.
  Both Parakeet dictation modes share one meeting recognizer, so the sweep runs it once.
  Compare scores within a platform and task. Dictation normalizes spoken symbols while
  meeting scoring collapses repeated words.
- **Word search** runs the QMSum test below against the published transcripts in a temporary library.
  This measures retrieval independently of speech recognition. Summary quality, action items and
  semantic search remain unscored.

Each run writes scores and output fingerprints to `.build/public-eval/<run>/report.md`. On the same
platform and source revision, including local source edits, the next run checks against the first
successful report. A changed transcript or question score fails the check even if rounded percentages
match. Timing stays in the shorter commands. The existing release checks run separately.

### Window spelling

Run `just eval-window` for Cohere Nano or `just eval-window all` for every local speech
model on the platform. The [ASR Context-Induced Leakage test set](https://huggingface.co/datasets/maikezu/asr-context-induced-leakage)
(CC BY 4.0, about 240 MiB) supplies 679 English pairs from VoxPopuli, FLEURS and ACL 60/60.
Each pair uses the same recording with five helpful sentences and five misleading sentences.
Only the published sentences go to the window extractor. The scorer keeps the transcripts
and target labels separate. No screen, microphone, personal dictionary or cleanup model is used.

Compare the same transcript with no window, the previous extractor, package names
(the dictation path), expanded exact spelling including title case, and fuzzy matching.
The aliases and combined modes use a second transcription when the vocabulary changes on
Parakeet and TinyASR. The pinned Cohere Nano engines ignore vocabulary and skip those modes.
The runner stops at spelling, before downstream code rules and cleanup.
`.build/window-eval/` holds aggregate scores by corpus and a fingerprint for repeat checks.

Read target gains alongside losses, newly introduced distractors and clips with more word
errors. Count a target even in a possessive, and exclude distractors already in the reference.
An extracted term is a coverage signal. The published sentences sometimes use an inflection or
a variant spelling. Most references lack casing, so case-only changes are counted separately.
This measures sensitivity to context. It cannot validate real window capture, latency or the
exact spelling of code identifiers in a user's editor. Use the separate VoiceCodeBench score
above as a control for ordinary dictation.

### Individual evaluations

`just dictation-eval` scores dictation on public recordings of real people, so nobody has to dictate to
test a change. Name models to compare; the first is the baseline, and an earlier run's `.json` works too:
`just dictation-eval cohere-nano parakeet-ultra` on a Mac, model files on Omarchy. Every clip goes through
Morse's own code, with the starter list and nobody's own words.

| Set | What it is | Licence |
|---|---|---|
| [Voice Arena](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset) | 151 emails, chats, notes, prompts and code requests by 71 people | CC BY-NC 4.0 |
| [VoiceCodeBench](https://huggingface.co/datasets/besimple-ai/voice-code-bench) | 43 of its 300 work calls full of paths, commands, IDs and addresses | its own: no voice cloning |
| [DisfluencySpeech](https://huggingface.co/datasets/amaai-lab/DisfluencySpeech) | 84 conversational sentences with “um”s, repeats and false starts, by one person | Apache 2.0 |
| [Streaming Dictation](https://huggingface.co/datasets/hey-lemon/streaming-dictation-asr) | 33 dictations whispered or beside a fan, and 10 clips where nobody speaks | CC BY 4.0 |

It downloads them once at fixed versions (about 480 MB) and needs `uv`. They're for testing only: never
add them to the repo or train on them. Case, punctuation, “um”s and how numbers, dates and addresses are
written don't count as wrong. Exact values count as heard if their letters and digits are right, whatever the symbols.

**Everyday dictation, words wrong, is the row that decides.** The others explain it, and with this many
rows one will sometimes differ by chance. “Better” and “worse” mean the difference holds when speakers are
resampled. The stumbles, fan and whisper sets have one speaker each, so there it's clips that are resampled,
and they say little about other voices. A model takes about four minutes on a laptop's graphics chip.

`just meeting-eval` has each speech model write up the same calls through Morse's own meeting code:
ten minutes from each of twelve recorded AMI meetings, one person on the mic and the rest on the call,
four of them again through speakers and in noise, then a call where nobody speaks and read sentences
in Spanish, French, German and Japanese. It reports words wrong, missed and invented, with and without
habits like "you know", runs of lost words, key terms, short replies, who said it, memory, and how long
a dictation waits during a write-up. It downloads about 3.5 GB of public recordings once into
`~/Library/Caches/morse-meeting-eval` and needs `uv`. Accuracy repeats exactly. Times need a Mac doing
nothing else. It doesn't score summaries.

`just meeting-search-eval` scores `morse search` on real meetings from
[QMSum](https://github.com/Yale-LILY/QMSum) (MIT): 35 meetings with 244 questions people wrote, each marked with the
lines that answer it. That's the control set, and it fails if the search got worse. Change the search against its
other 35 meetings, `just meeting-search-eval val`. It takes seconds and needs no model. Product teams score lowest
because they all discuss the same remote control, so many questions fit several meetings. Nobody has a title or a
name there, as on Omarchy, so questions about one person are harder than in the Mac app.

`just record-evals` records your own voice in one sitting: the 30
dictation prompts (`just eval --mine`) and 10 messy dictations
(`just eval --mine messy`). The clips stay in Application Support and never go in the repo.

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


## Reading a diagnostic export

Use **Export Diagnostics…** from the menu bar on the affected Mac. Read the two
JSON members directly, without executing or extracting anything from the ZIP.

```sh
unzip -p "Morse Diagnostics.zip" manifest.json
unzip -p "Morse Diagnostics.zip" traces.json
```

Schema 1 lists records in recorder insertion order. Dictation is added after delivery. Start with the
last relevant UTC timestamp and trace UUID. Each event has elapsed milliseconds from the start.
`interrupted` means a previous process recorded no final outcome.

For local debugging with saved history the private file is
`~/Library/Application Support/Morse/visual-diagnostics.json` (or `Morse Dev`).
It keeps the name it had when it also held drawings. Exports from those versions can hold `visual` and
`assistant` records, and the commands below still read them.
Its dates use Foundation reference seconds. Exported dates are ISO 8601.
The recorder accepts fixed event codes only. Cap each request at 80 events and never add raw errors,
URLs or model text.

Run `just test --filter DiagnosticsTests` for privacy, persistence and failure cases.

## Quality checks and agent debugging

Run `just quality` for a local check of dictation and paste, setup, permissions and diagnostics. Add `--json` for agents.
The default runs selected MorseKit tests and CLI tests with synthetic inputs.
It doesn't take the keyboard, launch the app, send prompts to providers or read
your recorder. It checks behavior such as handling a denied permission.

```sh
just quality --json
just quality --accuracy
just quality --scoreboard-dir .build/scoreboard/RUN --model cohere-nano
just quality --dev
just quality after.zip --baseline before.zip --json
```

Combine options to check a release. The speech options use the same budgets
as `just scoreboard`. `--accuracy` runs the local speech evaluation, which can
download the selected model. It skips live keyboard and provider cleanup runs.
Use `--scoreboard-dir` to recheck an existing complete run against today's
budgets, with the matching model. Check the list of unmeasured metrics in JSON.
Transcription time covers recognition alone. A release needs separate
[scoreboard](quality/scoreboard.md) measurements for end-to-end paste latency
and cleanup quality.

A single export or `--dev` adds health observations. This doesn't fail a build
for a historical incident. Comparisons use the same sample limits, exclusions
and model groups as `just regressions`. Use `--base-build` and `--build` for
mixed exports. Inspect individual groups for gaps even if other groups had
enough samples. JSON sections marked `not_run` contributed no evidence.
Exit 1 means a failed check or regression, 2 means invalid input or a missing
measurement required by the requested evaluation, and 3 means no comparable
groups. Failures take precedence over inconclusive comparisons.

CI checks coverage from the existing Swift Testing XML in the tests job.
A missing suite or one with no passing tests fails the check. The static job
runs quality report tests alongside the other script tests. CI needs no
private exports, model downloads or recorded audio for these checks.

For a reported incident, explicitly invoke the repository's
[`$morse-debug` skill](../.agents/skills/morse-debug/SKILL.md). It covers
evidence selection, diagnosis, safe reproduction and verification.

## Agent diagnostics and offline regression cases

Run `just diagnose` for the installed app (Morse Dev is the fallback), or use
`--dev` to select the development build. With saving off, export from the menu bar.
Pass the same ZIP or trace JSON to each command. No command reads your history.

```sh
just diagnose "Morse Diagnostics.zip" --json
just failures "Morse Diagnostics.zip" --last 1h
just trace 1234abcd "Morse Diagnostics.zip" --json
```

The time window uses the current clock and accepts minutes, hours or days.
Trace IDs accept an unambiguous prefix of at least four characters. Failure
signals point to code to inspect, not a proven root cause.
The CLI uses Python 3's standard library. Run `python3 scripts/test_diagnostics.py`
for reader tests.

### Local health and build comparisons

Run these from the checkout. No tracing service or separate UI is required.

```sh
just health --dev --last 1h
just health "Morse Diagnostics.zip" --json
just regressions before.zip after.zip --json
just regressions combined.zip combined.zip --base-build 301 --build 302
```

The launch observation separates
microphone authorization, Accessibility trust and permission to post keys.
The signing flag describes the running signature, without verifying its identity.
Setup records waits, resumes, practice and completion. Repeated requests can
indicate a permission loop. A request alone doesn't establish denial.
Model switches distinguish a verification mismatch from other load failures.
Check the first failed stage with
`just trace` and the ID from the health report.

For dictation, `spanMS` is time spent in a stage. The successful total uses the
existing key-release-to-paste clock. Clipboard fallbacks count
toward degraded results but are excluded from paste latency. Secure takes skip
the post-processing report. A zero-valued audio window or three consecutive
near-full-scale samples are hints. They don't prove lost samples, clipping or
missing words. No transcript is available for measuring word accuracy.

Compare independent samples on comparable hardware and workloads. The report
groups by feature, route, provider and model. Unknown values share
`other`. Prefer known models for comparisons. Use build filters on mixed archives.
Development builds can reuse the same build number. Keep separate exports and
check sample counts. Both sides exclude shared IDs. Only committed, recovered,
degraded, failed and interrupted records count. Failures include interruptions.
Fallback rate measures degraded outcomes. Stages count at most once per trace.

The initial alert rules require ten samples per side. A rate must rise by at
least ten percentage points with at least two affected requests. Median latency
needs ten timed samples per side and p95 needs twenty. Either must increase by
at least 25% and 100 ms. These are triage thresholds, not significance tests.
The JSON includes a representative trace ID and before/after values for each
alert. Metadata alone cannot reproduce a user's request.

The Python command exits 1 for a regression, 2 for invalid input, 3 if no group
has enough comparable samples, and 0 for no alerts in eligible groups. Inspect
individual group statuses for gaps. Script tests run in the CI script suite.

### Investigating a failure and generating offline tests

Start with the affected Mac's export, or use the development recorder locally.

```sh
just investigate --dev --last 1h
just investigate "Morse Diagnostics.zip" --json --save-cases
just eval-cases .context/diagnostic-cases/FILE.json
```

Use the returned fixture path in place of the example. Add `--build 302` to
limit an investigation to one build. The report groups failed, degraded and
interrupted outcomes by feature, build, signal and scenario. Counts include
each affected trace once per group. The denominator includes completed and
recovered attempts for that feature and build. Setup repeats count extra
visits within five minutes of the preceding request. A new launch or
observed grant resets that sequence.

Each finding includes trace IDs, code to inspect, an assessment and a
confidence label. High confidence applies to an observed condition such as
the destination app changing. Medium indicates related evidence, such as
key posting being blocked at launch within five minutes before a clipboard
fallback. Low indicates an ambiguous symptom. These are rules, not calibrated
probabilities. A clipboard copy alone cannot establish a stale grant. The
recorder never stores destination names or process IDs. Use `just trace`
to check the events before changing code. Successful traces can't tell you
whether a transcript missed a word.

`--save-cases` writes only deduplicated scenario names and a schema version
to an owner-only JSON file. If no supported scenario applies, the fixture
path is null. The runner accepts only known names and checks that Swift
ran every requested scenario. It exercises synthetic inputs against MorseKit
without using real permissions, clipboard, microphone or providers. Run
`just test --filter DiagnosticScenarioTests` for the whole catalog.

The tests cover a failure class and its expected safe behavior. They cannot
recover the original user request. An investigation never executes
code from the export.
