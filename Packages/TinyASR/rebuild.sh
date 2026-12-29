#!/bin/bash
# Run from this folder with a clean upstream checkout as the first argument.
set -euo pipefail
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
here="$PWD"
tmp=$(mktemp -d)
git -C "$1" archive "$revision" src include | tar -x -C "$tmp"
cd "$tmp"
MACOSX_DEPLOYMENT_TARGET=15.0 rustc --edition 2024 --crate-name tinyasr --crate-type staticlib \
    --cfg 'feature="std"' --cfg 'feature="c-api"' -C opt-level=3 -C panic=abort -C lto=fat \
    -C codegen-units=1 -o libTinyASR.a src/lib.rs
# Only keep objects needed by the recognizer.
ld -r -arch arm64 -platform_version macos 15.0 15.0 -u _tinyasr_load libTinyASR.a -o runtime.o
# Drop debug references to the temporary checkout path.
strip -S runtime.o -o clean.o
# Other app dependencies also statically link Rust. Share the unwind personality.
nm -gjU clean.o | grep -E "^_tinyasr_|^_rust_eh_personality$" > exports
nmedit -s exports -o scoped.o clean.o
python3 "$here/coalesce.py"
mkdir Headers
cp include/tinyasr.h Headers/
echo 'module TinyASR { header "tinyasr.h" export * }' > Headers/module.modulemap
ZERO_AR_DATE=1 libtool -static scoped.o -o libTinyASR.a
xcodebuild -create-xcframework -library libTinyASR.a -headers Headers -output "$tmp/TinyASR.xcframework"
echo "Replace the checked-in framework with $tmp/TinyASR.xcframework"
