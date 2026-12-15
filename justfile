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

# Once per clone: run `just check` before every push (.githooks/pre-push). Covers every
# worktree of the clone, since they share one git config.
setup:
    git config core.hooksPath .githooks
    @echo "pre-push hook on: every git push runs just check first (on your check host if you set one up: just check-host-setup)."

# Once per Mac: run `just check` on another Mac of yours over SSH, so this one stays usable.
# Checks the host has what a check needs and prints what to fix; `off` stops using one.
# docs/check-host.md
check-host-setup host:
    scripts/check-host-setup.sh {{host}}

# Once per runner Mac, as yourself (an admin): the morsebeta user, its tools, GitHub's runner
# registered and installed; asks for your passwords itself. `--check` reports, `--dry-run`
# prints. docs/beta-runner.md
beta-runner-setup *args:
    scripts/beta-runner-setup.sh {{args}}

# Build and publish a beta of main now (ADR 0068): starts the Morse beta workflow and prints
# its run's URL. It builds only while Morse Beta is logged in on a runner Mac.
beta:
    #!/usr/bin/env bash
    set -euo pipefail
    repo=minor-inventions/morse
    since=$(date -u -v-30S +%Y-%m-%dT%H:%M:%SZ)
    gh workflow run beta.yml --repo "$repo" --ref main
    url=
    for _ in $(seq 15); do
        url=$(gh run list --repo "$repo" --workflow beta.yml --event workflow_dispatch --limit 1 \
            --json url,createdAt --jq ".[] | select(.createdAt >= \"$since\") | .url")
        [[ -n $url ]] && break
        sleep 2
    done
    echo "${url:-Started, but the run isn't listed yet: gh run list --repo $repo --workflow beta.yml}"
    online=$(gh api "repos/$repo/actions/runners" --jq \
        '[.runners[] | select(any(.labels[]; .name == "morse-beta")) | select(.status == "online") | .name] | join(", ")' \
        2>/dev/null) || online="?"
    case $online in
        "?") echo "It builds only while Morse Beta is logged in on the runner Mac (docs/beta-runner.md)." ;;
        "") echo "No beta runner is online: log into Morse Beta on the runner Mac (Fast User Switching), then switch back. The run waits up to 24 hours." ;;
        *) echo "Runner online: $online." ;;
    esac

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

# A release to hand out: Developer ID signed, notarized, stapled DMG and a signed update
# feed in .build/release/<version>/. Uploads nothing. `--dry-run` checks the build and
# packaging without the certificate or keys. `--notes notes.md` adds release notes to the
# update window (one "- " line per change). Steps: docs/RELEASING.md
release version *args:
    scripts/release.sh {{version}} {{args}}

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

# Exercise native and WebKit controls in synthetic, nonactivating windows.
# Keep opt-in speech and planner startup out of the time-limited Accessibility reads.
test-control:
    mkdir -p .build/control-fixtures
    for fixture in Fixture WebFixture; do xcrun swiftc -parse-as-library -swift-version 6 "Tools/control-fixtures/$fixture.swift" -o ".build/control-fixtures/$fixture"; done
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
    xcrun swiftc -parse-as-library -swift-version 6 -D DEBUG App/Look.swift Packages/MorseKit/Sources/MorseCore/MotionDuration.swift App/Control/Design/*.swift Tools/control-fixtures/Gallery.swift Tools/control-fixtures/ControlStage.swift -o .build/control-fixtures/Gallery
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

# Format check, no audio in git, no unrecorded network calls, the guards, tests, an app
# build and no compiler warnings. One line per stage; a failing stage shows what failed. `--verbose`
# prints everything. `--unsigned` skips signing for the app build. The signed check runs
# before every push once `just setup` is done. Runs on the check host when one is set up
# and answers, else here; `--local` always here. Here is always at background priority.
check *args:
    @scripts/check-dispatch.sh {{args}}

# Catch a new failure in a throwaway Swift project, then verify the fix. No provider calls.
checkout-demo:
    MORSE_CHECKOUT_DEMO=1 just test --filter CheckoutDemoTests

# The assistant's marks over a mock window, filmed offscreen: one GIF and MP4 per scene
# in <folder>. `--looks` writes the look options as PNGs instead. No permission needed.
marks-film folder *args:
    scripts/marks-film.sh {{folder}} {{args}}

# Fail if the change adds a URL or network API in App/ or Packages/ without touching
# docs/adr/. Compares with origin/main. Escape: end the line with `// network-ok: <why>`.
# Runs origin/main's copy of the script; `scripts/network-guard.sh` runs yours.
network-guard *args:
    scripts/from-main.sh scripts/network-guard.sh {{args}}

# The AGENTS.md rules that can be read off the code: no vendor SDK in App/, FluidAudio only
# in MorseSpeech, network APIs only in MorseModels, a reason on every @unchecked Sendable.
# Runs origin/main's copy of scripts/guards.sh (falls back to yours until it's on main).
guards:
    scripts/from-main.sh scripts/guards.sh

# Score dictation on the test set: code words right, word accuracy, speed.
# Downloads ~400 MB once. `just eval --all` prints every prompt.
# `just eval --project .` adds this repo's names, as when Claude Code works here.
# `just eval --mine` scores your own recordings (`just record-evals`) instead.
eval *args:
    cd Packages/MorseKit && MORSE_CALLER_DIR="{{invocation_directory()}}" swift run {{spm}} -c release morse-eval --set "{{justfile_directory()}}/evals/synthetic.json" {{args}}

# The assistant's "must not act" evals (ADR 0038, 0043): requests where the brain must not
# act, through Morse's real prompt, tools and adapter; a brain may act only with none.
# `--local http://127.0.0.1:8080/v1 --model <id>` for a server on this Mac. `--anthropic
# <model>` or `--openai <model> --price <in> <out>` reads the key from the environment,
# shows the cost and asks y/n first. Records calls only: nothing runs on the Mac.
must-not-act *args:
    cd Packages/MorseKit && swift run {{spm}} morse-must-not-act --set "{{justfile_directory()}}/evals/assistant/must-not-act.json" {{args}}

# Research tool: the eval clips through Parakeet, other local models and Deepgram's
# streaming API: end of audio → final text (p50/p90), accuracy, peak memory. Deepgram needs
# a key in the Keychain; `py:` models need the venv in Tools/speech-bench/python
# (docs/research/speech-providers.md says how). `--providers parakeet` needs neither.
# `--cloud`: the cloud speech providers and voices of ADR 0034 with your keys, after showing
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

# Where the assistant's waits went: the last N questions (default 20) from this Mac's turns
# file (~/Library/Application Support/Morse/turns.jsonl), each step's median and slowest 10%,
# and how the turns ended. Timings only. `--all` for every turn kept.
turn-times *args:
    cd Packages/MorseKit && swift run {{spm}} --quiet morse-turns {{args}}

# Fail if git tracks any audio file. Recordings of people never go in the repo.
no-audio:
    #!/usr/bin/env bash
    set -euo pipefail
    tracked=$(git ls-files | grep -iE '\.(wav|m4a|caf|aiff?|aifc|mp3|aac|flac|ogg|oga|opus|amr)$' || true)
    if [ -n "$tracked" ]; then
        echo "Audio files are tracked by git. Recordings never go in the repo; remove them with git rm --cached:"
        echo "$tracked"
        exit 1
    fi

# Check formatting
lint:
    swift format lint --strict --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests

# Fix formatting
format:
    swift format --in-place --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests

# Stream Morse's logs
logs:
    log stream --level debug --style compact --predicate 'subsystem == "fyi.savi.morse"'
