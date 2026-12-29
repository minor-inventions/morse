#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,harness,probes,Packages/MorseKit/Sources/{MorseCore/Resources,MorseCodeWords}}
cp harness/{grade.sh,Shim.swift,linux-core-files.txt} "$work/harness/"
cd "$work"
touch Packages/MorseKit/Sources/{MorseCore,MorseCodeWords}/Example.swift
export PATH="$work/bin:$PATH" trace="$work/trace"
cat >bin/git <<'MOCK'
#!/bin/bash
case "$3" in
  rev-parse) echo "$PWD" ;;
  cat-file) exit 1 ;;
  show) exit "${SHOW_STATUS:-0}" ;;
esac
MOCK
cat >bin/swift <<'MOCK'
#!/bin/bash
echo "$1" >>"$trace"
if [[ $1 == build ]]; then exit "${BUILD_STATUS:-0}"; fi
exit 1
MOCK
chmod +x bin/*
echo 'import sys; print(sys.argv[3])' > harness/parse.py
grade() { bash harness/grade.sh "$work" t1 out; }
if grade 2>/dev/null; then exit 1; fi
[[ ! -e trace ]]
touch probes/t1.swift
if SHOW_STATUS=1 grade; then exit 1; fi
[[ ! -e trace ]]
BUILD_STATUS=1 grade
[[ $(cat out/result.json) == '{"builds": false}' && $(cat trace) == build ]]
grade
[[ $(cat out/result.json) == 1 ]]
