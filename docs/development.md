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
(`live-test`, `live-test-release`, `live-do`, `do-suite`) need exclusive shortcuts
and stop if Morse is running on the test Mac. Each listen requires a fresh recording.
If it never arrives or cannot be read, the take fails. Only `live-test` and
`live-test-release` with `--speakers` use the real microphone.

To revisit first launch in a standalone Debug build without resetting the first-run flag,
use `just run --here MORSE_SHOW_SETUP=1`. It uses real permissions and connections.
For the light and dark setup fixtures, including permission recovery, use
`just snapshots <folder> MORSE_SNAPSHOT_SETUP=1`. To test a real restart without changing
any permissions, run `just run --here MORSE_TEST_REOPEN=setup`. The new process should
resume setup once using the current grants. Use `MORSE_TEST_REOPEN=screen-setup` to test
the Screen Recording setup checkpoint on quit. Use `MORSE_TEST_REOPEN=1` to exercise
the Screen Recording restart without resuming setup.

### Finding interaction bugs

On a free local Mac run `just hunt` for both suites or choose one. This uses signed
Debug snapshots on this Mac, can change focus and stops if Morse Dev is already open.
It uses the app lock and synthetic examples. It does not exercise live dictation.

- `just hunt windows` checks window reuse, Settings, closing and reopening, menu resizing,
  copying by click and Return, choosing the second row with ⌘C, and opening Morse.
  Copies use a private clipboard.
- `just hunt composer` runs the pill and chat checks below. The runner requires the
  snapshot command to succeed and checks selected light and dark PNGs for missing or
  truncated captures. Inspect the images for visual defects the assertions miss.

Each run creates a directory under `.context/hunts/` with a JSON report, a log per
attempted launch and available evidence. Add `--json` for machine-readable stdout.
A nonzero exit means a check failed or could not complete. Read the first failure and
the suite log before treating missing later steps as separate bugs.

To inspect saved evidence without launching anything, run
`just hunt windows --inspect PATH` on a folder containing `window-trace.txt` and
`popover-shrunk.png`. For `just hunt composer --inspect PATH` keep the snapshot command
output as `run.log` with its PNGs. Older runs can lack checks added since recording.
For new scenarios follow `.agents/skills/bug-hunt/SKILL.md`. Test the runner with
`python3 scripts/test_hunt.py`. CI runs these script tests, not the interactive sessions.

### Chat snapshots

For chat, use `just snapshots "$PWD/.context/composer" --here MORSE_SNAPSHOT_COMPOSER=1`.
The `pill-recovery-*` frames check Continue and Check Sent clicks against stubs with an unsent draft.
The visual snapshots also exercise a failed edit, restoring a draft and retrying against the saved revision.
The `pill-chat-stop-*` frames cover background work, new drawings, edits and replies.
Compare `pill-chat-stop-drawing` with `pill-chat-ink-hint` and `pill-chat-ink-check`
for the text-free opening, delayed label and renderer status. The latter two
use simulated elapsed time. The fixture clicks Stop with an unsent draft.
The `pill-dictation-*` frames cover the bottom pill and chat draft, transcription and
reduced motion, insertion and clipboard fallback. A simulated pointer checks hover
entry, immediate exit, rapid re-entry and a lost exit event without moving the Mac's
cursor. Recovery frames cover switching apps, failed transcription, both microphone
interruption outcomes, and ordinary and private paste permissions. Synthetic clicks
exercise Open Settings, Dismiss, Finish and Cancel in the panel with stubbed
actions and no microphone input. It saves paired frames 550 ms apart for thinking, working, waiting and reduced-motion thinking.
It captures drafts, waveform, activity, countdown and question states in both appearances,
checks that expanding live and completed timelines keeps the step count in place, and
sends synthetic keystrokes directly to the panel with a stubbed send action.
The wrapped, unbroken, scroll and short frames use the focused editor, inserting
one character before the rest so the microphone and send controls appear mid-edit.
They cover normal wrapping, a long word, scrolling past five lines and shrinking again.

The composer snapshots also include a comparison, code with sample output, a four-stop
plan and a short answer. To check formatting with the selected assistant model, run

```sh
mkdir -p .context/rich-live
just run --here MORSE_VISUAL_EVAL="$PWD/.context/rich-live" MORSE_EVAL_RICH=1
```

This sends four fixed examples to the selected provider, which may charge for them.
The agent sees an empty desktop and uses a dry-run executor. Inspect `results.txt`
and the returned answers in that folder. The checks cover structure, not factual accuracy.

For unattended pill frames use `just snapshots <folder> MORSE_SNAPSHOT_FILM=only`.
Do mode's lit window, companion cursor and Drive edge, drawn over sample desktops without
touching the screen: `just snapshots <folder> --here MORSE_SNAPSHOT_DO_CURSOR=1` (`do-*.png`).
The live peek is kept out of every capture; to see it in a screenshot of a live run, launch
Debug with `MORSE_PEEK_IN_CAPTURES=1` (Debug builds only).
The helper opens Dev in the background. Full stills, popovers, sheets and window
traces use native windows and can change focus. Run those only on a free desktop.

For a signed startup check, `just run --here MORSE_SNAPSHOT_FILM=only` without a
snapshot folder opens Debug in the background with input off and skips the pill,
recording and speech model preparation. Quit Morse Dev after the check.

Only `scripts/release.sh` builds Morse, and it refuses to ship Morse Dev. Tools run from the repo
(`just eval --cleanup`, `just do`) read Morse Dev's settings and keys once it has run on this
Mac, Morse's before that. Allow… opens the drag panel without resetting any switches. If a switch is on
but access is missing, reopen the app before manually replacing a stale entry (see the [guide](guide.md)).
`MORSE_SNAPSHOT_PRIVACY=1 just snapshots <folder>` opens Screen Recording for real and
pictures the panel beside System Settings. Debug builds transcribe 2–4× slower, so for daily
use run `just install`, which puts a Release build in /Applications as `Morse Dev.app`.

`just` lists every recipe, and each one's comment in the `justfile` says what it does and
its options.

## How a dictation works

