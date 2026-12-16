# Morse

Open-source macOS voice assistant. Use ⌥Space to dictate or ⌃⇧Space to give a computer command.
See `VISION.md` and `docs/PLAN.md` for the direction and plan.

Savi Singh owns the product. Explain results in plain language with proof (screenshots, numbers).
AI agents write the code. Claude acts as CTO, builds, and gives honest product advice, including "no".

## Commands

| Command | What |
|---|---|
| `just setup` | Once per clone: turns on the pre-push hook (`.githooks/pre-push`), so every `git push` runs `just check` (`--unsigned` after `just setup --unsigned`, on a clone without Savi's signing identity) on each commit going up and is refused if it fails (a push that only deletes branches skips it). Covers every worktree. The hook checks PRs before they reach GitHub. `just check-host-setup <user@host>`, once per Mac: checks another Mac of yours can run checks over SSH, says what to fix, then uses it (`docs/check-host.md`). `just beta` builds and publishes a beta of `main` on GitHub's free `xcode-27` runner, only when Savi asks (ADR 0068, 0073, `docs/RELEASING.md`). GitHub runs `just check --unsigned` on every PR and push to `main` (`.github/workflows/checks.yml`) |
| `just check` | Format lint, no audio files in git, the network guard, the guards, the ADR check, `Package.resolved` unchanged unless dependencies changed, guardrail and beta release tests, unit tests, signed app build, no compiler warnings in our code. One line per stage, with logs in `.build/check/`. `--verbose` prints everything. Add `--unsigned` for a local compile-only app build. Runs on the check host when one is set up and answers (the same Xcode, in its login session so it signs), else here; `--local` always here. Here is always at background priority (`taskpolicy -b`, ~3.6× slower) so the Mac stays usable. **The check must pass before every push**: signed with Savi's identity, else `--unsigned` (`just setup --unsigned`, ADR 0079). The hook runs it and the PR says which passed |
| `just network-guard` | Fails if the diff against `origin/main` adds a URL literal or network API (`URLSession`, `URLRequest`, `NWConnection`…) in `App/` or `Packages/` without touching `docs/adr/`. Tests and fixtures are skipped; a line that never fetches can end in `// network-ok: <why>`. Part of `just check` |
| `scripts/file-size-ratchet.sh` | Fails if a Swift file grows past 400 lines, or past its own limit in `scripts/file-size-limits.txt`. Limits only go down: after shrinking a file, `--update` lowers them. Part of `just check` |
| `just guards` | The rules below marked "checked by `just guards`", and design literals in `App/` views (ADR 0061: counts per file in `scripts/design-literals.txt` only go down; `scripts/guards.sh --update-design` lowers them), and a `Task.sleep` in MorseKit's tests without `// timing-ok: <why>` (ADR 0076: timers take a `Sleeper`, tests move a `ManualClock`). Part of `just check`. A line that must break one on purpose ends in `// guard-ok: <why>` |
| `just test` | MorseKit unit tests (Swift Testing). Fast, no permissions needed. `just test --filter <Name>` runs one suite |
| `just test-control` / `just test-control-interface` | Native and WebKit fixtures, or the Debug bar and fixtures (test host needs Accessibility). `MORSE_CONTROL_SPEECH=1` adds synthetic speech. `just test-control-voice` and `just test-control-planner` check Parakeet and Apple Intelligence. `just control-snapshots <folder>` captures the bar offscreen. `just prepare-cua` prepares the driver required for Control and these fixtures. `just test-control-package` checks embedding. `just test-control-visual` exercises a synthetic canvas with Screen Recording and Accessibility |
| `just test-e2e` | `say` uses Daniel for consistent English prompts. Parakeet and Cohere Nano transcribe them. Reports timing, Nano's memory over 300 dictations and after switching away. Downloads ~1 GB once |
| `just test-cleanup` | Cleanup against a real provider, with timings. Needs a key (env var or Settings); costs a fraction of a cent |
| `just cleanup-timing` | Where cleanup's time goes against OpenAI (`models`, `spread`, `idle`, `beforeAfter`). Needs a key; fractions of a cent. `just assistant-timing [openAI\|openAIVariants\|anthropic]`: the assistant's real request, as built against nothing cached, first token and cached tokens; a few cents a provider (`pictures`: the brain's picture at each size, answers judged right or wrong, ~12 cents) |
| `just eval` | Synthetic test set through the real pipeline: code words right (x/30), word accuracy, ms per clip. `--model <id>` picks the speech model (`cohere-nano`; default Parakeet Clean). `--mine` scores your own recordings (`--mine messy` the messy ones); `--all` shows every prompt; `--words <file>` adds a word list, `--project <folder>` adds a project's names, `--no-boost` skips the word checker. `--set evals/holdout.json` scores the held-out set (20 prompts no word list was written against); `--set evals/prose.json` checks everyday sentences come through unchanged, with rules on as in a terminal. `--set evals/fast.json` says file names at `say -r 300`, where "dot swift" blurs (ADR 0022). `--set evals/cleanup.json` scores the cleanup gate: which dictations skip the model, and any messy one it let through. `--place terminal|editor|chat|prose` sets where the text goes (default: the set's, else terminal). `--no-code-words` skips that stage, `--no-near-misses` only its matching of misheard names (ADR 0019); `--nearby <file>` uses a file's code names as if on screen. Also prints how often each rule fired. `--json <file>` writes the summary for `just scoreboard`; `--cleanup` also scores replies from the cleanup model in Settings (API keys only: `MORSE_CLEANUP_KEY`, else the Keychain). `--local-cleanup apple` or `--local-cleanup qwen` tests an installed model without reading Settings. |
| `just must-not-act` | The assistant's acting eval: requests where the brain must not act, through the real prompt, tools and adapter; a brain gets actions only with none (ADR 0043). `--local <address> --model <id>` runs on a server on this Mac; `--anthropic <model>` or `--openai <model>` takes the key from the environment, shows the cost and asks y/n |
| `just scoreboard` | The next row of `docs/quality/scoreboard.md`, checked against `docs/quality/budgets.json`; fails if a number is over. Alone: the eval sets, then three of them again with names around (`--project .`, a screen from `evals/screens/`). `--model cohere-nano` scores that engine against its own budgets. `--cleanup` adds cleanup quality and meaning-guard rejections (a key, fractions of a cent). `--live` adds release → paste, cold start, memory and idle energy (takes over the keyboard ~6 min; stops if secure input is on). The release skill runs both |
| `just record-evals` | Record your own voice in one ~15-minute sitting: the 30 dictation prompts (`just eval --mine`), 40 assistant questions (`evals/questions-mine.json`, for `turn-bench mine`; they stop by themselves after 2.5 s of quiet) and 10 messy dictations (`evals/mine-messy.json`, `just eval --mine messy`). Clips stay in Application Support. `--redo <id>` records one again, `--part <name>` one part |
| `just run` | Build and (re)launch the app: on the check host when it answers (`run`, `snapshots`, `live-test` and `install` all do; `--here` keeps them on this Mac; `docs/check-host.md`). `just build` builds only; `just gen` only regenerates `Morse.xcodeproj` |
| `just snapshots <folder>` | Debug build, then PNGs of the popover, Settings and pill states. Snapshot word files use a fresh folder or `MORSE_SNAPSHOT_WORDS=<fixture folder>`. `MORSE_SNAPSHOT_LISTEN=1` etc. after the folder (`App/Snapshots.swift`); `MORSE_SNAPSHOT_FILM=only` films the pill’s transitions instead (`MORSE_SNAPSHOT_SCENE=speaking` selects one), and `scripts/pill-film.sh <folder>` turns them into GIFs and MP4s. `MORSE_SNAPSHOT_WINDOWS=1` instead writes `window-trace.txt`: whether every Settings route reused the main window (`App/WindowTrace.swift`). Quits Morse when done. On the check host the files are copied back into `<folder>` |
| `just install` | Release build into /Applications. What you dictate with daily should come from here: Debug transcribes 2–4× slower. With a check host: built there once and installed there and here, the same binary; a Mac that doesn't answer is skipped |
| `just release <version>` | Signed, notarized DMG and update feed for stable releases or versions such as `0.4.0-beta.1`, in `.build/release/`. Uploads nothing. Needs Savi's certificate and keys, in the release keychain (`scripts/release-keychain.sh status`); asks for its password once. `--dry-run` works without. See `docs/RELEASING.md` |
| `just live-test` | No voice needed: Morse plays `say` recordings in place of the mic while a script holds Left ⌥ and reads TextEdit. Endings kept and release → paste, median and worst. `--quiet`, `--mode hold\|tap`, `--speakers` (real mic, quiet room), `--app <name>` (the focused field there; `--open scripts/qa/field.html` etc.), `--say <sentence>`; also checks what the clipboard holds after and the place Morse picked (`docs/qa/compat-matrix.md`). `just live-test-release` for an optimized build. `--cleanup` adds a cleanup-path group, `--idle N` measures idle CPU and energy, `--json <file>` writes numbers (with cold start and memory) for `just scoreboard`. Takes over the keyboard of the Mac it runs on (the check host, when it answers): only when that Mac is free |
| `just speech-bench` | Runs the eval clips through Parakeet, other local models and Deepgram. Uses the same voices and rates as `just eval`. Measures release → text p50/p90, accuracy by stage and peak memory. `--providers`, `--runs`, `--json`. Deepgram needs a key in the Keychain; `py:` models need a venv; `cohere-*` models need `research/asr-cohere/fetch.py` first. `fa-<version>` runs other FluidAudio Parakeets, `py:mlx-<model>` mlx-audio models; `research/speech-landscape/run.sh` runs them all. `--cloud` measures ADR 0034's cloud speech providers and voices with Savi's keys (shows the cost, asks y/n; steps in `docs/research/speech-landscape.md` §7); `cd Tools/speech-bench/CloudBench && swift test` tests its adapters against a fake server. Setup: `docs/research/speech-providers.md`, `docs/research/cohere-transcribe.md` |
| `just marks-film <folder>` | Add `checkout` for paired source marks and totals. `just checkout-demo` runs the offline edit and test loop. Offscreen film with a GIF and MP4 per scene (`--looks`: the look options as PNGs; `--stills <answers.jsonl>`: each answer of a canvas bench run as the picture it ends on, plus a contact sheet). No permission, no app. Needs ffmpeg |
| `just brand` | Redraw the companion app icon, menu bar marks, wordmarks and installer background from `scripts/brand.swift` (ADR 0072) |
| `just logs` | Stream the app's logs (category `window`: how long each page switch and row click in the main window took to draw). `just turn-times [N]`: where the last N assistant waits went (default 20), step by step, median and slowest 10%, from `~/Library/Application Support/Morse/turns.jsonl` (timings only, kept while history is, ADR 0046) |
| `just format` | Fix formatting |

`just check`, `just network-guard` and `just guards` run `origin/main`'s `network-guard.sh` and
`guards.sh` (`scripts/from-main.sh`), so a branch can't loosen the checks it's judged by; to try your own edits, run the script directly.

**Several sessions share this Mac.** Each works in its own worktree, so:
- `run`, `install`, `snapshots`, `live-test` and `live-test-release` take a lock for the
  whole Mac (`scripts/app-lock.sh`) and wait while another worktree holds it, saying which;
  on the check host they also queue behind checks. `--no-wait` fails instead. Don't `pkill Morse` or `open` the app yourself; go through them.
- `Packages/MorseKit/Package.resolved` changes only with the dependencies. The recipes
  build with the committed pins; a bare `swift test` rewrites it, so use `just test`. If it
  shows up in your diff: `git checkout origin/main -- Packages/MorseKit/Package.resolved`.
  After changing dependencies, `just resolve` and commit the result.
- Edits to skills, `.claude/hooks` or `.claude/settings.json` don't take effect in desktop
  worktree sessions until they merge: those load from the main checkout. Try them from a
  CLI `claude -w` session first.

## Layout

| Path | What |
|---|---|
| `App/` | Design tokens in `Look.swift`, shared parts in `LookParts.swift`, the sidebar companion in `SidebarCompanion.swift` and bundled Allo in `Fonts/` (ADRs 0061 and 0078), the menu bar, Fix a Word, Dictation and Assistant with independent switches, shortcut editors and history, app filters and brief preview, walkthrough controls and coding review (`Coding/`), the companion beside live listening bars or a chat bubble with playback bars and a halo when Morse speaks (ADR 0075), native glass and solid controls (`AssistantGlass.swift`, `PillSurface.swift`), Dictionary and Settings in one glass window (`WindowGlass.swift`), task pickers, provider defaults and local downloads, shortcuts, recording, recovery and pasting (`AppModel/`, one file per job) |
| `Packages/MorseKit/` | All logic, as Swift package targets, each testable without the app (`MorseServer` gets made when its stage starts) |
| ↳ `MorseCore` | Shared types: audio facts, transcript cleanup, word lists and corrections, history search, coding briefs, reviewed edits, test reports, project notes and text rules and cleanup checks (`docs/adr/0005-text-stages.md`), logging |
| ↳ `MorseAudio` | Mic capture with missing-frame detection, converted to 16 kHz mono as it arrives; Morse's voice out (`VoiceOut`); in a conversation, the mic with Morse's own voice taken out: Apple's voice processing (`Duplex`), or on speakers LocalVQE (`CancelledMic`, ADR 0040, 0044) |
| ↳ `MorseSpeech` | `SpeechToText` protocol and its engines: Parakeet via FluidAudio, Cohere Nano via MLX (ADR 0030), verified downloads and Qwen3 text inference (ADR 0077); `SpeechEngines` picks one per model for the app and evaluations. Parakeet preserves digits and exact filename matches when checking a guess |
| ↳ `MorseContext` | What the user is looking at: front app, the names in the project a terminal is in (Claude Code's folder or a shell's repository, ADR 0019), the Claude app's Code sessions work in (ADR 0022) or an editor's front window shows (ADR 0045), and code names near the cursor in code places (ADR 0017); the front window’s selection, text, identity and picture (ADR 0025, 0055) |
| ↳ `MorseCodeWords` | Code names like `AppModel.swift`, explicit camel case in code places and PR and CI/CD in terminals and editors (ADR 0017). Matches near misses of project and screen names, including a blurred “dot swift” (ADR 0019, 0022) |
| ↳ `MorseInsert` | Check Accessibility and the starting process before paste. On a mismatch copy ordinary text and discard secrets. Keep restored clipboard items on this Mac after a private paste |
| ↳ `MorseKeys` | Active key bindings for each feature, including hold, tap and lone modifiers that keep recording through clicks after a one-second hold |
| ↳ `MorseModels` | Cleanup providers, assistant connections and model lists (ADR 0026, 0052), ChatGPT cleanup and answers in local builds, agent login checks, spoken questions via Antigravity and Claude Code (ADR 0053, 0054), streamed screen answers through the installed Codex CLI (ADR 0058), reviewed Claude Code and Codex proposals and local project checks (ADR 0057), cloud voices (Fish Audio, ADR 0033), keys and tokens in Keychain |
| ↳ `MorseWake` | The wake word: LiveKit WakeWord's detector on the mic, a 3 s rolling buffer, the hand-over to the recorder, and when a woken question ends (ADR 0020): Smart Turn hears whether it's finished (ADR 0035). The wake word only asks, and listens only while a brain is picked (ADR 0037). Both models in the bundle |
| ↳ `MorsePipeline` | Per-place starter filtering, ordered takes, interrupted recovery and opt-in local pause trials. Clip in, text to paste (or why not) out, or a question for the assistant (`Route.swift`, ADR 0024, 0037). The app and `just eval` both run it |
| ↳ `MorseVoice`, `MorseAgent` | The assistant (ADR 0023): sentences from a streamed answer, the speaker, Apple's voice and the fallback behind a cloud voice; one turn from question to spoken answer, with each sentence's marks; the conversation it belongs to (ADR 0040); what the brain can do, one module each in `MorseAgent/Capabilities/` behind `Capability` (ADR 0038): marks, board, canvas and walkthrough cues show (ADR 0055, 0056); opening an app, a timer and a web search act, as tool calls, only for brains `ActionGate` lets act (ADR 0043). Brains are in `MorseModels`, Kokoro and Phonon in `MorseSpeech`, the screen in `MorseContext`. `MorseControl` handles explicit tasks, routine steps, review, local and provider suggestions, Accessibility checks and input through Cua Driver (ADRs 0069, 0071). `App/Control/` owns the bar, companion and mic. Model suggestions always wait for approval. Stop leaves the bar ready for another command. Close and Esc end Control. |
| ↳ `MorseOverlay`, `MorseLocator` | The assistant’s marks, pointer targets and replayable diagrams (ADR 0028, 0032, 0055): `[[circle "Export button"]]` parsed out of the answer; the locator finds the thing (Accessibility, then text read off the picture with Vision, each with a confidence, nothing drawn below it); timed to sentences and drawn in a click-through panel per display, arrows from clear space. `morse-marks` films them, `morse-locate` runs the benchmark |
| ↳ `MorseEval`, `morse-eval`, `morse-record`, `morse-turns` | Scoring, the `just eval` runner, `just record-evals`, and `just turn-times` |
| `scripts/` | `cua.sh` prepares and verifies Cua Driver. `test-cua.sh` checks packaging. `control-interface.sh` exercises the bar with `Tools/control-fixtures/`. `ci-setup.sh` (readies GitHub's `xcode-27` runner for the beta and check workflows: newest Xcode 27.x, at least 27.1, ADR 0073), `check.sh` (`just check`), `check-dispatch.sh` (where it runs: the check host or here), `check-host-run.sh` (its side on the host), `check-host-setup.sh`, `on-host.sh` and `host-lib.sh` (the app recipes there), and the checks `check.sh` runs (`guards.sh`, `network-guard.sh`, `adr-check.sh`, `from-main.sh`), `adr-new.sh` (numbers a new ADR), `app-lock.sh` (one app user at a time), `seed-packages.sh` (a fresh worktree borrows the package downloads another checkout has; `just gen` and `just check` run it, then points them at its own copy), `reclaim-scan.sh` (what's safe to delete when the disk fills; the `reclaim-disk` skill), `release.sh` (`just release`), `release-keychain.sh` (the keychain the release keys live in), `scoreboard.sh` and `scoreboard.swift` (`just scoreboard`), `live-test/` (`just live-test`; `qa/` has its test pages), `brand.swift`, `pill-film.sh` (the pill's videos), `pin-models.py` (re-pins the speech models, ADR 0014) |
| `.githooks/` | `pre-push`, which runs `just check`. `just setup` turns it on |
| `Tools/speech-bench/`, `research/` | Throwaway measuring tools (speech engines; `research/wake-word/` for the wake word, with `livekit/train.sh` to train it and `stage/` to bench the app's stage; `research/asr-cohere/` for Cohere Transcribe; `research/assistant/` for the assistant, with the drawing prototype, `locator/`, the pointing benchmark, and `visuals/`, the board spike; `research/turn-taking/` times a whole assistant turn stage by stage on prerecorded clips, and scores how woken questions end), never linked into the app |
| `evals/` | Test sets: what `say` speaks, the expected text, the code words that must be exact |
| `project.yml` | XcodeGen spec. `just gen` makes `Morse.xcodeproj`, which is not committed. **Never edit the .xcodeproj** |
| `.agents/skills/` | Dev workflow skills (`.claude/skills` links here). Index: `.agents/skills/README.md` |
| `docs/` | Plan, releasing, decisions (`docs/adr/`), research, the release scoreboard and its budgets (`docs/quality/`). Map of every doc: `docs/README.md` |
| `SCOPE.md`, `.out-of-scope/` | What we're building now, and ideas we've said no to (with why) |

## How work happens

Feature: `grill-me` → `to-spec` (GitHub issue with "Done when") → `to-tickets` → build each
ticket with `tdd` on its own branch → `code-review` → `pr`. Bugs: `diagnosing-bugs`.
UI whose shape is still open: `concept-loop` first (Savi picks from drawn options), then
`to-spec`. Motion goes through `review-animations`.
End of a session: `retro`, and `handoff` if work is unfinished. Details in each skill.
Jobs with a recipe: `add-cleanup-provider`, `add-speech-engine`, `adr`, and `release` (only
when Savi types `/release`).

## Keeping docs current

Every PR fixes the docs it makes wrong, in the same PR. Not in a follow-up.

| If the PR changes | Update |
|---|---|
| Anything a user or contributor would notice: a feature, a setting, a permission, a network call, a `just` recipe, setup steps | `docs/guide.md` (users) or `docs/development.md` (contributors), `README.md` if its summary changes, and the Commands or Layout table here |
| A decision (the list in `docs/adr/README.md`) | A new ADR (`adr` skill), or a superseding one; `scripts/adr-check.sh --fix` rewrites the index |
| Roadmap status: something in `docs/PLAN.md` or `SCOPE.md` shipped, moved or was dropped | The status section of `docs/PLAN.md`, and `SCOPE.md` if scope moved |
| The release steps or `scripts/release.sh` | `docs/RELEASING.md` |
| The doc set: a doc added, moved or removed | `docs/README.md` |

The PR description lists the docs it touched, or says "no docs affected". Write only what's
true in the repo at that commit: no planned features as if shipped, no numbers that weren't
measured.

## Rules

- **Decisions.** Accepted ADRs in `docs/adr/` are binding. Before changing an area, read its
  ADRs (`just check` names them for the files you touch); if your change contradicts one,
  stop and propose a superseding ADR. Data leaving the Mac, storage, a dependency, a
  permission, an engine, a module boundary or release mechanics needs one: `docs/adr/README.md`.
- **Privacy.** The mic and screen are used only while the user has asked: holding the key,
  or tapped on until tapped off (● shows the whole time), or the wake word turned on with a brain picked (the mic
  stays open, with only a 3 s rolling buffer before the phrase, ADR 0020). A requested walkthrough check reads one window without recording audio (ADR 0056). Control can read the requested window and, with permission, take a picture of it. It shares the task and offered controls by request. Sharing a picture requires a separate choice (ADR 0069).
  What the user says stays on their Mac: history is kept locally (`docs/adr/0013-local-history.md`)
  and dictated text never goes into logs. Users choose cleanup, assistant, cloud voice and provider account calls
  (ADR 0052). Installed agents manage their own accounts. Only an explicit coding review can share files (ADR 0053, 0054, 0057, 0058). Only model downloads and chosen providers go online. A new kind
  of network call needs an ADR in `docs/adr/` (`just network-guard` checks). Text Morse pastes
  is marked transient so clipboard managers skip it. One exception: `just record-evals` stores
  the user's voice on purpose (scripted test prompts, started by them, kept in Application
  Support, never committed or sent anywhere). Network APIs live only in `MorseModels`
  (checked by `just guards`).
- **Speed.** Measure key release → text pasted. Don't make it slower without saying so in
  the PR, with numbers.
- **Silence never reaches a model.** Speech models invent words from silence ("You").
  Check `Audio.loudness` first (checked by `PipelineTests`, "Silence and mis-presses never
  reach the model").
- **New engines go behind the protocol** (`SpeechToText`, `Cleanup`). The app never imports a
  vendor SDK directly, and only `MorseSpeech` imports FluidAudio or MLX (checked by `just guards`;
  allowed app imports are listed in `scripts/guards.sh`).
- **Minimal UI.** The menu bar companion (dot at rest, sound bars listening, three dots
  working, `!` on a problem, ADR 0072), the pill at the bottom of the screen
  (`docs/adr/0004-bottom-pill.md`), one small popover, and the assistant's marks over the
  screen, walkthrough controls, user-opened coding review, Control bar and its pointer companion (ADR 0028, 0056, 0057, 0069). No onboarding wizards, badges or toggles nobody asked for.
- **Signing.** The default build signs with Savi's Apple Development identity (team `7V37E9XS66`)
  so macOS keeps Microphone and Accessibility grants. If grants vanish, check signing first.
  Local signing requires `morse-release.keychain-db` and betas use `beta-release` on GitHub's hosted runner; no workflow may use a self-hosted one (ADR 0015, 0048, 0059, 0073).
  Agents never unlock, export or read them, nor type into its password dialog. Only Savi does.
- **Swift 6 strict concurrency.** No `@unchecked Sendable` without a `// @unchecked: <why
  it's safe>` comment next to it (checked by `just guards`).
- **Git.** Branch and PR for everything; a hook blocks pushes to `main` and force-pushes
  (`.claude/hooks/git-guardrails.sh`, tested by `scripts/test-guardrails.sh`). The pre-push
  hook runs `just check`. Use plain commit messages without `Co-Authored-By` trailers.
  A maintainer with merge access can authorize a merge after review and verification, subject to GitHub's branch rules.
- **Writing** for people (README, PRs, release notes) goes through the `write-like-a-person`
  skill (user-level). Build logs go on savi.fyi via `debrief`.
- **Keep this file under 150 lines.** Procedures belong in skills; rules that can be checked
  belong in `just check`.
