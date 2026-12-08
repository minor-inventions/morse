# Morse tasks. Run `just` to see them all.
set shell := ["bash", "-euo", "pipefail", "-c"]

derived := ".build/xcode"
app := derived + "/Build/Products/Debug/Morse.app"

# List tasks
default:
    @just --list

# Once per clone: run `just check` before every push (.githooks/pre-push). Covers every
# worktree of the clone, since they share one git config.
setup:
    git config core.hooksPath .githooks
    @echo "pre-push hook on: every git push runs just check first."

# Generate Morse.xcodeproj from project.yml
gen:
    xcodegen generate --quiet

# Build the app (Debug, signed with the Apple Development identity)
build: gen
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Debug \
        -derivedDataPath {{derived}} -quiet build

# Build, then (re)launch the app
run: build
    pkill -x Morse || true
    for _ in $(seq 1 50); do pgrep -x Morse >/dev/null || break; sleep 0.1; done
    open "{{app}}"

# Live test without a voice: Morse plays `say` recordings in place of the mic while
# this presses Left ⌥ and reads what lands in TextEdit. Prints endings kept and key
# release → paste. Restarts Morse in test mode (quit it after). `--runs N`,
# `--mode hold|tap|both`, `--quiet` (also at 8% volume, like a mic far away).
live-test *args: build
    swift scripts/live-test.swift "{{app}}" {{args}}

# The live test against an optimized build, like the one `just install` puts in
# Applications (with the test hook, which installed builds don't have).
live-test-release *args: gen
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -derivedDataPath .build/xcode-live -quiet build SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) LIVE_TEST'
    swift scripts/live-test.swift ".build/xcode-live/Build/Products/Release/Morse.app" {{args}}

# Build an optimized (Release) Morse and put it in /Applications, replacing the one there.
# Debug builds transcribe 2-4x slower: what you use every day should come from here.
install: gen
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -derivedDataPath .build/xcode-release -quiet build
    pkill -x Morse || true
    for _ in $(seq 1 50); do pgrep -x Morse >/dev/null || break; sleep 0.1; done
    rm -rf /Applications/Morse.app
    cp -R .build/xcode-release/Build/Products/Release/Morse.app /Applications/
    open /Applications/Morse.app

# A release to hand out: Developer ID signed, notarized, stapled DMG and a signed update
# feed in .build/release/<version>/. Uploads nothing. `--dry-run` checks the build and
# packaging without the certificate or keys. `--notes notes.md` adds release notes to the
# update window (one "- " line per change). Steps: docs/RELEASING.md
release version *args:
    scripts/release.sh {{version}} {{args}}

# Redraw the mark: menu bar images, the app icon and docs/brand, all from scripts/brand.swift.
brand:
    swift scripts/brand.swift .

# Unit tests for MorseKit
test:
    cd Packages/MorseKit && swift test

# End-to-end speech test: `say` speaks a prompt, Parakeet transcribes it
test-e2e:
    cd Packages/MorseKit && MORSE_E2E=1 swift test -c release --filter EndToEnd

# Cleanup against a real provider: prints the cleaned text and the time per prompt.
# Uses ANTHROPIC_API_KEY / OPENAI_API_KEY, or the key saved in Settings.
test-cleanup:
    cd Packages/MorseKit && MORSE_LIVE_CLEANUP=1 swift test --filter LiveCleanup

# Where cleanup's time goes, against OpenAI with your key: `just cleanup-timing models`,
# `spread`, `idle` or `beforeAfter`. Fractions of a cent. Details in LiveCleanupTimingTests.swift.
cleanup-timing test="beforeAfter":
    cd Packages/MorseKit && MORSE_LIVE_TIMING=1 swift test --filter "LiveCleanupTimingTests/{{test}}"

# Format check, no audio in git, no unrecorded network calls, tests, an app build and no
# compiler warnings. One line per stage; a failing stage shows what failed. `--verbose`
# prints everything. Runs before every push once `just setup` is done.
check *args:
    @scripts/check.sh {{args}}

# Fail if the change adds a URL or network API in App/ or Packages/ without touching
# docs/adr/. Compares with origin/main. Escape: end the line with `// network-ok: <why>`.
network-guard *args:
    scripts/network-guard.sh {{args}}

# Score dictation on the test set: code words right, word accuracy, speed.
# Downloads ~400 MB once. `just eval --all` prints every prompt.
# `just eval --project .` adds this repo's names, as when Claude Code works here.
# `just eval --mine` scores your own recordings (`just record-evals`) instead.
eval *args:
    cd Packages/MorseKit && MORSE_CALLER_DIR="{{invocation_directory()}}" swift run -c release morse-eval --set "{{justfile_directory()}}/evals/synthetic.json" {{args}}

# Research tool: the eval clips through Parakeet, other local models and Deepgram's
# streaming API: end of audio → final text (p50/p90), accuracy, peak memory. Deepgram needs
# a key in the Keychain; `py:` models need the venv in Tools/speech-bench/python
# (docs/research/speech-providers.md says how). `--providers parakeet` needs neither.
speech-bench *args:
    cd Tools/speech-bench && MORSE_CALLER_DIR="{{justfile_directory()}}" swift run -c release speech-bench {{args}}

# Record your own voice reading about 20 prompts, for `just eval --mine`.
# Clips stay in ~/Library/Application Support/Morse/Recordings, never the repo.
# Resume any time; `--redo <id>` records one again.
record-evals *args:
    cd Packages/MorseKit && swift run --quiet -c release morse-record --set "{{justfile_directory()}}/evals/synthetic.json" {{args}}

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
