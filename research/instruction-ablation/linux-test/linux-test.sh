#!/usr/bin/env bash
# linux-test.sh [checkout]: on Linux (no Xcode), build this checkout's MorseCore and
# MorseCodeWords and run CodeRulesTests.swift, CodeWordsTests.swift and any test file
# added since the starting commit. A shim stands in for the dictation pipeline's
# `written(_:in:)` helper: spelling (starter list), the rules stage, then code words.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "${1:-.}" && git rev-parse --show-toplevel)
src=$root/Packages/MorseKit
pkg=$(mktemp -d); trap 'rm -rf "$pkg"' EXIT
mkdir -p "$pkg/Sources/MorseCore" "$pkg/Sources/MorseCodeWords" "$pkg/Tests/LinuxTests"
for f in "$src"/Sources/MorseCore/*.swift; do
  b=$(basename "$f")
  if grep -qxF "$b" "$here/linux-core-files.txt" || ! grep -qxF "$b" "$here/core-files-at-start.txt"; then cp "$f" "$pkg/Sources/MorseCore/"; fi
done
cp -r "$src/Sources/MorseCore/Resources" "$pkg/Sources/MorseCore/"
cp "$src"/Sources/MorseCodeWords/*.swift "$pkg/Sources/MorseCodeWords/"
cp "$here/Shim.swift" "$pkg/Tests/LinuxTests/"
cp "$src/Tests/MorseKitTests/CodeRulesTests.swift" "$src/Tests/MorseKitTests/CodeWordsTests.swift" "$pkg/Tests/LinuxTests/"
for f in "$src"/Tests/MorseKitTests/*.swift; do
  grep -qxF "$(basename "$f")" "$here/test-files-at-start.txt" || cp "$f" "$pkg/Tests/LinuxTests/"
done
cat >"$pkg/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "LinuxTests", targets: [
  .target(name: "MorseCore", resources: [.copy("Resources/starter-words.txt")]),
  .target(name: "MorseCodeWords", dependencies: ["MorseCore"]),
  .testTarget(name: "LinuxTests", dependencies: ["MorseCore", "MorseCodeWords"]),
])
P
cd "$pkg" && swift test "${@:2}" 2>&1 | sed "s|$pkg/Sources/|Packages/MorseKit/Sources/|g; s|$pkg/Tests/LinuxTests/|Tests/|g"
exit "${PIPESTATUS[0]}"
