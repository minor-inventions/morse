#!/usr/bin/env bash
# Builds Morse for Omarchy into .build/out, with the shared rules from Core/. It downloads the
# compiler, the speech engine and the drawing library once, each checked against its checksum.
#   build.sh          the app
#   build.sh test     its tests
#   build.sh test-settings    native Blood UI input tests, with clang
# Blood UI embeds its shaders with C23 #embed. BLOOD_CC selects the compiler.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT
# shellcheck source=scripts/blood.sh
. scripts/blood.sh
[[ $platform == linux-x86_64 ]] || { echo "omarchy: builds on 64-bit x86 Linux only" >&2; exit 1; }
clang=${BLOOD_CC:-clang}
if [[ ${1:-} != test ]]; then
    if ! "$clang" --no-default-config -std=c23 -x c -fsyntax-only - <<'C'
static const char version[] = {
#embed "VERSION" suffix(,)
    0
};
C
    then
        echo "omarchy: Blood UI needs C23 #embed. Set BLOOD_CC to Clang 19 or newer." >&2
        exit 1
    fi
fi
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
engine=transcribe-native-0.6.0-linux-x86_64-cpu-vulkan
get "$engine.tar.gz" "https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/$engine.tar.gz" \
    6c5825c73f98f7413c66450fabb31e9c3213434f9491356aa78e09ea8964da6d
get transcribe-0.6.0.h https://raw.githubusercontent.com/handy-computer/transcribe.cpp/v0.6.0/include/transcribe.h \
    0805c6208f32446bb9fea011861062c6557ca035c9d939146dd42b0c0a5b7312
[[ ${1:-} == test ]] || get wgpu-native-29.0.1.1.zip https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip \
    95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a

# Blood wants both packages under one workspace, and the compiler pinned there instead of in Core.
work=$PWD/Omarchy/.build/work out=$PWD/Omarchy/.build/out
vendor=$work/app/vendor
rm -rf "$work/morse" "$work/app"
mkdir -p "$vendor/include" "$vendor/lib"
cp Omarchy/app/*.* "$work/app/"
cp -r Core "$work/morse"
sed -i '/toolchain:/d' "$work/morse/package.blood"
echo "Workspace { members: [\"app\", \"morse\"], toolchain: \"$version\" }" >"$work/workspace.blood"
mv "$work/app/package.lock" "$work/package.lock"
cp "$cache/transcribe-0.6.0.h" "$vendor/include/transcribe.h"
tar -xzf "$cache/$engine.tar.gz" -C "$vendor/lib" --strip-components=1
rm "$vendor/lib/contract.json"

# Blood UI finds wgpu-native through the compiler, so it gets a wrapper, with the compiler's own
# headers beside it: Blood refuses any others. A bare "-v" only asks which compiler this is. The
# plain settings are for conda's clang, which otherwise looks for a C library of its own. Blood
# passes lld-only flags when it picks lld, so the system linker is only the default.
if [[ ${1:-} != test ]]; then
    python3 -I -m zipfile -e "$cache/wgpu-native-29.0.1.1.zip" "$work/wgpu"
    mkdir -p "$work/cc/bin" "$work/cc/lib"
    ln -sfn "$(dirname "$("$clang" -print-resource-dir)")" "$work/cc/lib/clang"
    ln -sfn "$work/wgpu/include" "$work/cc/include"
    plain="--no-default-config --gcc-toolchain=/usr"
    # Blood runs tests that touch nothing outside without LD_LIBRARY_PATH.
    libs=
    [[ ${1:-} != test-settings ]] || libs="-Wno-unused-command-line-argument -Wl,--disable-new-dtags,-rpath,$vendor/lib,-rpath,$work/wgpu/lib"
    cat >"$work/cc/bin/clang" <<CC
#!/bin/sh
if [ "\$1" = -v ] && [ \$# -le 2 ]; then exec "$clang" $plain "\$@"; fi
linker=--ld-path=/usr/bin/ld
for arg; do case "\$arg" in -fuse-ld=*|--ld-path=*) linker= ;; esac; done
exec "$clang" $plain \$linker -DUI_LINUX_HAS_WGPU=1 -I"$work/cc/include" -L"$work/wgpu/lib" $libs "\$@"
CC
    chmod +x "$work/cc/bin/clang"
    export BLOOD_CC=$work/cc/bin/clang
    if [[ -z ${1:-} ]]; then
        "$PWD/scripts/build-cleaner.sh" "$out/cleaner" --meeting-search
        "$PWD/scripts/build-command.sh" "$out/morse-command"
    fi
fi
export BLOOD_TOOLCHAIN=local LD_LIBRARY_PATH=$vendor/lib:$work/wgpu/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
cd "$work"
# Blood UI and what it needs, at the versions and checksums in package.lock.
env -u BLOOD_OFFLINE "$blood" pkg fetch
case "${1:-}" in
test)
    # The Blood VM skips the C bindings. Exercise the worker separately.
    cc -fsyntax-only -std=gnu11 -Wall -Wextra -Werror -Iapp/vendor/include app/ears.c app/cleaner.c
    "$blood" check app
    python3 ../../../scripts/shared-rules.py bindings "$blood"
    "$blood" test app --engine vm --skip-tag native
    cc -shared -fPIC -pthread app/cleaner.c -o cleaner-test.so
    python3 -I ../../tests/worker.py
    python3 -IB ../../tests/meetings.py
    python3 -IB ../../tests/window.py
    python3 -IB ../../tests/meeting_keys.py
    ;;
test-settings)
    config=$(mktemp -d)
    scratch+=("$config")
    export MORSE_TEST_CONFIG=$config XDG_CONFIG_HOME=$config
    "$blood" test app --tag native --engine native
    ;;
"")
    "$blood" build morse_omarchy.main -o "$out/morse"
    rm -rf "${out:?}/lib"
    mkdir -p "$out/lib"
    cp -r "$vendor"/lib/* wgpu/lib/libwgpu_native.so "$out/lib/"
    cp ../../desktop/meetings.py ../../desktop/window.py ../../desktop/meeting_keys.py ../../desktop/morse-model "$out/"
    ;;
*) echo "usage: build.sh [test|test-settings]" >&2; exit 2 ;;
esac
