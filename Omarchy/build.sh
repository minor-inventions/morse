#!/usr/bin/env bash
# Builds Morse for Omarchy into .build/out, with the shared rules from Core/. It downloads the
# compiler, the speech engine and the drawing library once, each checked against its checksum.
#   build.sh          the app
#   build.sh test     its tests
# The app needs clang (`mise use -g conda:clang` if you have none). BLOOD_CC names another one.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT
# shellcheck source=scripts/blood.sh
. scripts/blood.sh
[[ $platform == linux-x86_64 ]] || { echo "omarchy: builds on 64-bit x86 Linux only" >&2; exit 1; }
clang=${BLOOD_CC:-clang}
[[ ${1:-} == test ]] || "$clang" --version >/dev/null 2>&1 || { echo "omarchy: needs a working clang; try \`mise use -g conda:clang\`" >&2; exit 1; }
find_blood

# get NAME URL SHA256: `$cache/NAME`, downloaded if it isn't there.
get() {
    if [[ ! -f $cache/$1 ]]; then
        local temp
        temp=$(mktemp "$cache/.get.XXXXXXXX")
        scratch+=("$temp")
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 -o "$temp" "$2"
        echo "$3  $temp" | sha256sum --check --quiet
        mv "$temp" "$cache/$1"
    fi
    echo "$3  $cache/$1" | sha256sum --check --quiet
}
mkdir -p "$cache"
engine=sherpa-onnx-v2.0.4-linux-x64-shared-no-tts-lib
get "$engine.tar.bz2" "https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.4/$engine.tar.bz2" \
    dcf27991f0c4becbc631087df6bb7459ebd9a87cbf7d92d5fbd4c77a7ba61293
get sherpa-onnx-2.0.4-c-api.h https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v2.0.4/sherpa-onnx/c-api/c-api.h \
    584fab7e0a2e5efc2655fcf181f5949bf2fb506fbec0994c042cdf57b3ed277b
[[ ${1:-} == test ]] || get wgpu-native-29.0.1.1.zip https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip \
    95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a

# Blood wants both packages under one workspace, and the compiler pinned there instead of in Core.
work=$PWD/Omarchy/.build/work out=$PWD/Omarchy/.build/out
vendor=$work/app/vendor
rm -rf "$work/morse" "$work/app"
mkdir -p "$vendor/include/sherpa-onnx/c-api" "$vendor/lib" "$out/lib"
cp Omarchy/app/*.* "$work/app/"
cp -r Core "$work/morse"
sed -i '/toolchain:/d' "$work/morse/package.blood"
echo "Workspace { members: [\"app\", \"morse\"], toolchain: \"$version\" }" >"$work/workspace.blood"
mv "$work/app/package.lock" "$work/package.lock"
cp "$cache/sherpa-onnx-2.0.4-c-api.h" "$vendor/include/sherpa-onnx/c-api/c-api.h"
tar -xjf "$cache/$engine.tar.bz2" -C "$vendor/lib" --strip-components=2 "$engine/lib/libsherpa-onnx-c-api.so" "$engine/lib/libonnxruntime.so"

# Blood UI finds wgpu-native through the compiler, so it gets a wrapper, with the compiler's own
# headers beside it: Blood refuses any others. A bare "-v" only asks which compiler this is. The
# plain settings are for conda's clang, which otherwise looks for a C library of its own.
if [[ ${1:-} != test ]]; then
    python3 -I -m zipfile -e "$cache/wgpu-native-29.0.1.1.zip" "$work/wgpu"
    mkdir -p "$work/cc/bin" "$work/cc/lib"
    ln -sfn "$(dirname "$("$clang" -print-resource-dir)")" "$work/cc/lib/clang"
    ln -sfn "$work/wgpu/include" "$work/cc/include"
    plain="--no-default-config --gcc-toolchain=/usr"
    cat >"$work/cc/bin/clang" <<CC
#!/bin/sh
if [ "\$1" = -v ] && [ \$# -le 2 ]; then exec "$clang" $plain "\$@"; fi
exec "$clang" $plain --ld-path=/usr/bin/ld -DUI_LINUX_HAS_WGPU=1 -I"$work/cc/include" -L"$work/wgpu/lib" "\$@"
CC
    chmod +x "$work/cc/bin/clang"
    export BLOOD_CC=$work/cc/bin/clang
fi
export BLOOD_TOOLCHAIN=local LD_LIBRARY_PATH=$vendor/lib:$work/wgpu/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
cd "$work"
# Blood UI and what it needs, at the versions and checksums in package.lock.
env -u BLOOD_OFFLINE "$blood" pkg fetch
case "${1:-}" in
test)
    # The tests run neither the C nor much of the app, so at least check that they compile.
    cc -fsyntax-only -std=c11 -Wall -Wextra -Werror -Iapp/vendor/include app/ears.c
    "$blood" check app
    "$blood" test app --engine vm
    ;;
"")
    "$blood" build morse_omarchy.main -o "$out/morse"
    cp "$vendor"/lib/*.so wgpu/lib/libwgpu_native.so "$out/lib/"
    ;;
*) echo "usage: build.sh [test]" >&2; exit 2 ;;
esac
