# Morse tasks. Run `just` to see them all.
set shell := ["bash", "-euo", "pipefail", "-c"]

derived := ".build/xcode"
app := derived + "/Build/Products/Debug/Morse.app"
# Use the committed Package.resolved as is. Without this, xcodebuild rewrites its
# originHash and every branch carries a Package.resolved change.
xcflags := "-onlyUsePackageVersionsFromResolvedFile -quiet"
# The same for SwiftPM. Package.resolved also pins the app's packages (Sparkle,
# KeyboardShortcuts), which `swift` alone would drop.
spm := "--force-resolved-versions"
debug_build := "xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Debug"

# List tasks
default:
    @just --list

# Once per Mac: build and run the app on another Mac of yours over SSH (`run`, `install`,
# `snapshots`, `live-test`), so this one stays usable. Checks the host has what it needs and
# prints what to fix; `off` stops using one. docs/check-host.md
check-host-setup host:
    scripts/check-host-setup.sh {{host}}

# Build and publish a beta of main now, whatever changed: starts the Morse
# beta workflow on GitHub's free Xcode 27 runner and prints its run's URL. About 20 minutes.
# Merges that change the app ship a beta by themselves (the merge queue checked them).
beta:
    @scripts/dispatch.sh beta.yml

# Publish a beta, unchanged, as the stable release: `just stable 0.4.0-beta.264`,
# with `notes.md` for the update window (one "- " line per change). Prints the run's URL.
stable beta notes="/dev/null":
    @notes=$(cat {{quote(notes)}}) && scripts/dispatch.sh stable.yml -f beta={{quote(beta)}} -f notes="$notes"

# Generate Morse.xcodeproj from project.yml
gen:
    scripts/seed-packages.sh
    xcodegen generate --quiet

# After changing dependencies (Packages/MorseKit/Package.swift, or packages in
# project.yml): re-pin them all in Packages/MorseKit/Package.resolved, and commit it.
resolve: gen
    xcodebuild -project Morse.xcodeproj -scheme Morse -resolvePackageDependencies -quiet

# Build the app (Debug, signed with the Apple Development identity)
build: gen
    {{debug_build}} -derivedDataPath {{derived}} {{xcflags}} build

# The unsigned check has its own build products and reuses the seeded package cache.
_build-unsigned-check: gen
    {{debug_build}} -derivedDataPath .build/xcode-check-unsigned \
        -clonedSourcePackagesDirPath {{derived}}/SourcePackages {{xcflags}} build CODE_SIGNING_ALLOWED=NO

# Build, then (re)launch the app: on the check host when one answers (docs/check-host.md),
# else here. `--here` always here. Waits if another worktree holds the app lock
# (scripts/app-lock.sh); `--no-wait` fails instead.
run *args:
    scripts/on-host.sh run {{args}}

_run-here *args: build
    scripts/app-lock.sh {{args}} scripts/relaunch.sh "{{app}}"

# Debug build, then the popover and every Settings section saved as PNGs into <folder>,
# for PR evidence. Extra NAME=VALUE pairs go to the app (App/Snapshots.swift lists them).
# Quits Morse when done. Holds the app lock. On the check host when one answers, with the
# PNGs copied back into <folder>; `--here` always here.
snapshots folder *args:
    scripts/on-host.sh snapshots "{{folder}}" {{args}}

_snapshots-here folder *args: build
    scripts/app-lock.sh scripts/snapshots.sh "{{app}}" "{{folder}}" {{args}}

# Live test without a voice: Morse plays `say` recordings in place of the mic while
# this presses Left ⌥ and reads what lands in TextEdit (or `--app <name>`'s focused field). Prints endings kept and key
# release → paste. Restarts Morse in test mode (quit it after). `--runs N`,
# `--mode hold|tap|both`, `--quiet` (also at 8% volume, like a mic far away). On the check
# host when one answers (`--json` is copied back); `--here` always here.
live-test *args:
    scripts/on-host.sh live-test {{args}}

