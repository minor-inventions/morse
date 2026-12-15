#!/bin/bash
# Exercise the built Debug code with a transparent, nonactivating editor instead
# of the user's front window. No relaunch, key injection, accounts or screen capture.
set -euo pipefail
cd "$(dirname "$0")/.."
build="$PWD/.build/xcode-check-unsigned/Build"
products="$build/Products/Debug"
contents="$products/Morse.app/Contents"
checkouts="$PWD/.build/xcode/SourcePackages/checkouts"
maps="$build/Intermediates.noindex/GeneratedModuleMaps"
out="$PWD/.build/control-fixtures"
mkdir -p "$out"
for fixture in Fixture WebFixture; do
    xcrun swiftc -swift-version 6 -parse-as-library "Tools/control-fixtures/$fixture.swift" -o "$out/$fixture"
done
xcrun swiftc -swift-version 6 Tools/control-fixtures/Press.swift -o "$out/Press"
# Import the app itself. Swift loads the C modules referenced by the speech engines
# even though this test never starts the app's audio pipeline.
xcrun swiftc -swift-version 6 -parse-as-library -I "$products" \
    -I "$products/include/CNemoTextProcessing" -I "$checkouts/FluidAudio/Sources/FastClusterWrapper/include" \
    -I "$checkouts/FluidAudio/Sources/MachTaskSelfWrapper/include" \
    -I "$checkouts/swift-numerics/Sources/_NumericsShims/include" -I "$checkouts/mlx-swift/Source/Cmlx/include" \
    -I "$checkouts/zstd/lib" -Xcc "-fmodule-map-file=$maps/yyjson.modulemap" \
    -Xcc "-fmodule-map-file=$maps/OnnxRuntimeBindings.modulemap" -F "$products" -F "$contents/Frameworks" \
    -Xlinker -rpath -Xlinker "$contents/MacOS" -Xlinker -rpath -Xlinker "$contents/Frameworks" \
    "$contents/MacOS/Morse.debug.dylib" Tools/control-fixtures/{Interface,CompanionChecks}.swift -o "$out/Interface"
scripts/app-lock.sh "$out/Interface" "$out" "$contents/Helpers/cua-driver"