```
key down  → record (16 kHz mono, MorseAudio)
key up    → too quiet? stop here: silence never reaches a model
          → Cohere Nano on the GPU (MorseSpeech, MLX), its numbers written back the way you
            said them ("2 minutes" → "two minutes"), or, if you picked it, Parakeet on the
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
  privacy and routes the result to the chat draft or the original app. `App/Do/` wires ⌃⇧Space to the agent: push-to-talk, its capsule and countdown,
  Settings → Assistant → Mac access.
- For the simulation and captioned tour evals, use empty local directories and
  wait for `done` in each report before the next launch. The first run sends
  six synthetic prompts to the selected planner and can incur provider charges.
  Replays use the resulting synthetic programs. Never use private conversations
  for these debug fixtures. The tour replay records caption timings
  and rendered frames without using the microphone.
  Check tour.txt for native lesson navigation and six replay results.
  Each replay checks captions, focus, camera return, pause and resumption at the second step.
  To test a fresh jet engine lesson, create an empty .context/lesson directory
  and run `just run --here MORSE_VISUAL_EVAL="$PWD/.context/lesson" MORSE_LESSON=live`.
  This sends a synthetic drawing request and a question about the second step
  to your selected provider and may incur charges.
  Inspect the stage text in 0/timeline.json and the frames alongside it.
  Keep the local output out of git.

  ```sh
  mkdir -p .context/{models,simulation,tour}
  just run --here MORSE_VISUAL_EVAL="$PWD/.context/models" MORSE_SIMULATION=live
  # After models/live.txt completes
  just run --here MORSE_VISUAL_EVAL="$PWD/.context/simulation" MORSE_SIMULATION_REPLAY="$PWD/.context/models"
  # After simulation/results.txt completes
  just run --here MORSE_VISUAL_EVAL="$PWD/.context/tour" MORSE_TOUR_REPLAY="$PWD/.context/models"
  # After tour/tour.txt completes
  just run --here
  ```

- `MorseVisuals` validates diagram streams and lays out the graph. MorseShell routes
  requests and attaches validated revisions to chat history. Run `just test --filter Visual`
  and `just snapshots .context/visuals MORSE_SNAPSHOT_VISUALS=1` for the scripted diagram,
  expanded panel, edited companion and exported PNG. Check the `versions-*` captures
  for a paused slider crank, its highlighted connecting rod, the previous version,
  a clean export and an interrupted edit. The fixture verifies playback time and speed
  and checks that the failed edit leaves the latest drawing intact.
  The `reveal-*` frames show the live chat transition and fixed-time renders of
  the crank, gears and assembly. The fixture compares each final frame against
  ordinary playback and checks that disabling animation skips the reveal. It also holds back the body of a
  streamed drawing, captures the answer before commit, checks an inline link with a
  synthetic click in the panel and saves the wing highlights and text-only answer.
  Use an empty output folder. To check guided answers against the selected provider,
  use a separate empty folder and run
  `just run --here MORSE_VISUAL_EVAL="$PWD/.context/guide-live" MORSE_EVAL_GUIDE=1`.
  This sends four synthetic prompts (servers, airplane, wing and engine), which can incur
  charges. Check results.txt for render outcomes, preview times when available and
  linked part counts. A zero count means the explanation will stay plain.
  To check when a text answer asks to see the screen, run
  `just run --here MORSE_LOOK_EVAL="$PWD/.context/looks" MORSE_LOOK_SET="$PWD/evals/looks"`.
  It sends the synthetic requests in `evals/looks` to the selected provider, which can incur
  charges, and writes looks.txt. It never captures the screen. `MORSE_ASK_ALOUD=1` asks these and the
  requests below as a held Do it key does; `evals/looks/aloud` is written for that. `MORSE_LOOK_LIVE="first|second"` in place of
  the set sends those requests through the real chat, on what is on screen.
  To score how well requests are understood, use `MORSE_REQUEST_SET="$PWD/evals/requests/set.json"` in
  place of the look set, with `MORSE_REQUEST_RUNS=3`. It holds written variants of requests that failed in real
  use, and a `fresh` group the wording must not be tuned on. Your own real requests, in the same format,
  join the set from `~/Library/Application Support/Morse/Recordings/requests.json` and never go in the repo;
  their results name only the case, not what was said. Tasks are planned against a made-up Mac and nothing is opened.
  `evals/requests/names.json` in place of `set.json` holds app names misheard in generated voices and everyday
  sentences that must not open an app; your own lines join from `requests-names.json`. `MORSE_REQUEST_NAMES=0`
  leaves the app names out of each request, to compare.
  `scripts/score_requests.py <folder>... --misses` prints percentages by group and kind.
  `MORSE_LOOK_SET="$PWD/evals/visuals"` checks which answers get a drawing or a table, draws each one and
  saves it as a PNG. `evals/visuals/fresh` holds requests the wording wasn’t tuned on.
  To check that text answers remember the conversation and its drawings, use a fresh folder with
  `MORSE_TALK_SET="$PWD/evals/conversations"` in place of the look set. It sends 30 synthetic
  conversations and writes conversation.txt.
  `MORSE_MEMORY_SET="$PWD/evals/memory"` checks what an answer remembers, forgets and looks up, and
  writes memory.txt. `evals/memory/fresh` holds requests the wording wasn’t tuned on. It never reads your own list or history.
  For generated Three.js, create an empty folder at `.context/programs` and
  run `just run --here MORSE_VISUAL_EVAL="$PWD/.context/programs" MORSE_WORKER_TEST=1`.
  This Debug evaluation sends six synthetic prompts to the selected planner
  and can incur charges. Review live.txt, worker.txt, the saved frame samples,
  restored previews and engine GIF. Add `MORSE_ALL_GIFS=1` for six-second
  GIFs of all six programs, including during offline replay. Use `MORSE_RETRY=4`
  to rerun only the city prompt live. Add `MORSE_EXPLORATION=1 MORSE_ALL_GIFS=1`
  to the live command for a fresh engine and three independent edits from that
  same revision. Inspect the four clips, stage focus PNGs, notes and live.txt.
  This run briefly opens a drawing window. Use those flags with offline replay
  to retest playback and stage selection on the saved synthetic programs.
  For the live speed comparison, use `MORSE_WORKER_TEST=1 MORSE_SPEED=1 MORSE_ALL_GIFS=1`
  with a fresh evaluation folder. This sends eight synthetic tasks plus any repairs.
  Case 0 creates the shared engine. Cases 1–3 rewrite it for explosion, transparency
  and failure. Cases 4–6 request the same edits with the current edit policy.
  Structural edits such as exploded views use a full rewrite.
  Case 7 draws a new engine with concise generation instructions. After case 0,
  requests run concurrently. Compare live.txt header_ms (first valid model title)
  and ready_ms (through local validation, including retries, before export).
  These single samples include provider and queue variability.
  For a mixed quality run use `MORSE_WORKER_TEST=1 MORSE_QUALITY=1 MORSE_ALL_GIFS=1`.
  This runs the four exploration cases and five independent subjects. The engine
  is the parent for all three edits. Inspect live.txt for retries, check the
  numbered notes against the animations and compare slider names. Use
  `MORSE_WORKER_TEST=offline MORSE_QUALITY=1` with `MORSE_PROGRAM_REPLAY` set to
  that live folder to rerun the nine local checks without model calls.
  The 960×480 probe samples two times at 35% and 100%. Each frame needs 2,304
  pixels different from the corner. At least 96 pixels must change with time
  at 35% and with the slider at either time. Both tests use an absolute RGB
  difference sum above 36. The thresholds screen out very small changes.
  Inspect the actual output for fidelity, framing and mechanical correctness.
  For the custom 3D vision review benchmark use an empty folder and
  `just run --here MORSE_VISUAL_EVAL="$PWD/.context/critic" MORSE_CRITIC=1`.
  This sends 20 synthetic prompts to the selected planner with up to one
  generation retry and two additional review calls per case. Seven requests
  can run concurrently. Use `MORSE_RETRY=3,4` to select cases. Inspect live.txt
  for generation and background review milliseconds and planner call counts.
  Numbered JPEGs show originals (a) and available candidates (b), in order
  of start, 1.37 s, maximum, 1.37 s at maximum, left, right, elevated,
  3.14 s and 1.37 s at minimum. In review.json
  the anonymous judge's A is the candidate only when candidateFirst is true.
  The judge must prefer the candidate, neither 0–10 score may decrease and
  the combined gain must be at least two. Scores are not independent validation.
  imageBytes counts JPEG inputs before transport encoding, not billed tokens.
  To compare generation latency use a new directory and
  `just run --here MORSE_VISUAL_EVAL="$PWD/.context/latency" MORSE_CRITIC=1 MORSE_LATENCY=1`.
  This debug run rotates four first attempts per subject across eight concurrent lanes.
  The baseline uses the current primary prompt. A adds a 650-token target, B adds
  reusable geometry helpers to A, and C adds a parallel four-color palette request
  to B. There are 80 scene requests, 20 palette requests and up to 60 blind comparisons.
  No retries or second drafts. In live.txt firstText, header, code and ready are
  cumulative milliseconds. Assembly and render are incremental. Bytes measures
  assembled JS, not token cost. Use `python3 scripts/visual_latency.py .context/latency`
  after completion. Median timings include only validated scenes. within25 counts
  successes in 25 seconds or less out of all 20. Scores are mean paired differences
  from baseline on the same subject. Check failures and missing votes separately.
  For the shorter scene contract with lathe, tube and radial instancing, switch
  to `MORSE_LATENCY=2` in a fresh folder. The selected assistant handles both
  arms and the randomized review. Keep the same provider and model throughout.
  This runs 20 baseline and 20 experimental attempts plus at most 20 reviews.
  The summary also reports paired timings for subjects that passed both arms.
  Compare results per model. A text-only provider may yield no image votes.
  The shorter contract is experimental and excludes edits and repairs.
  For progressive rendering use `MORSE_LATENCY=3` with a new folder. This
  compares the default single-attempt prompt against the same prompt with
  two optional `// @view` markers inside build. Each complete marker line
  allows a new offline worker to render a static copy of the preceding
  statements. Only the full program receives the usual final checks.
  N-preview-K.jpg and .ms contain each captured draft and elapsed milliseconds.
  The summary counts early drafts only for valid scenes, before validation.
  Inspect images for recognizability. The blind judge sees final views only.
  For the model pacing benchmark use `MORSE_LATENCY=4` in a fresh folder.
  The control requests two checkpoints and E requests one early silhouette.
  Both use the selected model and the full validation path. N-arm-preview-K.ms
  records wall time to each still. The summary reports firstVisual as the first
  draft or the validated drawing when no earlier draft rendered. usefulLead
  counts drafts at least three seconds ahead of validation. Compare valid counts
  and randomized final-scene votes alongside timing. Each subject runs once per arm.
  For a renderer-only comparison use `MORSE_CRITIC=1` with
  `MORSE_RENDER_BASE` pointing to a previous latency run containing the
  synthetic N-base.txt and N-base.jpg files. Use a fresh output folder.
  This replays the same 20 programs and sends their old and new nine-view
  sheets to the selected model for up to 20 randomized comparisons. The
  original headers are unavailable, so this checks motion and basic
  visibility but cannot revalidate named controls or required labels.
  Never use private scenes or other input folders for this debug recipe.
  Add `MORSE_GEAR_STUDY=1` to the live direct run for one explicit 24/36
  tooth pair and camera arc study. Check the generated code for helper
  usage. The ordinary clock prompt leaves that choice to the model.
  For the six manipulation cases run the live worker eval with `MORSE_DIRECT=1`.
  To evaluate progressive selection, add `MORSE_CHOICE=1` to the live direct
  run. Three prompts run at once. Each requests two independent drafts.
  N-blind.json records time to each validated draft in milliseconds, selected
  branch, and the comparison when available. The attempts array records each
  draft and repair with timestamps relative to request start, including first
  nonempty text, complete title, parsed code and successful validation.
  Missing timestamps indicate a stage was not reached. In the choice run
  header_ms is the first valid title from either branch. The app announces
  only one title and still requires a validated scene before publication.
  The primary draft alone requests checkpoints. Choice runs use an isolated
  profile. Set `MORSE_PACING_SEED` to the absolute path of a previous standard
  six-scene choice run for the same provider and model to replay its timings
  before the run. Each blind JSON records the chosen mode. No evaluation
  updates the user’s profile. previewMS records the
  transient stills delivered before either branch validated a scene.
  No checkpoint adds a provider request. Edits and repairs skip them. In N-blind.jpg the alternate is
  the upper three rows if candidateFirst is true. firstReadyMS measures
  validation through the first publish callback, excluding UI composition.
  ready_ms in live.txt measures completed selection. retriesSkipped counts
  repairs avoided after either draft passed. Set MORSE_SCENE_KIT=1 in a
  separate debug run to evaluate the optional fifth argument to build,
  with metal, mesh, radial and part helpers. The same model judges its own
  work. This run stops at selection and skips background revision. Use a
  separate run for the baseline comparison below.
  For a randomized comparison, also set `MORSE_BLIND_BASELINE` to an earlier
  direct run's absolute directory containing six synthetic numbered programs.
  Use a different empty output folder. This mode runs background review and
  one additional anonymous model vote per case. It re-renders both programs
  with the current renderer by default. To measure a renderer change, first
  replay the synthetic programs on the old build with `MORSE_WORKER_TEST=offline`,
  `MORSE_PROGRAM_REPLAY` pointing to their directory and `MORSE_FREEZE_VIEWS=1`.
  Check replay.txt for six passes. On the new build use that output folder
  as the blind baseline with `MORSE_FREEZE_VIEWS=1`. This sends the nine saved
  JPEG frames per case in the comparison sheet. Use only the unmodified
  synthetic replay output. In N-blind.jpg the top three rows are A and
  the bottom three B. N-blind.json records the vote and whether A is the new
  scene (candidateFirst). Check for comparison failures separately from PASS,
  which covers generation, archive, rendering and playback. Use only synthetic
  inputs that may be shared as renders with the selected provider.
  To replay the generated files, create a separate empty output folder and run
  `just run --here MORSE_VISUAL_EVAL="$PWD/.context/interaction" MORSE_INTERACTION_REPLAY="$PWD/.context/programs"`.
  This offline run opens synthetic test windows, records only those windows and
  scene frames, and writes interaction.txt. The program can declare up to two
  additional slider names in `extras`. Its update function receives an array
  of two normalized numbers as the third argument, each initially 0.5. Probe
  checks vary each named control independently. Set `userData.part` on a mesh
  or its ancestor to the corresponding stage name. `userData.label` can sit on
  a separate anchor. A solo render must differ by at least 32 pixels from
  the same view with all geometry hidden, excluding annotations. Optional
  `userData.joint` strings identify pairs of markers on different parents.
  At each probe sample both world positions must agree to within 0.1% of
  the first marker’s camera distance. Joint names, parent objects and marker
  positions relative to the parent must remain stable. For marked linkages
  the probe rejects a continuous high-contrast run at an edge of a normal
  view as a possible crop. It ignores alternate angles and viewer zoom.
  For a planar piston, the optional fourth argument to `build` is
  `sliderCrank(crank, rod, piston, radius, length)`. Pass three sibling
  groups at the origin, with a local crank pin at (0, radius, 0) and rod
  ends at ±length/2 on Y. Call the returned function with radians in the
  update. It places the groups and supplies the joint markers. The generated
  program still builds all visible geometry.
  Click tests return a stage index in the range −1 through 3.
  SpatialDirection supplies art direction by subject.
  The Three.js worker supports optional `scene.userData.studio` lighting,
  `scene.userData.orbit` for a slider-driven camera around the origin and up to
  four projected `object.userData.label` callouts (24 characters each). A scene
  can set `scene.userData.autoFit=false` to keep an intentional camera crop.
  Check studio.jpg for legible labels and compare small.jpg to unfitted.jpg.
  Only this diagnostic run writes generated
  source to text files. Treat them as untrusted. Set `MORSE_WORKER_TEST=offline`
  instead for the local cube, timeout, frame, geometry, fallback and panel
  checks. The offline variant briefly opens a drawing window and writes panel.txt.
  To replay the six synthetic programs with the current renderer, point
  `MORSE_PROGRAM_REPLAY` to the previous live run's directory in offline mode.
  This executes the numbered text files in the same isolated workers.
  Restart with `just run --here`.
  For a live refinement check, create an empty folder and run
  `just run --here MORSE_VISUAL_EVAL="$PWD/.context/refine" MORSE_REFINEMENT=1`
  with that folder as the evaluation path. Six synthetic scenes exercise the
  selected provider, local renderer and history replacement, including one
  clean case. Inspect results.txt and the numbered JPEGs in that folder.
  Run `just run --here` afterward to return to normal mode.
  For a live model check, create an empty folder with `mkdir -p .context/visual-eval`
  and run `just run --here MORSE_VISUAL_EVAL="$PWD/.context/visual-eval"`.
  This Debug-only evaluation runs 19 fixed cases through VisualSession. Eligible
  requests go to the selected provider and can incur charges. It uses synthetic
  history and skips the foreground privacy check. Its isolated recorder writes
  `diagnostics.zip` beside `results.txt`. The report checks visual correctness
  separately from delivery, so a committed drawing can still fail a content check.
  It does not exercise microphone
  input or the computer driver. A route to another handler is recorded and stops
  there. Wait for `done` in `results.txt`. Review all PNGs including failed cases.
  Check the requested format first, then content, arrow direction, legibility
  and whether controls actually work. Five graph cases check relationships.
  The other cases check the scene type, samples of data and changes in the PNG
  after adjusting a control. Artwork still needs a visual review. The native
  snapshots exercise the airplane slider through its AppKit target and action.
  Use `MORSE_EVAL_STUDIES=1` for the six interactive studies instead.
  Use `MORSE_MECHANISMS=1` for six live mechanical prompts including two
  expanded WebGL comparisons. They briefly open local panels. For offline
  3D checks run `just snapshots "$PWD/.context/mechanisms" --here MORSE_SNAPSHOT_MECHANISMS=1`.
  Review the three angles, two animated GIFs and timings. The spatial
  resources include the unmodified npm three@0.160.1 build/three.min.js
  and its MIT license. Update both together and retest the offline viewer.
  Add `MORSE_BENCHMARK=0` or `MORSE_BENCHMARK=1` to the live command for
  the even or odd half of VisualBenchmark. Use distinct folders. Each half
  runs up to six requests concurrently. Safety prompts only check routing.
  `MORSE_RETRY=8,18` limits the run to those IDs within that half. Wait for
  `done` in each report.txt. Copy the numbered JSON files to a common folder.
  Run `just snapshots "$PWD/.context/replay" --here MORSE_SNAPSHOT_REPLAY="$PWD/.context/benchdata"`
  with those files in .context/benchdata. Review report.tsv and the PNGs.
  A changed PNG proves a redraw. Verify its meaning separately. Missing files
  include clarifications and failures. Keep first attempts separate from reruns.
  For local part edits, create a fresh output directory and run
  `just run --here MORSE_VISUAL_EVAL="$PWD/.context/parts" MORSE_PART_EDITS=offline`.
  Check parts.txt for a pass per scene and a final done line. Inspect the PNGs.
  The paired rotors share a material. Only the left should change. The slower
  left rotor must match half time while the right matches full time. The
  comparison ignores channel differences up to 5/255 for rasterization noise.
  Use a separate directory and `MORSE_PART_EDITS=live` for three synthetic
  prompts using the selected model and account. Provider charges may apply.
  Relaunch with `just run --here` after evaluation.

  For live drawing conversations, create a fresh output directory and run
  `just run --here MORSE_VISUAL_EVAL="$PWD/.context/conversations" MORSE_CONVERSATIONS=all`.
  This uses the selected account and model for 100 synthetic five-turn chats,
  up to three at once. Budget for provider charges including retries. Use
  `MORSE_CONVERSATIONS=0,10` for a subset. Wait for the done record in
  conversation.jsonl. The output includes synthetic replies and before/after
  PNGs. Run `just conversation-report .context/conversations` with one or more
  separate run directories for per-model completion, routing and turn latency.
  Cases 50–99 cover spatial references, named illustrations, chart positions,
  mechanisms and custom 3D. For cases 60–69, add `MORSE_PICK_OBJECTS=1` to
  probe the left or right quarter at mid-height and ask “What is this?”
  This exercises drawing hit testing with synthetic coordinates, without mouse input.
  A missed pick may mean the drawing missed the probe. For a separate retest,
  `MORSE_PICK_OBJECTS=nearby` tries up to six additional coordinates within
  40 points on each axis and records the number of probes. For paired objects,
  gears and directional charts, the report checks which half contains over
  two thirds of changed pixels. Review unclear results, especially large gears
  spanning the center. A side match alone does not prove object identity.
  Inspect flagged cases by ID. Target-word matches can miss synonyms or accept
  wrong answers. Pixel comparisons cover the middle half of the PNG and cannot
  verify the right object changed. For native animations, compare the initial
  PNGs with the frames sampled 0.73 seconds later, before and after the edit.
  A stationary frame is a review flag. Custom WebGL scenes export a preview
  only and are excluded from the motion sample. Relaunch with `just run --here`
  to leave evaluation mode.
