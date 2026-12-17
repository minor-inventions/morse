#!/usr/bin/env bash
set -euo pipefail
scripts=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GITHUB_STEP_SUMMARY="$tmp/summary"
expect() { # level, warning, restored key, [check outcome]
    local log warning
    : > "$GITHUB_STEP_SUMMARY"
    log=$("$scripts/ci-rebuild.sh" tests out start "$3" "$pins" "${4:-success}")
    grep -Fq "**$1**" summary || { cat summary; exit 1; }
    if [[ $log == *::warning::* ]]; then warning=yes; else warning=no; fi
    [[ $warning == "$2" ]] || { echo "Expected warning=$2 for $1, got '$log'"; exit 1; }
}
git init -q
commit() {
    git add Packages project.yml
    git -c user.name=t -c user.email=t@example.org -c commit.gpgsign=false commit -qm test
    pins="tests-xcode-$("$scripts/package-pins.sh" | cut -c1-16)-"
}
mkdir -p Packages/MorseKit out/checkouts/unused.build
touch Packages/MorseKit/Package.{resolved,swift}
echo '  - package: Library' >project.yml
commit
touch -t 202512011200 start
expect incomplete no "" failure
mkdir -p out/debug/MorseCore.build out/MorseKit.build/Debug/Dependency.build/Objects-normal/arm64
ours=out/debug/MorseCore.build/ours.o
lib=out/MorseKit.build/Debug/Dependency.build/Objects-normal/arm64/lib.o
touch -t 202501011200 "$ours" "$lib" out/checkouts/unused.build/stale.o
expect incomplete no "${pins}targets-abc" failure
expect warm no "${pins}targets-abc"
touch -t 202601011200 "$ours"
expect "our code only" no "${pins}old-abc"
touch -t 202601011200 "$lib"
expect everything yes "${pins}targets-abc"
expect everything yes ""
echo '.target(name: "MorseShell", dependencies: ["MorseCore"])' >> Packages/MorseKit/Package.swift
commit
expect everything yes tests-xcode-other-abc
echo 'updated pin' >> Packages/MorseKit/Package.resolved
commit
expect everything no tests-xcode-other-abc
echo 'ci-rebuild: 8 cases pass'
