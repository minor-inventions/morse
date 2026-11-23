# Morse tasks. Run `just` to see them all.
set shell := ["bash", "-euo", "pipefail", "-c"]

derived := ".build/xcode"
app := derived + "/Build/Products/Debug/Morse.app"

# List tasks
default:
    @just --list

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

# Format check, tests and an app build. Must pass before every commit.
check: lint test build

# Score dictation on the test set: code words right, word accuracy, speed.
# Downloads ~400 MB once. `just eval --all` prints every prompt.
eval *args:
    cd Packages/MorseKit && MORSE_CALLER_DIR="{{invocation_directory()}}" swift run -c release morse-eval --set "{{justfile_directory()}}/evals/synthetic.json" {{args}}

# Check formatting
lint:
    swift format lint --strict --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests

# Fix formatting
format:
    swift format --in-place --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests

# Stream Morse's logs
logs:
    log stream --level debug --style compact --predicate 'subsystem == "fyi.savi.morse"'
