# Morse tasks. Run `just` to see them all.
set shell := ["bash", "-euo", "pipefail", "-c"]

derived := ".build/xcode"
# Builds made here are "Morse Dev" (fyi.savi.morse.dev); only scripts/release.sh builds "Morse".
app_name := "Morse Dev"
app := derived + "/Build/Products/Debug/" + app_name + ".app"
# Use the committed Package.resolved as is. Without this, xcodebuild rewrites its
# originHash and every branch carries a Package.resolved change.
xcflags := "-onlyUsePackageVersionsFromResolvedFile -quiet" + signing
# Sign with this Mac's own team instead of project.yml's (docs/development.md).
# scripts/release.sh doesn't use it, and an explicit XCODE_XCCONFIG_FILE wins.
signing_file := home_directory() / ".config/morse/signing.xcconfig"
signing := if env("XCODE_XCCONFIG_FILE", "") != "" { "" } else if path_exists(signing_file) == "true" { " -xcconfig " + quote(signing_file) } else { "" }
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

# Publish an opt-in developer preview of main, separate from Beta and Stable.
development:
    @scripts/dispatch.sh beta.yml -f track=development

# Publish a beta, unchanged, as the stable release: `just stable 0.4.0-beta.264`,
# with `notes.md` for the update window (one "- " line per change). Prints the run's URL.
stable beta notes="/dev/null":
    @notes=$(cat {{quote(notes)}}) && scripts/dispatch.sh stable.yml -f beta={{quote(beta)}} -f notes="$notes"

# Generate Morse.xcodeproj from project.yml
gen: (_gen "debug")

_gen destination: _core
    scripts/seed-packages.sh {{destination}}
    xcodegen generate --quiet

# After changing dependencies (Packages/MorseKit/Package.swift, or packages in
# project.yml): re-pin them all in Packages/MorseKit/Package.resolved, and commit it.
resolve: gen
    xcodebuild -project Morse.xcodeproj -scheme Morse -resolvePackageDependencies -quiet

# Command-line builds use private DerivedData folders. Only IDE builds need a source index.
# Build the app (Debug, signed with the Apple Development identity). A prepared Cua Driver
# that isn't the pinned one is prepared again first.
build: gen
    scripts/cua.sh refresh
    {{debug_build}} -derivedDataPath {{derived}} {{xcflags}} build COMPILER_INDEX_STORE_ENABLE=NO

# The unsigned check has its own build products and reuses the seeded package cache. Nothing
# reads its index, so it writes none.
_build-unsigned-check: gen
    {{debug_build}} -derivedDataPath .build/xcode-check-unsigned \
        -clonedSourcePackagesDirPath {{derived}}/SourcePackages {{xcflags}} build CODE_SIGNING_ALLOWED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO

# Build, then (re)launch the app: on the check host when one answers (docs/check-host.md),
# else here. `--here` always here. Waits if another worktree holds the app lock
# (scripts/app-lock.sh); `--no-wait` fails instead. NAME=VALUE pairs go to the app's environment.
[positional-arguments]
run *args:
    scripts/on-host.sh run "$@"

# app-lock.sh takes `--no-wait` from anywhere; relaunch.sh gets the NAME=VALUE pairs.
[positional-arguments]
_run-here *args: build
    scripts/app-lock.sh scripts/relaunch.sh "{{app}}" "$@"

# Check desktop interactions on a free local Mac. Use windows or composer, or --inspect with a suite.
[positional-arguments]
hunt *args:
    @python3 scripts/hunt.py "$@"

# Debug build, then the popover and every Settings section saved as PNGs into <folder>,
# for PR evidence. Extra NAME=VALUE pairs go to the app (App/Snapshots.swift lists them).
# Quits only Dev when done. Holds the app lock. On the check host when one answers, with the
# PNGs copied back into <folder>; `--here` always here.
snapshots folder *args:
    scripts/on-host.sh snapshots "{{folder}}" {{args}}