_live-test-here *args: build
    swiftc -o .build/live-test scripts/live-test/*.swift
    scripts/app-lock.sh scripts/live-test-run.sh "{{app}}" {{args}}

# The live test against an optimized build, like the one `just install` puts in
# Applications (with the test hook, which installed builds don't have).
live-test-release *args: gen
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -derivedDataPath .build/xcode-live {{xcflags}} build SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) LIVE_TEST'
    swiftc -o .build/live-test scripts/live-test/*.swift
    scripts/app-lock.sh .build/live-test ".build/xcode-live/Build/Products/Release/Morse.app" {{args}}

# Build an optimized (Release) Morse and put it in /Applications, replacing the one there.
# Debug builds transcribe 2-4x slower: what you use every day should come from here.
# With a check host: built there once, installed there and on this Mac (the same build);
# a Mac that doesn't answer is skipped. `--here` builds and installs on this Mac only.
install *args:
    scripts/on-host.sh install {{args}}

_install-build: gen
    scripts/cua.sh ensure
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -derivedDataPath .build/xcode-release {{xcflags}} build

_install-app app *args:
    scripts/app-lock.sh {{args}} scripts/install-app.sh "{{app}}"

_install-here *args: _install-build
    scripts/app-lock.sh {{args}} scripts/install-app.sh .build/xcode-release/Build/Products/Release/Morse.app

# Rehearse a beta build on this Mac: the same build, signature checks, DMG and signed feed,
# with your Apple Development identity and a throwaway update key, in .build/release/<version>/.
# Not notarized; never hand it out. Real builds run on GitHub (`just beta`, docs/RELEASING.md).
release-dry-run version="0.4.0-beta.1":
    scripts/release.sh {{version}} --dry-run

# Redraw the mark: menu bar images, the app icon and docs/brand, all from scripts/brand.swift.
brand:
    swift scripts/brand.swift .

# Unit tests for MorseKit. `just test --filter <Name>` runs one suite.
test *args:
    cd Packages/MorseKit && swift test {{spm}} {{args}}

# Prepare Cua Driver for this worktree. Install and archive do this automatically.
prepare-cua:
    scripts/cua.sh prepare

# Verify the helper and bundled notices offline. Needs just prepare-cua.
test-control-package:
    scripts/test-cua.sh

# Test real OCR and pointer delivery on a synthetic canvas. Requires existing
# Screen Recording and Accessibility access, and a prepared driver.
test-control-visual:
    mkdir -p .build/control-fixtures
    xcrun swiftc -parse-as-library -swift-version 6 Tools/control-fixtures/CanvasFixture.swift -o .build/control-fixtures/CanvasFixture
    MORSE_CUA_CANVAS="$PWD/.build/control-fixtures" just test --filter CuaCanvasTests --no-parallel

_control-fixture:
    mkdir -p .build/control-fixtures
    xcrun swiftc -parse-as-library -swift-version 6 Tools/control-fixtures/Fixture.swift -o .build/control-fixtures/Fixture

# Exercise native and WebKit controls in synthetic, nonactivating windows.
# Keep opt-in speech and planner startup out of the time-limited Accessibility reads.
test-control: _control-fixture
    MORSE_CONTROL_TEST_FIXTURES="$PWD/.build/control-fixtures" just test --filter Control --no-parallel

# Compare synthetic spoken commands to their typed equivalents, using local Parakeet.
test-control-voice:
    MORSE_CONTROL_SPEECH=1 just test --filter ControlVoiceTests

# Optional on-device command test for Macs with Apple Intelligence ready.
test-control-planner:
    MORSE_CONTROL_DEVICE_MODEL=1 just test --filter ControlTests

# Link the Debug app and press its actual Control buttons in an isolated fixture.
test-control-interface: _build-unsigned-check
    scripts/control-interface.sh

# Isolated renders of the real bar, without launching Morse or taking the mic.
control-snapshots folder:
    mkdir -p .build/control-fixtures
    xcrun swiftc -parse-as-library -swift-version 6 -D DEBUG App/Look.swift Packages/MorseKit/Sources/MorseCore/MotionDuration.swift Packages/MorseKit/Sources/MorseOverlay/MorseTypeface.swift App/Control/Design/*.swift Tools/control-fixtures/Gallery.swift Tools/control-fixtures/ControlStage.swift -o .build/control-fixtures/Gallery
    scripts/app-lock.sh .build/control-fixtures/Gallery "{{folder}}"

# End-to-end speech test: `say` speaks a prompt, Parakeet transcribes it
test-e2e:
    cd Packages/MorseKit && MORSE_E2E=1 swift test {{spm}} -c release --filter EndToEnd

# Cleanup against a real provider: prints the cleaned text and the time per prompt.
# Uses ANTHROPIC_API_KEY / OPENAI_API_KEY, or the key saved in Settings.
test-cleanup:
    cd Packages/MorseKit && MORSE_LIVE_CLEANUP=1 swift test {{spm}} --filter LiveCleanup

# Where cleanup's time goes, against OpenAI with your key: `just cleanup-timing models`,
# `spread`, `idle` or `beforeAfter`. Fractions of a cent. Details in LiveCleanupTimingTests.swift.
cleanup-timing test="beforeAfter":
    cd Packages/MorseKit && MORSE_LIVE_TIMING=1 swift test {{spm}} --filter "LiveCleanupTimingTests/{{test}}"

# Whether the assistant's prompt is cached, and what it saves on the first word: Morse's
# real request against OpenAI (and Anthropic, with a key), as built vs nothing cached.
# `just assistant-timing openAI` or `anthropic`. A few cents per provider. `pictures`: the
# brain's picture at each size, answers judged right or wrong and first token (~12 cents).
assistant-timing test="":
    cd Packages/MorseKit && MORSE_LIVE_ASSISTANT=1 swift test {{spm}} --filter "{{ if test == "pictures" { "LivePictureSizeTests" } else if test == "" { "LiveAssistantTimingTests" } else { "LiveAssistantTimingTests/" + test } }}"

# What CI runs on every pull request: formatting, no audio in git, the network guard, the
# ADRs, the guards, MorseKit's layers, tests, a signed app build and no compiler warnings. Name stages to run
# only those (`static`, `tests`, `build`). `--unsigned` skips signing; `--verbose` prints
# everything. At background priority, so the Mac stays usable.
check *args:
    @taskpolicy -b scripts/check.sh {{args}}

# Catch a new failure in a throwaway Swift project, then verify the fix. No provider calls.
checkout-demo:
    MORSE_CHECKOUT_DEMO=1 just test --filter CheckoutDemoTests

# The assistant's marks over a mock window, filmed offscreen: one GIF and MP4 per scene
# in <folder>. `--looks` writes the look options as PNGs instead. No permission needed.
marks-film folder *args:
    scripts/marks-film.sh {{folder}} {{args}}

# Score dictation on the test set: code words right, word accuracy, speed.
# Downloads ~400 MB once. `just eval --all` prints every prompt.
# `just eval --project .` adds this repo's names, as when Claude Code works here.
# `just eval --mine` scores your own recordings (`just record-evals`) instead.
# `--local-cleanup qwen3.5-2b|gemma4-e4b|gemma4-e2b` downloads a cleanup model the app doesn't offer
# and scores it against Qwen3 (`qwen`) or Apple's (`apple`): docs/research/cleanup-models.md.
eval *args:
    cd Packages/MorseKit && MORSE_CALLER_DIR="{{invocation_directory()}}" swift run {{spm}} -c release morse-eval --set "{{justfile_directory()}}/evals/synthetic.json" {{args}}

# The assistant's "must not act" evals: requests where the brain must not
# act, through Morse's real prompt, tools and adapter; a brain may act only with none.
# `--local http://127.0.0.1:8080/v1 --model <id>` for a server on this Mac. `--anthropic
# <model>` or `--openai <model> --price <in> <out>` reads the key from the environment,
# shows the cost and asks y/n first. Records calls only: nothing runs on the Mac.
must-not-act *args:
    cd Packages/MorseKit && swift run {{spm}} morse-must-not-act --set "{{justfile_directory()}}/evals/assistant/must-not-act.json" {{args}}

# The decision model's judgment set (evals/decisions/set.json): right answers per question and
# time per call (p50, p95) for the rules alone, and with OPENAI_API_KEY in the environment also
# OpenAI Decisions and rules+OpenAI, billed per input token. `--backend rules|openai|combined`,
# `--repeat N`, `--all` prints every answer, `--json <file>`.
decide-eval *args:
    cd Packages/MorseKit && swift run {{spm}} --quiet morse-decide --set "{{justfile_directory()}}/evals/decisions/set.json" {{args}}

# Research tool: the eval clips through Parakeet, other local models and Deepgram's
# streaming API: end of audio → final text (p50/p90), accuracy, peak memory. Deepgram needs
# a key in the Keychain; `py:` models need the venv in Tools/speech-bench/python
# (docs/research/speech-providers.md says how). `--providers parakeet` needs neither.
# `--cloud`: the shortlisted cloud speech providers and voices with your keys, after showing
# the cost and asking y/n (docs/research/speech-landscape.md §7).
speech-bench *args:
    scripts/seed-packages.sh
    cd Tools/speech-bench && MORSE_CALLER_DIR="{{justfile_directory()}}" swift run -c release speech-bench {{args}}

# The next row for docs/quality/scoreboard.md, checked against docs/quality/budgets.json;
# fails if a number is over budget. Alone: the eval sets (accuracy, no keyboard). `--cleanup`
# adds cleanup quality against the model in Settings (fractions of a cent). `--live` adds
# release → paste, cold start, memory and idle energy: takes over the keyboard ~6 minutes.
# A release row needs both. Steps: scripts/scoreboard.sh.
scoreboard *args:
    scripts/scoreboard.sh {{args}}

# Record your own voice in one sitting of about 15 minutes: the 30 dictation prompts (for
# `just eval --mine`), 40 questions for the assistant (for research/turn-taking's
# `turn-bench mine`) and 10 messy dictations (`just eval --mine messy`). Clips stay in
# ~/Library/Application Support/Morse/Recordings, never the repo. Resume any time;
# `--redo <id>` records one again, `--part questions` does one part.
record-evals *args:
    cd Packages/MorseKit && swift run {{spm}} --quiet -c release morse-record --evals "{{justfile_directory()}}/evals" {{args}}

# `just do --dry-run --text "open gmail"`: looks at the screen, asks the planner and prints
# each command as it streams in, with the input it would cause. `--live --cua
# "$PWD/.build/cua/cua-driver"` carries the commands out in Background mode (after `just
# prepare-cua`), `--drive` with the real pointer and keyboard; a step that could send, delete
# or pay waits on a 3 s countdown (Ctrl-C stops it), and with OPENAI_API_KEY set the gate also
# asks OpenAI Decisions. `--provider openai|anthropic[:model]` (OPENAI_API_KEY,
# ANTHROPIC_API_KEY) or `chatgpt:<model>` (Morse's ChatGPT sign-in), `--app <name>`, `--turns
# N`. Needs Screen Recording and Accessibility for the terminal. Step timings, never words:
# ~/Library/Application Support/Morse/agent-steps.jsonl.
[positional-arguments]
do *args:
    cd Packages/MorseKit && swift run {{spm}} --quiet morse-do "$@"

# Where the assistant's waits went: the last N questions (default 20) from this Mac's turns
# file (~/Library/Application Support/Morse/turns.jsonl), each step's median and slowest 10%,
# and how the turns ended. Timings only. `--all` for every turn kept.
turn-times *args:
    cd Packages/MorseKit && swift run {{spm}} --quiet morse-turns {{args}}

# Fix formatting
format:
    swift format --in-place --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests

# Stream Morse's logs
logs:
    log stream --level debug --style compact --predicate 'subsystem == "fyi.savi.morse"'