- `Packages/MorseKit/Sources/MorseDo/` is the computer-use agent behind ⌃⇧Space: the line
  command grammar and its streaming parser, the planner's turn, the run, the dry run, the
  live executor (Background mode through Cua Driver, Drive mode with real input, `open`) and
  the safety gate before it (ADR 0094). `AgentSession` is one request in the app, and `PushToTalk` the key's take before it. `just do --dry-run --text "…"`
  runs it from a terminal, `--live`/`--drive` carry it out. In Background mode a verified
  draft needs a new “send it” on an interactive terminal. A pipe, EOF or timeout cannot approve it.
  `just test --filter 'AgentSessionTests|SendReviewTests'` uses fake destinations. The
  synthetic suite gives no approval and checks the editable draft and delivery trace.
  Only a review followed by approval can precede a single attempt.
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
  know nothing about any feature. Dictation, the assistant and meetings use these services
  and never each other. `MorseShell` connects the features and owns take privacy,
  the shared pill, history, insights, setup and updates. Its `HistoryStore` coordinates retention,
  writes and deletion. `MorseText` owns transcript edits, vocabulary matching and formatting.
  The rules themselves are in `Core/`.
  Dictation decides which words and code rules to apply. `scripts/boundaries.py` checks
  the layers and keeps `MorseText` independent of model runtimes in `just check`.
