#!/usr/bin/env bash
# The part of Morse written in Blood (Core/), which the Mac app links and a Linux app will.
#
#   scripts/core.sh build   Packages/MorseKit/Binaries/MorseTextCore.xcframework, unless it's
#                           already built from this source. The `just` recipes that compile
#                           MorseKit run it first.
#   scripts/core.sh test    its tests, and that its Unicode tables are up to date. Mac or Linux.
#
# Blood is pre-alpha and changes daily, so the compiler is pinned: this version, these bytes. It's
# downloaded once per Mac (140 MB) unless Blood's own installer already put it in ~/.blood.
set -euo pipefail
cd "$(dirname "$0")/.."

version=0.0.26
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) platform=macos-arm64 sum=d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028 ;;
    Linux-x86_64) platform=linux-x86_64 sum=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 ;;
    Linux-aarch64) platform=linux-arm64 sum=5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870 ;;
    *) echo "core: Blood $version doesn't run on $(uname -sm)" >&2; exit 1 ;;
esac
if [[ $(uname -s) == Darwin ]]; then cache="$HOME/Library/Caches/morse"; else cache="${XDG_CACHE_HOME:-$HOME/.cache}/morse"; fi
sha() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT

# Sets `blood` to the pinned compiler, downloading it if this machine doesn't have it.
find_blood() {
    local installed="$HOME/.blood/toolchains/v$version" own="$cache/blood-$version-$platform" temp
    # The installer writes the checksum of the archive it unpacked.
    if [[ -x $installed/blood && $(cat "$installed/.archive-sha256" 2>/dev/null) == "$sum" ]]; then
        blood=$installed/blood
        return
    fi
    if [[ ! -x $own/blood ]]; then
        mkdir -p "$cache"
        temp=$(mktemp -d "$cache/.blood.XXXXXXXX")
        scratch+=("$temp")
        echo "core: downloading Blood $version"
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 -o "$temp/blood.tar.gz" \
            "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$platform.tar.gz"
        [[ $(sha "$temp/blood.tar.gz" | cut -d' ' -f1) == "$sum" ]] || { echo "core: Blood's download has an unexpected checksum" >&2; exit 1; }
        mkdir "$temp/blood"
        tar -xzf "$temp/blood.tar.gz" -C "$temp/blood"
        # Another worktree may have finished first; either copy will do.
        mv "$temp/blood" "$own" 2>/dev/null || [[ -x $own/blood ]] || { echo "core: couldn't install Blood at $own" >&2; exit 1; }
    fi
    blood=$own/blood
}

export BLOOD_TOOLCHAIN=local BLOOD_OFFLINE=1
# Blood compiles through clang. Swift ships one, for a Linux machine without its own.
if [[ -z ${BLOOD_CC:-} ]] && ! command -v clang >/dev/null && command -v swift >/dev/null; then
    BLOOD_CC="$(dirname "$(readlink -f "$(command -v swift)")")/clang"
    export BLOOD_CC
fi
case "${1:-}" in
build)
    [[ $(uname -s) == Darwin ]] || { echo "core: the app's library builds on a Mac; try \`scripts/core.sh test\`" >&2; exit 1; }
    out=Packages/MorseKit/Binaries/MorseTextCore.xcframework
    stamp=$(sha Core/package.blood Core/src/*.blood scripts/core.sh | sha | cut -d' ' -f1)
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
