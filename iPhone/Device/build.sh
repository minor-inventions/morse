#!/usr/bin/env bash
# Builds the library for an iPhone and the simulator into iPhone/Generated/MorseDevice.xcframework.
# With --test, runs its tests on this Mac instead. Needs rustup: brew install rustup
set -euo pipefail
cd "$(dirname "$0")"
root=$(cd ../.. && pwd)
# Homebrew's own Rust can't build for iOS, and its rustup isn't on the path.
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH" CARGO_TARGET_DIR="$root/.build/device"
command -v rustup >/dev/null || { echo "Install rustup first: brew install rustup" >&2; exit 1; }
if [[ "${1:-}" == --test ]]; then exec cargo test --locked; fi

export IPHONEOS_DEPLOYMENT_TARGET=26.0
libraries=()
for target in aarch64-apple-ios aarch64-apple-ios-sim; do
    cargo build --locked --release --target "$target"
    libraries+=(-library "$CARGO_TARGET_DIR/$target/release/libmorse_device.a" -headers include)
done
out="$root/iPhone/Generated/MorseDevice.xcframework"
rm -rf "$out"
xcodebuild -create-xcframework "${libraries[@]}" -output "$out"