_snapshots-here folder *args: build
    scripts/app-lock.sh scripts/snapshots.sh "{{app}}" "{{folder}}" {{args}}

# Live test without a voice: Morse plays `say` recordings in place of the mic while
# this presses Left ⌥ and reads what lands in TextEdit (or `--app <name>`'s focused field). Prints endings kept and key
# release → paste. Restarts Dev only if installed Morse is closed. `--runs N`,
# `--mode hold|tap|both`, `--quiet` (also at 8% volume, like a mic far away). On the check
# host when one answers (`--json` is copied back); `--here` always here.
[positional-arguments]
live-test *args:
    scripts/on-host.sh live-test "$@"

[positional-arguments]
_live-test-here *args: build
    swiftc -o .build/live-test scripts/live-test/*.swift
    scripts/app-lock.sh scripts/live-test-run.sh "{{app}}" "$@"

_prepare-live-do:
    scripts/cua.sh ensure

# Do it, live: `just live-do "open gmail"` says the request to the Debug app in place of the
# mic and holds ⌃⇧Space, then prints key release → first step and how it ended, failing unless
# it ended as `--expect`ed (finished by default). `--escape` stops a countdown with Esc, and
# `--drive` runs it in Drive mode, for this launch only. Needs installed Morse closed. Runs here, on what's on screen. Header
# of scripts/live-do/main.swift.
live-do request *flags: _prepare-live-do build _live-do
    scripts/cua.sh check "{{app}}"
    scripts/app-lock.sh .build/live-do "{{app}}" "{{request}}" {{flags}}

# Do it's task suite (evals/do/suite.json), live like live-do: each task `--runs N` times (3),
# then a table of passes and each phase from key release (transcript, observe, first planner
# byte, first line, gate, the step) as medians. `--only gmail,reply`, `--decider off|openAI`,
# `--json <file>`. `--held-out` runs the tasks nobody tunes on, totals only. Works in Chrome windows of
# its own; uses the planner picked in Settings. `--typed --only tab-next,read-down` sends fixed chat requests.
do-suite *flags: _prepare-live-do build _live-do
    scripts/cua.sh check "{{app}}"
    scripts/app-lock.sh .build/live-do "{{app}}" --suite evals/do/suite.json {{flags}}

# The suite's page tasks by Morse's own agent on hidden pages, six at once: nothing on screen, nobody
# speaking, on a Mac in use. Skips speech, Accessibility and Cua Driver, which `do-suite` covers. Takes
# `--runs N`, `--only`, `--held-out` and `--json` too.
do-suite-pages *flags: build _live-do
    scripts/app-lock.sh .build/live-do "{{app}}" --suite evals/do/suite.json --pages 6 {{flags}}

# Run the named Do it regressions without a model, desktop or microphone.
do-coverage:
    python3 scripts/do_coverage.py

# Is the suite itself right? Plays each page task's own solution in a headless Chrome and grades it:
# solved passes, untouched fails, a stray change fails. No Morse, no model, nothing on screen.
do-suite-check: _live-do
    .build/live-do --suite evals/do/suite.json --check

# Check typed fixtures and reports without launching Morse or touching the desktop.
do-suite-input-test:
    mkdir -p .build
    GLOBIGNORE=scripts/live-do/main.swift; swiftc -D DEBUG -o .build/live-do-input-test App/AppModel/LiveDoFixture.swift scripts/live-test/AppUnderTest.swift scripts/live-do/*.swift scripts/live-do/tests/main.swift
    .build/live-do-input-test

_live-do:
    mkdir -p .build
    swiftc -D DEBUG -o .build/live-do App/AppModel/LiveDoFixture.swift scripts/live-test/AppUnderTest.swift scripts/live-do/*.swift

# The live test against an optimized build, like the one `just install` puts in
# Applications (with the test hook, which installed builds don't have).
[positional-arguments]
live-test-release *args: (_gen "live")
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -derivedDataPath .build/xcode-live {{xcflags}} build COMPILER_INDEX_STORE_ENABLE=NO SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) LIVE_TEST'
    swiftc -o .build/live-test scripts/live-test/*.swift
    scripts/app-lock.sh .build/live-test ".build/xcode-live/Build/Products/Release/{{app_name}}.app" "$@"

# Build an optimized (Release) Morse Dev and put it in /Applications as "Morse Dev.app",
# replacing the one there. A downloaded Morse.app beside it is left alone and keeps the shortcuts.
# Debug builds transcribe 2-4x slower: what you use every day should come from here.
# With a check host: built there once, installed there and on this Mac (the same build);
# a Mac that doesn't answer is skipped. `--here` builds and installs on this Mac only.
install *args:
    scripts/on-host.sh install {{args}}

_install-build: (_gen "release")
    scripts/cua.sh ensure
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -derivedDataPath .build/xcode-release {{xcflags}} build COMPILER_INDEX_STORE_ENABLE=NO

_install-app app *args:
    scripts/app-lock.sh {{args}} scripts/install-app.sh "{{app}}"

_install-here *args: _install-build
    scripts/app-lock.sh {{args}} scripts/install-app.sh ".build/xcode-release/Build/Products/Release/{{app_name}}.app"

# Rehearse a beta build on this Mac: the same build, signature checks, DMG and signed feed,
# with your Apple Development identity and a throwaway update key, in .build/release/<version>/.
# Not notarized; never hand it out. Real builds run on GitHub (`just beta`, docs/RELEASING.md).
release-dry-run version="0.4.0-beta.1":
    scripts/release.sh {{version}} --dry-run

# Redraw the mark: menu bar images, the app icon and docs/brand, all from scripts/brand.swift.
brand:
    swift scripts/brand.swift .

# The Blood core MorseKit links (Core/), built if its source changed. The first time, this
# downloads the pinned compiler.
_core:
    @scripts/core.sh build

# The Blood core's own tests. Also runs on Linux.
core-test:
    scripts/core.sh test

# Unit tests for MorseKit. `just test --filter <Name>` runs one suite; `--filter 'A|B'` several.
[positional-arguments]
test *args: _core
    @if [[ ! -d Packages/MorseKit/.build/checkouts ]]; then scripts/seed-packages.sh tests; fi
    cd Packages/MorseKit && swift test {{spm}} "$@"

# Prepare Cua Driver for this worktree. Install and archive do this automatically.
prepare-cua:
    scripts/cua.sh prepare

# Background clicks in a disposable window, including the next picture. Needs Screen Recording and Accessibility.
cua-bench runs="10":
    scripts/cua.sh ensure
    swiftc -swift-version 6 scripts/cua-bench/main.swift -o .build/CuaCounter
    MORSE_CUA_BENCH="$PWD/.build" MORSE_CUA_RUNS={{quote(runs)}} scripts/app-lock.sh just test --filter LiveCuaTests

# Replay local tasks in new TextEdit and Chrome instances, alternating display and window settling.
window-tasks runs="5":
    scripts/cua.sh ensure
    MORSE_WINDOW_TASKS="$PWD" MORSE_WINDOW_RUNS={{quote(runs)}} scripts/app-lock.sh just test --filter LiveWindowTasks

# Local signing overrides apply to the Dev benchmark build only.
_planner mode runs:
    if [[ -f .build/benchmark-local.xcconfig && -z "${XCODE_XCCONFIG_FILE:-}" ]]; then export XCODE_XCCONFIG_FILE="$PWD/.build/benchmark-local.xcconfig"; fi; just live-test --here --planner-benchmark {{quote(mode)}} {{quote(runs)}}

# The calendar questions through `calendar find` and through the screen loop on a test page,
# with Morse Dev's ChatGPT plan: time, model calls and right answers per task (CalendarBenchmark).
planner-calendar runs="3":
    just _planner calendar {{quote(runs)}}

# The same tasks on this Mac's real calendars and in the Calendar app: timings, model calls and
# pass or fail only, no event text. Its own "Morse test" events are undone (CalendarLiveBenchmark).
# Opened through Launch Services, so macOS asks Morse Dev, not the terminal, for Calendar access.
planner-calendar-live runs="5": build
    #!/usr/bin/env bash
    set -uo pipefail
    out=$(mktemp -t calendar-live)
    scripts/app-lock.sh open -W -n --env MORSE_LIVE_TEST=1 --env NSUnbufferedIO=YES --stdout "$out" --stderr "$out" \
        "$PWD/{{app}}" --args --planner-benchmark calendarLive {{quote(runs)}}
    cat "$out"
    grep -q "^Failed trials 0" "$out"

# Compare Background paths with real local transcription and Morse Dev's ChatGPT plan.
planner-tasks runs="6":
    just _planner tasks {{quote(runs)}}

# Verify the signed Dev app, privacy grants and account selection without a planner request.
planner-preflight:
    just _planner preflight 1

# Same live task and native watcher across Terra with effort omitted, Terra none and Luna none.
planner-models runs="6":
    just _planner models {{quote(runs)}}

# Replay split and batched field edits through Cua in disposable Chrome, without a cloud planner.
field-replay runs="3":
    just _planner fieldReplay {{quote(runs)}}

# Compare Terra with reasoning off, low and medium on a form with two visible fields (uses plan quota).
planner-fields runs="6":
    just _planner fields {{quote(runs)}}

# Nine realistic workflow cases with scripted replies, no cloud planner.
workflow-replay:
    just _planner workflowReplay 3

# Matched workflow cases on live Terra with reasoning off, low and medium (uses plan quota).
planner-workflows:
    just _planner workflows 3

# Acknowledge the first room click but leave the draft unchanged. Nine live Terra trials.
planner-dropped-selection:
    just _planner droppedSelection 3

# Script six approval and reimbursement cases across fresh TextEdit and Chrome instances.
ledger-replay:
    just _planner ledgerReplay 3

# Live Terra comparison on six multi-app cases. Pass none for just the six baseline trials.
planner-ledger effort="all":
    just _planner {{ if effort == "all" { "ledger" } else if effort == "none" { "ledgerNone" } else { error("Use all or none") } }} 3

# Diagnose the three expense reports with live Terra and reasoning off (uses plan quota).
planner-expenses:
    just _planner expensesNone 3

# Three scripted ask-and-resume cases, no cloud planner.
clarification-replay:
    just _planner clarificationReplay 3

# Nine ambiguous expense trials across Terra none, low and medium (uses plan quota).
planner-clarification:
    just _planner clarification 3

# Six matched requests per effort. Use none, reasoning (Low and Medium) or all. Uses plan quota.
planner-clarification-pairs effort="none":
    just _planner {{ if effort == "none" { "clarificationPairs" } else if effort == "reasoning" { "clarificationReasoning" } else if effort == "all" { "clarificationAll" } else { error("Use none, reasoning or all") } }} 3

# Eight synthetic forms across three live planner efforts. No UI or input. Uses plan quota.
planner-decisions:
    just _planner fieldDecisions 1

# Verify the helper and bundled notices offline. Needs just prepare-cua.
test-cua-package:
    scripts/test-cua.sh

# End-to-end speech test: `say` speaks a prompt, the default model transcribes it
test-e2e: _core
    cd Packages/MorseKit && MORSE_E2E=1 swift test {{spm}} -c release --filter EndToEnd

# Cleanup against a real provider: prints the cleaned text and the time per prompt.
# Uses ANTHROPIC_API_KEY / OPENAI_API_KEY, or the key saved in Settings.
test-cleanup: _core
    cd Packages/MorseKit && MORSE_LIVE_CLEANUP=1 swift test {{spm}} --filter LiveCleanup

# Spoken corrections through Gemma 4 E2B and Apple Intelligence on this Mac: each raw reply,
# and which check would refuse it. Made-up sentences; nothing leaves the Mac.
test-corrections: _core
    cd Packages/MorseKit && MORSE_LIVE_CORRECTIONS=1 swift test {{spm}} --filter LiveLocalCorrection

# Where cleanup's time goes, against OpenAI with your key: `just cleanup-timing models`,
# `spread`, `idle` or `beforeAfter`. Fractions of a cent. Details in LiveCleanupTimingTests.swift.
cleanup-timing test="beforeAfter": _core
    cd Packages/MorseKit && MORSE_LIVE_TIMING=1 swift test {{spm}} --filter "LiveCleanupTimingTests/{{test}}"

# What CI runs on every pull request: formatting, no audio in git, the network guard, the
# ADRs, the guards, MorseKit's layers, tests, a signed app build and no compiler warnings. Name stages to run
# only those (`static`, `tests`, `build`). `--unsigned` skips signing; `--verbose` prints
# everything. At background priority, so the Mac stays usable.
check *args:
    @taskpolicy -b scripts/check.sh {{args}}

# Score dictation on the test set: code words right, word accuracy, speed.
# Downloads about 570 MB once. `just eval --all` prints every prompt.
# `just eval --project .` adds this repo's names, as when Claude Code works here.
# `just eval --mine` scores your own recordings (`just record-evals`) instead.
# `--local-cleanup gemma4-e2b|apple` scores the app's local cleanup models;
# `qwen|qwen3.5-2b|gemma4-e4b` downloads one the app doesn't offer, to compare:
# docs/research/cleanup-models.md.
eval *args: _core
    cd Packages/MorseKit && MORSE_CALLER_DIR="{{invocation_directory()}}" swift run {{spm}} -c release morse-eval --set "{{justfile_directory()}}/evals/synthetic.json" {{args}}

# Score meeting write-ups on real recorded meetings and four other languages: words wrong, missed and
# invented, key terms, short replies, who said it, echo, noise, speed, memory and how long a dictation
# waits meanwhile. Needs uv. Downloads about 3.5 GB of public recordings once, outside the repo.
meeting-eval: _core
    #!/usr/bin/env bash
    set -euo pipefail
    cache="$HOME/Library/Caches/morse-meeting-eval"
    (cd Packages/MorseKit && swift build {{spm}} -c release --product morse-meetings)
    tool="$(cd Packages/MorseKit && swift build {{spm}} -c release --show-bin-path)/morse-meetings"
    results=".build/meeting-eval/$(date +%Y%m%d-%H%M%S)"
    eval="uv run --quiet --script scripts/meeting_eval.py"
    $eval prepare --cache "$cache/downloads" --cases "$cache/cases"
    $eval run --tool "$tool" --cases "$cache/cases" --results "$results"
    $eval score --cases "$cache/cases" "$results"/*.json | tee "$results/report.md"

# Score dictation on public recordings of real people, two hours of them: words wrong, exact values lost,
# "um"s left in, noise, whispering, silence and speed. The first model is what the others are compared
# with: `just dictation-eval cohere-nano parakeet-ultra` on a Mac, or model files on Omarchy. Also takes
# an earlier run's .json. Needs uv. Downloads about 480 MB once, outside the repo.
[positional-arguments]
dictation-eval *models:
    scripts/dictation-eval.sh "$@"

# Score how well the assistant hears app names and your own words: how many it gets right plainly and
# then listening for them, and whether everyday sentences stay as they were. `--all` prints each change,
# `--assistant mac` uses the apps on this Mac, `--mine apps` your own recordings.
eval-assistant *args: _core
    cd Packages/MorseKit && MORSE_CALLER_DIR="{{justfile_directory()}}" swift run {{spm}} -c release morse-eval --set "{{justfile_directory()}}/evals/assistant-names.json" --words evals/assistant-words.txt --assistant evals/assistant-apps.txt {{args}}

# The decision model's judgment set (evals/decisions/set.json): right answers per question and
# time per call (p50, p95) for the rules alone, and with OPENAI_API_KEY in the environment also
# OpenAI Decisions and rules+OpenAI, billed per input token. `--backend rules|openai|combined`,
# `--backend openrouter --model ID` uses OPENROUTER_API_KEY and may incur charges.
# `--repeat N`, `--all` prints every answer, `--json <file>`.
decide-eval *args: _core
    cd Packages/MorseKit && swift run {{spm}} --quiet morse-decide --set "{{justfile_directory()}}/evals/decisions/set.json" {{args}}

# Research tool: the eval clips through Parakeet, other local models and Deepgram's
# streaming API: end of audio → final text (p50/p90), accuracy, peak memory. Deepgram needs
# a key in the Keychain; `py:` models need the venv in Tools/speech-bench/python
# (docs/research/speech-providers.md says how). `--providers parakeet` needs neither.
# `--cloud`: the shortlisted cloud speech providers and voices with your keys, after showing
# the cost and asking y/n (docs/research/speech-landscape.md §7).
speech-bench *args: _core
    scripts/seed-packages.sh speech
    cd Tools/speech-bench && MORSE_CALLER_DIR="{{justfile_directory()}}" swift run -c release speech-bench {{args}}

# The next row for docs/quality/scoreboard.md, checked against docs/quality/budgets.json;
# fails if a number is over budget. Alone: the eval sets (accuracy, no keyboard). `--cleanup`
# adds cleanup quality against the model in Settings (fractions of a cent). `--live` adds
# release → paste, cold start, memory and idle energy: takes over the keyboard ~6 minutes.
# A release row needs both. Steps: scripts/scoreboard.sh.
scoreboard *args:
    scripts/scoreboard.sh {{args}}

# Record your own voice in one sitting of under 20 minutes: the 30 dictation prompts (for
# `just eval --mine`), 40 questions for the assistant, 10 messy dictations (`just eval --mine messy`)
# and 23 requests, most naming an app (`just eval-assistant --mine apps`, `--part apps` records them alone). Clips stay in
# ~/Library/Application Support/Morse/Recordings, never the repo. Resume any time;
# `--redo <id>` records one again, `--part questions` does one part.
record-evals *args: _core
    cd Packages/MorseKit && swift run {{spm}} --quiet -c release morse-record --evals "{{justfile_directory()}}/evals" {{args}}

# `just do --dry-run --text "open gmail"`: looks at the screen, asks the planner and prints
# each command as it streams in, with the input it would cause. `--live --cua
# "$PWD/.build/cua/cua-driver"` carries the commands out in Background mode (after `just
# prepare-cua`), `--drive` with the real pointer and keyboard; a step that could send, delete
# or pay waits on a 3 s countdown (Ctrl-C stops it), and with OPENAI_API_KEY set the gate also
# asks OpenAI Decisions. `--provider openai|anthropic[:model]` (OPENAI_API_KEY,
# ANTHROPIC_API_KEY) or `chatgpt:<model>` (Morse's ChatGPT sign-in), `--app <name>`, `--turns
# N`. Needs Screen Recording and Accessibility for the terminal. Step timings, never words:
# agent-steps.jsonl in ~/Library/Application Support/Morse Dev (Morse until Morse Dev has run here).
[positional-arguments]
do *args: _core
    cd Packages/MorseKit && swift run {{spm}} --quiet morse-do "$@"

# Fix formatting
format:
    swift format --in-place --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests Packages/MorseShared/Sources

# Stream Morse's logs: Morse and Morse Dev share the subsystem; the process name tells them apart.
logs:
    log stream --level debug --style compact --predicate 'subsystem == "fyi.savi.morse"'

# Test the local iPhone prototype's command handling without an iOS runtime.
phone-test:
    mkdir -p .build
    swiftc -swift-version 6 -parse-as-library -emit-module -emit-library -static -module-name MorseSafety -emit-module-path .build/MorseSafety.swiftmodule -o .build/libMorseSafety.a Packages/MorseShared/Sources/MorseSafety/*.swift
    swiftc -swift-version 6 -I .build -L .build -lMorseSafety Packages/MorseShared/Sources/MorseCompanion/VoiceLevels.swift iPhone/Sources/Command.swift iPhone/Sources/Exchange.swift iPhone/Sources/SpeechTurn.swift iPhone/Sources/PhoneApp.swift iPhone/Sources/PhoneScreen.swift iPhone/Sources/PhoneStep.swift iPhone/Sources/PhonePrompt.swift iPhone/Sources/PhoneRun.swift Packages/MorseShared/Sources/MorseChatGPT/PlanCatalog.swift iPhone/Tests/*.swift -o .build/phone-commands
    .build/phone-commands
    if [ "$(uname -s)" = Darwin ]; then swiftc -swift-version 6 -parse-as-library -emit-module -emit-library -static -module-name MorseModelCore -emit-module-path .build/MorseModelCore.swiftmodule -o .build/libMorseModelCore.a Packages/MorseShared/Sources/MorseModelCore/*.swift && swiftc -swift-version 6 -parse-as-library -I .build -L .build -lMorseModelCore iPhone/Route/LoopRoute.swift iPhone/Sources/DeveloperImage.swift iPhone/Tests/Setup/*.swift -o .build/phone-setup && .build/phone-setup; fi
    if [ "$(uname -s)" = Darwin ]; then xcrun clang -fobjc-arc -fblocks -framework Foundation -framework CoreGraphics iPhone/Tests/PhoneControlTests.m -o .build/phone-control && .build/phone-control; fi

# Test the Rust library that pairs the iPhone with itself (needs `brew install rustup`).
phone-device-test:
    iPhone/Device/build.sh --test

# Generate the local iPhone development project on a Mac with XcodeGen.
# Builds the Rust library first (needs `brew install rustup`).
phone-gen:
    iPhone/Device/build.sh
    cd iPhone && xcodegen generate --quiet

# Summarize local traces or a diagnostic ZIP (--last 1h, --json, --dev).
[positional-arguments]
diagnose *args:
    @python3 scripts/diagnostics.py diagnose "$@"

# Show failed, degraded and interrupted requests.
[positional-arguments]
failures *args:
    @python3 scripts/diagnostics.py failures "$@"

# Inspect one trace by UUID or unique prefix.
[positional-arguments]
trace *args:
    @python3 scripts/diagnostics.py trace "$@"

# Replay a saved visual in the offline Debug renderer.
[positional-arguments]
replay *args:
    @python3 scripts/diagnostics.py replay "$@"

# Save one opt-in artifact as a local regression fixture with an expected outcome.
[positional-arguments]
eval-add *args:
    @python3 scripts/diagnostics.py eval-add "$@"

# Summarize outcomes and latency by feature, route and model.
[positional-arguments]
health *args:
    @python3 scripts/diagnostics.py health "$@"

# Compare two diagnostic exports. Exit 1 for an alert, 3 for insufficient data.
[positional-arguments]
regressions *args:
    @python3 scripts/diagnostics.py regressions "$@"

# Group likely causes with evidence and optionally save synthetic regression cases.
[positional-arguments]
investigate *args:
    @python3 scripts/diagnostics.py investigate "$@"

# Exercise generated cases against MorseKit using synthetic inputs.
[positional-arguments]
eval-cases *args:
    @python3 scripts/diagnostics.py eval-cases "$@"

# Run deterministic quality checks. Optionally add accuracy, visual results and diagnostic exports.
[positional-arguments]
quality *args:
    @python3 scripts/quality.py "$@"

# Compare live drawing conversations from one or more Debug evaluation folders.
[positional-arguments]
conversation-report +folders:
    swift scripts/conversation-report.swift "$@"
