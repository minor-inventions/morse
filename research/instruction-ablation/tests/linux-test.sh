#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R linux-test "$work/"
cd "$work"
mkdir -p bin Packages/MorseKit/{Sources/{MorseCore/Resources,MorseCodeWords},Tests/MorseKitTests}
touch Packages/MorseKit/Sources/{MorseCore,MorseCodeWords}/Example.swift
touch Packages/MorseKit/Tests/MorseKitTests/{CodeRulesTests,CodeWordsTests,NewTests}.swift
export PATH="$work/bin:$PATH" trace="$work/trace"
printf '#!/bin/bash\npwd\n' >bin/git
printf '#!/bin/bash\nexit 7\n' >bin/mktemp
printf '#!/bin/bash\necho mkdir >>"$trace"; exit 8\n' >bin/mkdir
cat >bin/swift <<'MOCK'
#!/bin/bash
echo swift >>"$trace"
[[ -f Sources/MorseCore/Example.swift && -f Tests/LinuxTests/NewTests.swift ]] || exit 9
exit "${TEST_STATUS:-0}"
MOCK
chmod +x bin/*
check_status() {
  local status=0
  bash linux-test/linux-test.sh . 2>/dev/null || status=$?
  [[ $status == "$1" ]]
}
check_status 7
[[ ! -e trace ]]
rm bin/mktemp bin/mkdir
for file in linux-test/*.txt Packages/MorseKit/Tests/MorseKitTests/CodeRulesTests.swift; do
  mv "$file" missing
  if check_status 0; then exit 1; fi
  [[ ! -e trace ]]
  mv missing "$file"
done
check_status 0
TEST_STATUS=42 check_status 42
