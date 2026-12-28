#!/usr/bin/env bash
# Run the real seeder with SwiftPM-style shared clones in disposable worktrees.
set -euo pipefail
seed="$(cd "$(dirname "$0")" && pwd)/seed-packages.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd -P "$tmp"
export HOME="$PWD" GIT_CONFIG_GLOBAL="$PWD/.gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file
git config --global user.name fixture
git config --global user.email fixture@example.org
git init -q project
git -C project commit -qm initial --allow-empty
git -C project worktree add -q --detach ../donor
git -C project worktree add -q --detach "../new tree"
git init -q source
echo pinned >source/file
git -C source add file
git -C source commit -qm pinned
git -C source tag v1
git -C source commit -qm newer --allow-empty
tests=Packages/MorseKit/.build
speech=Tools/speech-bench/.build
debug=.build/xcode/SourcePackages
for path in "$tests" "$speech" "$debug"; do
    base="$PWD/donor/$path"
    repo="$base/repositories/Library-123"
    checkout="$base/checkouts/Library"
    git clone -q --mirror source "$repo"
    git clone -q --shared "$repo" "$checkout"
    git -C "$checkout" checkout -q --detach v1
    chmod a-w "$checkout/.git/objects/info/alternates" "$checkout/.git/config"
    echo "{\"path\":\"$base/artifacts/lib\"}" >"$base/workspace-state.json"
done
# An older seed can still borrow from an earlier worktree. The mirror in
# this donor has the same name but lacks the checkout's pinned revision.
older="$PWD/older/$tests/repositories/Older-456"
git clone -q --mirror source "$older"
git init -q --bare "$PWD/donor/$tests/repositories/Older-456"
git clone -q --shared "$older" "$PWD/donor/$tests/checkouts/Older"
# A mirror can itself borrow objects that only its checkout still references.
nested="$PWD/donor/$tests/repositories/Nested-789"
git clone -q --bare --shared source "$nested"
git clone -q --shared "$nested" "$PWD/donor/$tests/checkouts/Nested"
git -C "$nested" update-ref HEAD refs/tags/v1
git clone -q --bare --shared source "donor/$debug/checkouts/Library/.git/modules/Sub"
touch "donor/$tests/build.db" donor/.build/xcode/products
cd "new tree"
mkdir -p Packages/MorseKit Tools/speech-bench
"$seed" tests
[[ ! -e $tests/build.db && ! -e $speech && ! -e .build ]]
"$seed" release
[[ ! -e $debug && ! -e $speech && ! -e .build/xcode-release/products ]]
"$seed"
for path in "$tests" "$speech" "$debug"; do
    base="$HOME/donor/$path"
    [[ $(cat "$base/checkouts/Library/.git/objects/info/alternates") == "$base/repositories/Library-123/objects" ]]
    [[ $(git -C "$base/checkouts/Library" remote get-url origin) == "$base/repositories/Library-123" ]]
done
mv ../donor ../offline
mv ../older ../removed
mv ../source ../gone
git --git-dir="$debug/checkouts/Library/.git/modules/Sub" fsck --full --no-progress
git -C "$tests/checkouts/Nested" fsck --full --no-progress
git -C "$tests/checkouts/Older" fsck --full --no-progress
[[ $(git -C "$tests/checkouts/Older" show HEAD:file) == pinned ]]
for path in "$tests" "$speech" "$debug" .build/xcode-{release,live}/SourcePackages; do
    checkout="$PWD/$path/checkouts/Library"
    git -C "$checkout" fsck --full --no-progress
    [[ $(cat "$checkout/.git/objects/info/alternates") == "$PWD/$path/repositories/Library-123/objects" ]]
    [[ $(git -C "$checkout" show v1:file) == pinned ]]
    [[ $(git -C "$checkout" remote get-url origin) == "$PWD/$path/repositories/Library-123" ]]
    grep -Fq "$PWD/$path/artifacts/lib" "$path/workspace-state.json"
done
"$seed" tests
echo "seed-packages: all five destinations work without the donor"