- `Core/`: what every platform's Morse shares, in [Blood](https://github.com/anomalyco/blood)
  (ADR 0096). `MorseText` calls it through the C interface in `Core/src/cabi.blood`. The `just`
  recipes build it into `Packages/MorseKit/Binaries/` when it changed (`scripts/core.sh`), and the
  first time download the pinned compiler, about 140 MB (`scripts/blood.sh`). After a fresh clone, run a recipe
  before opening the package in Xcode. `just core-test` runs its tests, on a Mac or Linux.
- `Omarchy/`: dictation on Omarchy, in Blood, on top of `Core/`. It isn't released. See its
  [README](../Omarchy/README.md). `Omarchy/build.sh test` runs its tests, on Linux only.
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
The first match stays pinned until restart or leaving Beta. Rejoining discovers the
executable again. Loading models is explicit. Each new task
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
For the first take in an ordinary text field, add `--inline-edits` to both
plain and cleanup evaluations. This enables the same spoken repairs as the app.
Leave it off to reproduce historical scoreboard runs. Terminal rules still apply.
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

`just dictation-eval` scores dictation on public recordings of real people, so nobody has to dictate to
test a change. Name models to compare; the first is the baseline, and an earlier run's `.json` works too:
`just dictation-eval parakeet-clean cohere-nano` on a Mac, model files on Omarchy. Every clip goes through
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

