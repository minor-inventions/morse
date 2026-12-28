#!/usr/bin/env bash
# Only on disposable CI runners. Keep SwiftPM's alternate object store and checkout
# at their original paths, with the pinned tag and tree but no previous releases.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true ]] || exit 2
case $1 in
    tests) packages=Packages/MorseKit/.build ;;
    build) packages=.build/xcode/SourcePackages ;;
    *) exit 2 ;;
esac
packages="$PWD/$packages"

for name in FluidAudio mlx-audio-swift; do
    checkout="$packages/checkouts/$name"
    [[ -f $checkout/.git/objects/info/alternates ]] || continue
    for repo in "$packages/repositories/$name"-*; do
        [[ -d $repo ]] || continue
        [[ $(cat "$checkout/.git/objects/info/alternates") == "$repo/objects" ]] || continue
        # A different pin may need history we dropped. Let SwiftPM fetch a
        # fresh copy for these two packages, retaining all the other downloads.
        if [[ $2 == reset ]]; then
            if [[ -f $repo/shallow ]]; then
                rm -rf "$checkout" "$repo"
                break
            fi
            continue
        fi
        [[ ! -f $repo/shallow ]] || continue
        revision=$(git -C "$checkout" rev-parse HEAD)
        tag=$(git -C "$repo" describe --tags --exact-match "$revision" 2>/dev/null) || continue
        [[ $tag =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue

        # Local transport only. Prepare both Git directories before replacing either.
        tmp=$(mktemp -d "$packages/trim.XXXXXXXX")
        git clone -q --bare --depth 1 --single-branch --branch "$tag" "file://$repo" "$tmp/store"
        [[ $(git -C "$tmp/store" rev-parse HEAD) == "$revision" ]]
        git -C "$tmp/store" update-ref --no-deref HEAD "$revision"
        cp "$repo/config" "$tmp/store/config"
        git init -q "$tmp/work"
        cp "$tmp/store/shallow" "$tmp/work/.git/shallow"
        echo "$tmp/store/objects" >"$tmp/work/.git/objects/info/alternates"
        git -C "$tmp/work" update-ref --no-deref HEAD "$revision"
        git -C "$tmp/work" update-ref "refs/tags/$tag" "$(git -C "$tmp/store" rev-parse "refs/tags/$tag")"
        git -C "$tmp/work" read-tree "$revision"
        cp "$checkout/.git/config" "$tmp/work/.git/config"
        echo "$repo/objects" >"$tmp/work/.git/objects/info/alternates"
        mv "$repo" "$tmp/old-store"
        mv "$tmp/store" "$repo"
        mv "$checkout/.git" "$tmp/old-git"
        mv "$tmp/work/.git" "$checkout/.git"
        git -C "$checkout" diff --quiet HEAD --
        git -C "$checkout" fsck --no-progress
        du -sh "$tmp/old-store" "$repo"
        rm -rf "$tmp"
    done
done
