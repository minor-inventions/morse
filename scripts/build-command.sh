#!/usr/bin/env bash
# The `morse` command's search, show and mcp, written in Blood (Command/) over the shared rules in Core/.
#   scripts/build-command.sh FILE    builds it there, on a Mac or x86-64 Linux
#   scripts/build-command.sh test    its tests
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT
# shellcheck source=scripts/blood.sh
. scripts/blood.sh
out=${1:?usage: build-command.sh FILE|test}
[[ $out == test || $out == /* ]] || out=$PWD/$out
find_blood >&2
if [[ $platform == linux-* && -z ${BLOOD_CC:-} ]] && ! clang --version >/dev/null 2>&1 && command -v mise >/dev/null; then
    BLOOD_CC="$(mise where swift)/usr/bin/clang"
    export BLOOD_CC
fi
work=$(mktemp -d)
scratch+=("$work")
# Blood wants both packages under one workspace, and the compiler pinned there instead of in Core.
cp -r Command "$work/command"
cp -r Core "$work/morse"
sed '/toolchain:/d' Core/package.blood >"$work/morse/package.blood"
echo "Workspace { members: [\"command\", \"morse\"], toolchain: \"$version\" }" >"$work/workspace.blood"
printf 'namespace morse_command\n\npub const VERSION: str = "%s"\n' "$(tr -d '[:space:]' <VERSION)" >"$work/command/version.blood"
# A Mac build reads the library of the app it goes into. Builds outside a release are Morse Dev.
bundle=""
[[ $platform != macos-* ]] || bundle=${PRODUCT_BUNDLE_IDENTIFIER:-fyi.savi.morse.dev}
printf 'pub const BUNDLE: str = "%s"\n' "$bundle" >>"$work/command/version.blood"
cd "$work"
if [[ $out == test ]]; then
    "$blood" check command
    "$blood" test command
    exit
fi
[[ $platform != macos-arm64 ]] || export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p "$(dirname "$out")"
"$blood" build morse_command.main -o "$work/built" >&2
install -m755 "$work/built" "$out"