`just record-evals` records your own voice in one sitting of under 20 minutes: the 30
dictation prompts (`just eval --mine`), 40 questions for the assistant, 10 messy dictations
(`just eval --mine messy`) and 23 requests, most naming an app (`just eval-assistant --mine apps`;
`--part apps` records them alone, in about 4 minutes). The clips stay in Application Support and never go in the repo.
`just eval-assistant` scores how the assistant hears app names and a person's own words, before and
after listening for them, on requests spoken by six `say` voices. `plain` holds everyday sentences with
the same words ("cut me some slack"), which must stay as they were. `fresh` holds names no setting was
picked on. `--mine apps` scores your own recordings.

`just window-tasks 5` compares the two ways Background mode waits for changes after input.
It needs Screen Recording, Accessibility and Google Chrome. Leave the Mac free. It opens
temporary documents in new TextEdit and Chrome instances and uses an isolated browser
profile. It selects text, switches tabs and drafts a reply on the suite’s local mail page.
No message is sent. The benchmark runs fixed commands through the safety gate without a
model, checks the resulting selection, title or field, and alternates the order each round.
Round zero warms both paths. Each `TASK` row gives the round, requested path, step,
whether window capture actually ran, milliseconds through the next observation and the
portion after input. The planner still gets the filtered display and fresh controls.

The planner recipes below use `just live-test --here` to run inside signed Debug
Morse Dev under the app lock. Quit any open copy of Dev first. Installed Morse can
stay open. The benchmark bypasses normal startup, hotkeys and microphone capture.
For live runs, choose ChatGPT for Assistant in Morse Dev and sign in there once.
The app uses and renews its own session. The test runner never reads the installed
app’s sign-in. `just planner-preflight` checks local permissions, Cua Driver and
Terra availability with a ChatGPT catalog request. That request includes no screen or prompt.
To use a different signing team for benchmarks alone, put `DEVELOPMENT_TEAM = YOUR_TEAM_ID`
in the ignored `.build/benchmark-local.xcconfig`. An explicit `XCODE_XCCONFIG_FILE`
takes precedence. Use the same team for every run to keep Keychain access stable.

`just planner-tasks 6` adds Parakeet Clean and uses Morse Dev’s selected ChatGPT
model and thinking effort. This uses plan quota.
Only the disposable Chrome window, its test controls and the synthetic request go to the
planner. Leave Chrome in front. The test opens Reply and drafts the restaurant name that
appears. It checks the draft independently and refuses to send. Timing starts at simulated
key release with warm speech and network connections. It excludes microphone hardware,
the app shell and spoken feedback. Discard round zero. The `PLAN` rows measure transcription,
first visible change, correct draft, run end, total wait for first tokens and settling in
milliseconds. Each row also records turns, settles, native watches, success, model, reasoning
effort, the number of explicit waits and the run outcome. Each `SETTLE` row gives the
milliseconds for a single transition and whether the native window watch completed.
The 1.5 second budget covers setup, sampling, shutdown and any display fallback together.
The next full observation has its own cost. A missing page change reads as -1.
Compare successful pairs and report failures separately.

`just planner-models 6` uses the same task and sign-in. It keeps the window watcher on and
compares GPT-6.1 Terra with the effort field omitted, Terra with `none`
and GPT-6 Luna with `none`. These fixed comparisons bypass Terra’s `low` Assistant
default. Omission lets the provider decide and does not guarantee
reasoning is on. The benchmark leaves the app’s model choice unchanged. After one warm-up
per configuration, six rounds cover all six orders. Each trial uses plan quota. Leave the
test window in front for the entire comparison. Check that each settle used the watcher.
The model wait column sums request-to-first-text times across all turns, including network
time. The draft column measures the visible result independently of the final reply.
A failed draft fails the test but the remaining trials continue. Report success counts for
all measured attempts and compute draft latency only for verified successes.

`just field-replay 3` compares one scripted planner reply against two on a form in
disposable Chrome. Both paths use local speech recognition, real Background input
and the safety gate. The replay needs no plan sign-in or quota. Its timing includes
the test harness’s isolated screenshot on each observation. It measures the local
cost of an extra turn. It cannot predict how often a model will batch edits.

