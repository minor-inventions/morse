#!/usr/bin/env bash
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/ci-rebuild.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GITHUB_STEP_SUMMARY="$tmp/summary"
expect() { # level, warning, restored key
    : > "$GITHUB_STEP_SUMMARY"
    log=$("$script" tests out start "$3" tests-xcode-pins-)
    grep -Fq "**$1**" summary || { cat summary; exit 1; }
    if [[ $log == *::warning::* ]]; then warning=yes; else warning=no; fi
    [[ $warning == "$2" ]] || { echo "Expected warning=$2 for $1, got '$log'"; exit 1; }
}
git init -q
commit() { git -c user.name=t -c user.email=t@example.org -c commit.gpgsign=false commit --allow-empty -qm test; }
commit
commit
mkdir -p out/debug/{MorseCore,Dependency}.build out/checkouts/unused.build
touch -t 202512011200 start
touch -t 202501011200 out/debug/MorseCore.build/ours.o out/debug/Dependency.build/lib.o out/checkouts/unused.build/stale.o
expect warm no tests-xcode-pins-targets-abc
touch -t 202601011200 out/debug/MorseCore.build/ours.o
expect "our code only" no tests-xcode-pins-old-abc
touch -t 202601011200 out/debug/Dependency.build/lib.o
expect everything yes tests-xcode-pins-targets-abc
expect everything yes ""
expect everything yes tests-xcode-other-abc
touch project.yml && git add project.yml && commit
expect everything no tests-xcode-other-abc
echo 'ci-rebuild: 6 cases pass'
