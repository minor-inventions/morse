#!/usr/bin/env bash
# linux-test.sh [checkout]: on Linux (no Xcode), build this checkout's MorseCore and
# MorseCodeWords and run CodeRulesTests.swift, CodeWordsTests.swift and any test file
# added since the starting commit. A shim stands in for the dictation pipeline's
# `written(_:in:)` helper: spelling (starter list), the rules stage, then code words.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "${1:-.}" && git rev-parse --show-toplevel)
src=$root/Packages/MorseKit
pkg=$(mktemp -d); trap 'rm -rf "$pkg"' EXIT
mkdir -p "$pkg/Sources/MorseCore" "$pkg/Sources/MorseCodeWords" "$pkg/Tests/LinuxTests"
# A missing entry is expected for new files. A read error invalidates the run.
listed() {
  local status
  grep -xF -- "$1" "$here/$2" >/dev/null && return 0
  status=$?
  if (( status != 1 )); then exit "$status"; fi
  return 1
}
for f in "$src"/Sources/MorseCore/*.swift; do
  b=$(basename "$f")
  if listed "$b" linux-core-files.txt || ! listed "$b" core-files-at-start.txt; then cp "$f" "$pkg/Sources/MorseCore/"; fi
done
cp -r "$src/Sources/MorseCore/Resources" "$pkg/Sources/MorseCore/"
cp "$src"/Sources/MorseCodeWords/*.swift "$pkg/Sources/MorseCodeWords/"
cp "$here/Shim.swift" "$pkg/Tests/LinuxTests/"
cp "$src/Tests/MorseKitTests/CodeRulesTests.swift" "$src/Tests/MorseKitTests/CodeWordsTests.swift" "$pkg/Tests/LinuxTests/"
for f in "$src"/Tests/MorseKitTests/*.swift; do
  b=$(basename "$f")
  listed "$b" test-files-at-start.txt || cp "$f" "$pkg/Tests/LinuxTests/"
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
cd "$pkg"
set +e
swift test "${@:2}" 2>&1 | sed "s|$pkg/Sources/|Packages/MorseKit/Sources/|g; s|$pkg/Tests/LinuxTests/|Tests/|g"
statuses=("${PIPESTATUS[@]}")
if (( statuses[0] != 0 )); then exit "${statuses[0]}"; fi
exit "${statuses[1]}"