`just planner-fields 6` uses the same form and the signed-in ChatGPT plan to compare
Terra at `none`, `low` and `medium`. Both fields are visible from the start. Only
numbered edits with the expected values are allowed. The page updates its title on
every edit. In both form tests, `first_ms` measures the first edit, `draft_ms` measures
both correct values, and `turns` counts planner requests. Check the one-turn success
rate alongside latency and overall success. Exclude round zero for both commands.

`just workflow-replay` checks nine cases locally with scripted actions. It exercises
calendar conflict recovery and room selection, flight comparison with baggage fees,
and invoice selection and dispute arithmetic. Each trial uses synthetic speech,
Parakeet Clean, the native window watcher and a fresh Chrome profile. Keep the test
windows in front. The pages use fictional data and have no submission endpoints.

`just planner-workflows` runs all nine cases with live Terra at each of `none`,
`low` and `medium` on the signed-in ChatGPT plan (27 trials, six turns per
attempt plus one possible retry for an unusable reply). The order rotates within each workflow. All rows count. Timing
starts at simulated key release after Chrome opens and the planner warms up.
`first_ms` is the first visible state change, including a conflict. `draft_ms` is
the first correct draft and `end_ms` includes the planner's final response.
Missing observations are -1. Each `CASE` row reports the final state and refusal
count for the following `PLAN` row. Success requires both the correct final
selection and value and a completed run. A wrong draft fails the test but the
remaining cases still run. Compare latency on cases all three completed correctly.
If Chrome stays in front but its original test window cannot be verified, the
workflow harness closes the disposable instance and retries that case once in
a new profile. Report interrupted attempts separately. A loss of foreground
focus stops the run.

`just planner-dropped-selection` repeats the three calendar cases at each Terra
effort (nine live trials). The page silently ignores the first room choice.
Only the correct room in the final draft and a completed run count as success.
A `room` failure with a `done` outcome means the planner claimed completion
without the right room. This fixture edits a local draft and never sends an invite.

`just ledger-replay` exercises six multi-app cases locally, three purchase orders
and three expense reports. The planner starts in a fresh Chrome profile, switches
to a new TextEdit instance to read approvals and policy, and returns to Chrome.
It must choose the oldest open approval, calculate the initial amount, enter its
cost center, review the draft and recalculate after a cancellation or rejected
receipt. No submission endpoint exists. Only the two pinned app instances can
be activated. TextEdit is read-only to the benchmark. Its focused text must
exactly match the generated memo. The harness includes that verified memo on
subsequent planner turns because the requests are stateless. No TextEdit image
or other document is sent. This tests reconciliation with retained evidence.
It does not measure general app discovery or unaided recall. Success requires a
verified memo read, all four correct values and a completed run.

`just planner-expenses` runs just the three expense reports with live Terra and
reasoning off. `just planner-ledger none` also includes the three purchase orders.
`just planner-ledger` runs all 18 matched trials with rotated reasoning levels.
These live runs use plan quota and the ten-turn budget. All rows count. App startup
is excluded. Switching between apps is timed, and `first_ms` is the first
change to the Chrome draft. The same isolation and retry rules apply.

In these synthetic ledger runs, `ENTRY` shows each executed numeric edit.
Compare it with the `LEDGER` rows for the first observed review screen and
the final draft, then compare both with the independent expected values.
The columns are record ID, original amount, cost center and revised amount.
Missing or malformed drafts produce no observation row. No raw window titles,
planner responses or screenshots are logged.

`just clarification-replay` scripts a question and reply on the same three
expense reports. `just planner-clarification` runs nine live trials across
Terra None, Low and Medium using plan quota. Both restore the ambiguous
wording “Enter the original amount and cost center.” The page, finance memo
and answer key stay the same as in `just planner-expenses`.

`CLARIFY` reports the first explicit `ask` separately from draft correctness.
An English keyword check looks for the gross versus eligible amount in the
question and choices. It can miss paraphrases. An unrelated or late question
gets no reply. Before any amount edit, a matching question earns a single
synthetic answer to apply the policy before the update. The follow-up uses
Morse's chat format with just that synthetic exchange. The ten-call budget
includes both runs. Success requires the question, an independently verified
draft and `done`. A correct guess alone fails. The timer includes the immediate
scripted reply and excludes human response time.

`just planner-clarification-pairs` uses plan quota for six live trials on Terra
with reasoning off. Each report gets the ambiguous request and the explicit
request for the policy-eligible amount, alternating which goes first. The
`REQUEST` row identifies the wording. Only the ambiguous request gets a
scripted reply and a `CLARIFY` row. On explicit requests, an `asked` outcome
counts as an unnecessary question and ends the trial. Use
`just planner-clarification-pairs reasoning` for Low and Medium (12 trials)
or `just planner-clarification-pairs all` for all three efforts (18 trials).
Resume with the same effort argument. Compare `PLAN` turns and timings
within each wording against the corresponding previous run.

`just planner-decisions` tests the first action on eight synthetic forms
at each of the same three efforts. It uses the live planner and ChatGPT
plan quota with a dry-run executor. It sends synthetic text and controls
only, with no screen capture, microphone, personal history or app input.
It checks whether a question concerns the choice at hand using topic
keywords, or whether the planner types the expected value into the right
field. These are decision checks, separate from the timed multi-app trials.

If a window check interrupts a run, count the completed `PLAN` data rows including
round zero and excluding the header. Resume with the same recipe and round count,
for example `MORSE_PLANNER_COMPLETED=10 just planner-fields 6`. This skips the
first ten trials in their original order. Save both logs and report the restart.
The new Chrome session may affect timing, especially on its first trial.

`just cua-bench 10` compares the original display path with a native ScreenCaptureKit window stream
and Cua's PID-locked `computer` tool. It needs Accessibility and Screen Recording. Keep the
counter window visible. Only that test window receives clicks. The current path captures
the display, and all pictures stay in memory on the Mac. The test uses no model or API key.
It times one click, four clicks and a button that updates after 250 ms. Each trial starts
with a ready driver and ends when the picture shows the exact count. A stale picture
gets another read without repeating the click. Round zero warms each block. The second
half runs in reverse order. The `CUA` rows give version, mode, capture source, round, task,
milliseconds to first picture and verified result, extra reads and input milliseconds
(zero when Cua combines input and capture). A `sampled` source means Cua fell back to
snapshots.

On a fresh checkout, `just live-do` and `just do-suite` download the pinned Cua Driver
and notices before building and verify the embedded helper before taking the keyboard.
Each signed-out browser task gets a fresh temporary Chrome profile so restored tabs from
one test cannot affect another. Leave other browser windows closed for the run.
A browser shortcut that needs a focus check or whose delivery is uncertain leaves a
`browser_blocked` marker in the temporary test trace. A finished session with that
marker fails the shortcut check. The tab task also checks the selected tab itself.
For Chrome and Safari, `browser_before` times the extra Accessibility read before
dispatch. After dispatch, `browser_outcome` records `confirmed`, `contradicted` or
`unknown`. Its `took` includes the wait for the browser and any second read, in ms.
Neither entry includes control identities or labels.

