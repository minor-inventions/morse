#!/usr/bin/env bash
# grade.sh <checkout> <task: t1|t2> <outdir>: build the checkout's MorseCore + MorseCodeWords on Linux,
# run the hidden probes for the task plus the base regression suites. Writes <outdir>/result.json.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src=$1/Packages/MorseKit; task=$2; out=$3
ORIG=$(git -C "$here" rev-parse --show-toplevel)
mkdir -p "$out"; out=$(cd "$out" && pwd); pkg=$(mktemp -d); trap 'rm -rf "$pkg"' EXIT
mkdir -p "$pkg/Sources/MorseCore" "$pkg/Sources/MorseCodeWords" "$pkg/Tests/Probe"
# MorseCore: every file except the base's Linux-incompatible ones (new files are kept).
for f in "$src"/Sources/MorseCore/*.swift; do
  b=$(basename "$f")
  if grep -qxF "$b" "$here/linux-core-files.txt" || ! git -C "$ORIG" cat-file -e "e83d904:Packages/MorseKit/Sources/MorseCore/$b" 2>/dev/null; then cp "$f" "$pkg/Sources/MorseCore/"; fi
done
cp -r "$src/Sources/MorseCore/Resources" "$pkg/Sources/MorseCore/"
cp "$src"/Sources/MorseCodeWords/*.swift "$pkg/Sources/MorseCodeWords/"
cp "$here/Shim.swift" "$pkg/Tests/Probe/"
cp "$here/../probes/$task.swift" "$pkg/Tests/Probe/Hidden.swift"
# Regression suites as they are on the base commit (the run can't weaken them).
git -C "$ORIG" show e83d904:Packages/MorseKit/Tests/MorseKitTests/CodeRulesTests.swift >"$pkg/Tests/Probe/CodeRulesTests.swift"
git -C "$ORIG" show e83d904:Packages/MorseKit/Tests/MorseKitTests/CodeWordsTests.swift >"$pkg/Tests/Probe/CodeWordsTests.swift"
cat >"$pkg/Package.swift" <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Probe", targets: [
  .target(name: "MorseCore", resources: [.copy("Resources/starter-words.txt")]),
  .target(name: "MorseCodeWords", dependencies: ["MorseCore"]),
  .testTarget(name: "Probe", dependencies: ["MorseCore", "MorseCodeWords"]),
])
P
cd "$pkg"
if ! swift build --build-tests >"$out/build.log" 2>&1; then
  echo '{"builds": false}' >"$out/result.json"; exit 0
fi
status=0
swift test --skip-build >"$out/test.log" 2>&1 || status=$?
python3 -I "$here/parse.py" "$out/test.log" "$task" "$status" >"$out/result.json"
