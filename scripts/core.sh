#!/usr/bin/env bash
# The part of Morse written in Blood (Core/), which the Mac app links and a Linux app will.
#
#   scripts/core.sh build   Packages/MorseKit/Binaries/MorseTextCore.xcframework, unless it's
#                           already built from this source. The `just` recipes that compile
#                           MorseKit run it first.
#   scripts/core.sh test    its tests, and that its Unicode tables are up to date. Mac or Linux.
set -euo pipefail
cd "$(dirname "$0")/.."

scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT

# shellcheck source=scripts/blood.sh
. scripts/blood.sh

case "${1:-}" in
build)
    [[ $(uname -s) == Darwin ]] || { echo "core: the app's library builds on a Mac; try \`scripts/core.sh test\`" >&2; exit 1; }
    out=Packages/MorseKit/Binaries/MorseTextCore.xcframework
    stamp=$(sha Core/package.blood Core/src/*.blood scripts/core.sh scripts/blood.sh | sha | cut -d' ' -f1)
    [[ $(cat "$out/.source" 2>/dev/null) == "$stamp" ]] && exit 0
    find_blood
    mkdir -p .build Packages/MorseKit/Binaries
    made=$(mktemp -d "$PWD/.build/core.XXXXXXXX")
    scratch+=("$made")
    # In a folder of its own: Xcode puts every package's headers in one place.
    headers="$made/include/MorseTextCore"
    mkdir -p "$headers"
    (cd Core && MACOSX_DEPLOYMENT_TARGET=15.0 "$blood" build . --emit staticlib --target macos-arm64 --rt-prefix morse_blood \
        --emit-header "$headers/morse_core.h" -o "$made/libmorse_core.a")
    printf 'module MorseTextCore {\n    header "morse_core.h"\n    export *\n}\n' >"$headers/module.modulemap"
    xcodebuild -create-xcframework -library "$made/libmorse_core.a" -headers "$made/include" \
        -output "$made/MorseTextCore.xcframework" >/dev/null
    echo "$stamp" >"$made/MorseTextCore.xcframework/.source"
    # A build running beside this one may put its copy there first. `mv` would then nest this one
    # inside it; a rename fails instead, and the other copy will do if it's from the same source.
    [[ ! -e $out ]] || mv "$out" "$made/old" 2>/dev/null || true
    perl -e 'rename($ARGV[0], $ARGV[1]) or exit 1' "$made/MorseTextCore.xcframework" "$out" ||
        [[ $(cat "$out/.source" 2>/dev/null) == "$stamp" ]] || { echo "core: couldn't put the library at $out" >&2; exit 1; }
    echo "core: built $out"
    ;;
test)
    find_blood
    python3 Core/scripts/tables.py --check
    cd Core
    "$blood" check
    "$blood" test
    ;;
*) echo "usage: scripts/core.sh build|test" >&2; exit 2 ;;
esac
