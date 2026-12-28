#!/usr/bin/env bash
# A SwiftPM-style shared checkout backed by a local bare mirror.
set -euo pipefail
trim="$(cd "$(dirname "$0")" && pwd)/ci-trim-packages.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GITHUB_ACTIONS=true
git init -q source
for i in 1 2; do
    echo "$i" >source/file
    git -C source add file
    git -C source -c user.name=test -c user.email=test@example.org -c commit.gpgsign=false commit -qm "$i"
done
git -C source -c user.name=test -c user.email=test@example.org tag -a v1.0.0 -m pinned
for stage in tests build; do
    base="$PWD/Packages/MorseKit/.build"
    if [[ $stage == build ]]; then base="$PWD/.build/xcode/SourcePackages"; fi
    repo="$base/repositories/FluidAudio-test"
    checkout="$base/checkouts/FluidAudio"
    git clone -q --mirror source "$repo"
    git clone -q --shared "$repo" "$checkout"
    git -C "$checkout" checkout -q --detach HEAD
    "$trim" "$stage" reset
    [[ -d $checkout ]]
    "$trim" "$stage" trim
    "$trim" "$stage" trim
    [[ $(git -C "$checkout" rev-list --count HEAD) == 1 ]]
    [[ $(git -C "$checkout" rev-parse HEAD) == "$(git -C source rev-parse HEAD)" ]]
    [[ $(git -C "$checkout" rev-parse v1.0.0) == "$(git -C source rev-parse v1.0.0)" ]]
    [[ $(git -C "$checkout" remote get-url origin) == "$repo" ]]
    [[ -z $(git -C "$checkout" status --porcelain) ]]
    "$trim" "$stage" reset
    [[ ! -e $checkout && ! -e $repo ]]
done
echo "ci-trim-packages: both cache layouts pass"