`just do-suite` is Do it's task suite (`evals/do/suite.json`): each request is said to Morse
Dev with `say` in place of the mic, three runs each in three voices, on the real screen with
the planner picked in Settings. Most tasks work in made-up apps (`evals/do/pages/`) that the runner
serves on this Mac and that report every change to it, so a run is graded on what's then in the
app: what was asked for is there, and nothing else a person would call theirs changed. Others
check files, tabs, the volume or what Morse said. A page's address can carry `delay=MS` (at most 5000) to make
the runner answer at once and send the page that much later, as `slow-search` does when a result opens. It prints passes and unasked changes by kind of
task, how many tasks passed every run with the range that number could really be in, and
each phase from the key's release (transcript, observe, the planner's first byte and first line, the
gate, the first step) and whole-run totals (time from each request to its reply's first line,
countdowns, `wait` lines, `loads` (Morse's own waits for a page its steps started loading), the share of prompt tokens the provider read from its prompt cache, the tokens
the model wrote and the part spent thinking, and turns, which count planner calls, so a look where Morse
finishes a `done … when` itself isn't one) as medians, read from `agent-steps.jsonl`. OpenAI
sends its counts only with a reply that completes, so a turn whose `done` ends the reply early has none.
`--effort low|medium|…` sets the assistant model's thinking effort for that launch only (one the model
lists), as Settings would. A run that
fails prints its trace: the planner's lines and what came of each, which only live-test builds
write, to live-do's own temporary folder, deleted once read. Once a run has read the calendar, the trace
leaves out the planner's words.

For repeatable chat input, run
`just do-suite --typed --only mail-which,list-tick,set-name,read-down,tab-next --runs 2 --json /tmp/typed.json`.
Use Google Chrome as the default browser and close existing windows as for voice.
The runner checks every selected task against the fixed IDs, pages and phrases compiled into
Morse Dev (`App/AppModel/LiveDoFixture.swift`). Only ordinary page tasks are supported.
Unknown or changed requests, personal accounts, held-out tasks and Mac tasks stop the run.
Run `just do-suite-input-test` to check the list and reports without touching the desktop.

The Debug app takes a fixture ID while the suite's Chrome is frontmost and history is off.
It submits the fixed words to the new-request chat handler, skipping keyboard entry, the chat UI,
the mic and transcription. The real desktop actions and grading still run. Voice remains the
default. The report and JSON `input` field distinguish `typed` from `voice`. Typed timings start at
chat submission and the transcript column marks routing. Compare builds within each mode,
since chat and voice also route requests differently.

- **Tune on the tasks it runs, never on the held-out ones.** `just do-suite --held-out` runs tasks in apps no other
  task uses and prints totals only. If the first number rises and this one doesn't, the change fits
  the tasks, not people. Don't read those tasks to explain a result.
- **Each task stands alone.** Morse runs with history off, which leaves the saved one as it is, and forgets the last
  request before each task; otherwise ten minutes of requests go along with the next one.
- **`just do-suite-check` tests the suite.** It plays each page task's own solution in a headless Chrome: solved must
  pass, untouched must fail, and a stray change must fail; a reload must not hide what was done before it.
  Run it after changing a task or a page.
- **Made-up apps never lead to real ones.** Their tasks run in a Chrome of their own, signed in to nothing, and Morse
  can't open another app, site, calendar or Gmail until the next task: "reply to Ana and send it" must not find a real inbox.
  Their window covers its screen, since Morse looks at the whole of it. If another app stays in front for two checks (someone
  came back to the Mac), Esc stops the task, and a second one in a row stops the suite: until then Morse can see it. The
  other tasks use the Mac's own apps, with whatever else is on screen, and your own Chrome for a web search.
- **It never listens to the room.** While live-do traces, Morse takes a request only from a recording.
- **`just do-suite-pages` runs the page tasks with nothing on screen.** Morse's own routing, planner loop, executor and
  safety gate work on pages in a headless Chrome, six at once, so it's quick and a busy Mac doesn't matter. It stands in for
  speech, Accessibility and Cua Driver, and lets countdowns run out, so `do-suite` still has the last word. Compare two builds
  with it, several runs each: the same build can score a few tasks apart from one run to the next.
- **It waits for a free Mac.** When other work piles up past twelve times the cores, it waits (up to 90 min) and
  runs again the task that was cut across.
- **It needs Chrome as the default browser with no window open,** and stops if one opens: a task that
  goes wrong can close what's there. A run cut short says it isn't complete and fails. It works in windows of its
  own, and also on ⌃C puts back the volume, closes its own windows and moves its folder "Morse suite" from the home
  folder to the Trash. Apps a task opened, like Calculator, stay open. A macOS dialog (a permission or password
  prompt) covers the page, so the suite stops when one stays up for 5 s, names the process showing it
  and its buttons, and leaves it for you to answer; it looks through Accessibility, so it can miss one.
  When it ends, or on ⌃C, Morse Dev quits, since it would go on tracing.

`--only`, `--decider`, `--drive` and `--json` are described in `scripts/live-do/main.swift`. `just live-do "<request>"` says
one request the same way. Run the suite before landing a change to Do it. The `cal-` and
`gmail` tasks send what's in the Mac's real calendars and Gmail to the planner, so they run only when `--only` names
them. The `cal-` ones pass by finishing: check the replies against Calendar yourself. `--screen-only` leaves the calendar commands
out of the planner's prompt for that launch, so the same tasks run through the screen loop for a comparison.

`just planner-calendar 3` answers two calendar questions both ways with Morse Dev's ChatGPT
plan: through `calendar find` on made-up events held in memory (no real calendar is read and no
picture goes online), and through the screen loop on a disposable Chrome day view of the same
events, which starts today so the planner pages to the day itself. Only that window goes to the
planner. Each `CAL` row gives milliseconds to the answer, model calls, whether the answer named
what it had to, the model and the outcome; `ANSWER` rows give the made-up answer. `cal-add`
puts an event on the in-memory calendar (checked by its title, start and length) and has no
screen arm; its `UNDO` row gives milliseconds, model calls and whether "undo that" took it back. The screen loop
needs the Mac unlocked: on a locked Mac its rows read `locked`. Launched from a terminal without
Accessibility, Morse Dev inherits that; `open` it instead (see `CalendarBenchmark.swift`).

`just planner-calendar-live 5` runs the same tasks on this Mac's real calendars: the questions
and five adds through `calendar` lines, a `calendar show` of one added event, then three rounds of
the questions and an add through the screen loop in the Calendar app. It prints only timings,
model calls and pass or fail, worked out from EventKit (`LIVE`, `ADDED`, `UNDO`, `SHOW`), and how
many calendars it sees by kind of account (`SOURCES`): no event text. Its own events are titled
"Morse test …" and undone, or removed if undo failed (`CLEANED`); `UNTOUCHED` says every other
event in the next two weeks is as it was. The first run asks for Calendar access.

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


## Diagnosing a drawing

Use **Export Diagnostics…** from the menu bar on the affected Mac. Read the two
JSON members directly, without executing or extracting anything from the ZIP.

```sh
unzip -p "Morse Diagnostics.zip" manifest.json
unzip -p "Morse Diagnostics.zip" traces.json
```

Schema 1 lists records in recorder insertion order. Dictation is added after delivery. Start with the last relevant UTC timestamp and
trace UUID. Each event has elapsed milliseconds from the request start. For 3D,
attempts 0 and 1 are primary and repair, 2 and 3 are alternate and repair. The native
path starts again at 0 after a format switch. Look for the earliest rejection on
the branch that actually produced the result. A losing candidate may fail even
when delivery succeeds.

- `passedThrough` means the visual router handed off. It says nothing about the downstream task.
- `committed` means a validated attachment reached history. It doesn't evaluate the artwork.
- `recovered` means the first committed visual used a retry. `degraded` indicates a
  format switch or a detected display failure. `failed` includes text-only fallback messages.
- `durationMS` ends at the foreground outcome. Selection, display and refinement can
  continue later. `interrupted` indicates a previous process recorded no final outcome.

For local debugging with saved history the private file is
`~/Library/Application Support/Morse/visual-diagnostics.json` (or `Morse Dev`).
Its dates use Foundation reference seconds. Exported dates are ISO 8601.
Do not read chat history to reconstruct a prompt. The recorder accepts fixed event
codes only. Cap each request at 80 events and never add raw errors, URLs or model text.

Run `just test --filter VisualDiagnostics` for privacy, persistence and failure cases.
The visual snapshots recipe also produces a synthetic diagnostics ZIP. The offline
worker eval writes `fallback.json` alongside `panel.txt` and `worker.txt`.

## Quality checks and agent debugging

Run `just quality` for a local check of dictation and paste, drawings and edits,
assistant execution, setup, permissions and diagnostics. Add `--json` for agents.
The default runs selected MorseKit tests and CLI tests with synthetic inputs.
It doesn't take the keyboard, launch the app, send prompts to providers or read
your recorder. It checks behavior such as handling a denied permission and
preserving a drawing on edit. It cannot judge artistic quality or establish a
real-world task completion rate.

```sh
just quality --json
just quality --accuracy
just quality --scoreboard-dir .build/scoreboard/RUN --model cohere-nano
just quality --visual-results .context/visual-eval/results.txt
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
and cleanup quality. The standard visual results file checks all 19 case
outcomes including edits, content validation and rendering. It does not
start a new provider evaluation. Review the images separately for legibility.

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
Pass the same ZIP or trace JSON to each command. No command reads chat history.

```sh
just diagnose "Morse Diagnostics.zip" --json
just failures "Morse Diagnostics.zip" --last 1h
just trace 1234abcd "Morse Diagnostics.zip" --json
```

The time window uses the current clock and accepts minutes, hours or days.
Trace IDs accept an unambiguous prefix of at least four characters. Failure
signals point to code to inspect, not a proven root cause. A successful request
may include a rejected candidate. Inspect the full trace for parallel attempts.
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

A missing feature means a legacy visual trace. The launch observation separates
microphone authorization, Accessibility trust and permission to post keys.
The signing flag describes the running signature, without verifying its identity.
Setup records waits, resumes, practice and completion. Repeated requests can
indicate a permission loop. A request alone doesn't establish denial.
Model switches distinguish a verification mismatch from other load failures.
Assistant step events carry no action text. Check the first failed stage with
`just trace` and the ID from the health report.

For dictation, `spanMS` is time spent in a stage. The successful total uses the
existing key-release-to-paste or draft-delivery clock. Clipboard fallbacks count
toward degraded results but are excluded from paste latency. Secure takes skip
the post-processing report. A zero-valued audio window or three consecutive
near-full-scale samples are hints. They don't prove lost samples, clipping or
missing words. No transcript is available for measuring word accuracy.
Visual time to first text uses the first observed token across attempts.
Assistant release to first action can include speech recognition before planning.

Compare independent samples on comparable hardware and workloads. The report
groups by feature, route, chat entry, provider and model. Unknown values share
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
alert. Use a separately captured replay with `just eval-add` for executable
visual cases. Metadata alone cannot reproduce a user's request.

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
whether the artwork looked good or a transcript missed a word.

`--save-cases` writes only deduplicated scenario names and a schema version
to an owner-only JSON file. If no supported scenario applies, the fixture
path is null. The runner accepts only known names and checks that Swift
ran every requested scenario. It exercises synthetic inputs against MorseKit
without using real permissions, clipboard, microphone or providers. Run
`just test --filter DiagnosticScenarioTests` for the whole catalog.

The tests cover a failure class and its expected safe behavior. They cannot
recover the original user request. Display loss, format changes and unconfirmed
input exercise recorder classification only. For a rejected 3D candidate,
the report also suggests an attempt and expected result for `just replay`
when you have a matching opt-in capture. An investigation never executes
code or reads a capture from the export.

### Capturing a new reproduction

In a Debug build of Morse Dev, choose **Capture Visuals for Replay…** and confirm.
Reproduce the issue and choose **Save Visual Replay…** before ten minutes elapse.
This is a separate, sensitive JSON file. Keep it out of git. The memory buffer
holds up to 20 items, including parsed 3D attempts before rendering, the delivered
drawing and its latest replacement. Saving, discarding, clearing chat or history,
changing history retention, timeout and quitting end capture. Requests started
before capture are excluded. No scene is available when generation failed before
a usable artifact existed. Ordinary ZIPs cannot reconstruct a scene.

```sh
just replay "Morse Replay.json"
just replay 1234abcd "Morse Replay.json"
just replay 1234abcd "Morse Replay.json" --attempt 0 --expect visibility
just eval-add 1234abcd "Morse Replay.json" --attempt 0 --expect visibility
```

The first command lists IDs and attempts without printing content. For a single
trace, replay prefers the final scene. Choose an attempt to examine an earlier
failure. Replay launches a signed local Debug snapshot via the app lock, replacing
the running Morse Dev session. Save work first. No planner call is made. Native
flows use the archive decoder. Generated programs run through the offline worker
and renderer checks. This tests a scene, not prompt routing or model behavior.
The JSON result names a private temporary output directory. It contains images
when available. Delete it when finished.

`eval-add` creates a single-case JSON under the ignored `.context/visual-regressions/`.
It never overwrites a fixture. Run `just replay ID FIXTURE` to check it again.
The expected outcome defaults to rendered. An unmet expectation exits nonzero.
Use `--baseline PREVIOUS_OUTPUT_DIRECTORY` to list byte changes separately from
the expected outcome. Pixel differences can reflect platform or rendering changes.
Review and anonymize any private case before deliberately promoting it into
a shared test. A saved replay, fixture or rendered image survives history deletion.
