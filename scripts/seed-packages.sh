#!/usr/bin/env bash
# Gives a fresh checkout the package downloads another checkout of this repo already has,
# so a new worktree doesn't clone MLX and its submodules from GitHub again (that clone can
# crawl for hours). Copies with `cp -c` (APFS clones: instant, no extra disk). Only fills
# places that are empty; the build still resolves to the pinned versions in Package.resolved,
# so a copy that's a little behind just gets updated, not trusted. No network, no prompts.
# Copied package state names the donor's folders; `rehome` points it back at this checkout,
# so removing the donor later doesn't break this one's build.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
cd "$root"

# Where packages live, per build: Xcode's (Debug, Release, live test) and SwiftPM's.
xcode_dirs=(.build/xcode .build/xcode-release .build/xcode-live)
spm_dirs=(Packages/MorseKit/.build Tools/speech-bench/.build)

# With no argument, preserve the full seed for manual setup. A recipe needs only one
# destination. Keep both arrays populated for Bash 3.2 under nounset.
destination=${1:-all}
case $destination in
    all) ;;
    debug) xcode_dirs=(.build/xcode) ;;
    release|live) xcode_dirs=(".build/xcode-$1") ;;
    tests) spm_dirs=(Packages/MorseKit/.build) ;;
    speech) spm_dirs=(Tools/speech-bench/.build) ;;
    *) echo "Unknown package destination: $1" >&2; exit 2 ;;
esac

others() { git worktree list --porcelain | sed -n 's/^worktree //p' | grep -Fvx "$root" || true; }

# Prefers a donor whose MLX submodule is complete (the slow part to clone), else any.
find_donor() { # $1: Xcode build directory in the donor
    local rel=$1 base cand pass
    for pass in full any; do
        while IFS= read -r base; do
            cand="$base/$rel/SourcePackages"
            [ -d "$cand/checkouts" ] || continue
            if [ "$pass" = full ] && [ ! -f "$cand/checkouts/mlx-swift/Source/Cmlx/mlx/CMakeLists.txt" ]; then continue; fi
            echo "$cand"; return 0
        done < <(others)
    done
    return 1
}

# Shared clones normally borrow from the exact mirror we just copied. If a
# previous seed points further back, verify the same-named mirror has the
# checkout's history before switching. SwiftPM makes these files read-only.
rehome_git() {
    local donor=$1 staged=$2 dest=$3 gitdir=$4 alt objects name origin mirror
    alt="$gitdir/objects/info/alternates"
    [[ -f $alt ]] || return 0
    [[ $(cd -P "$gitdir/objects/info" && pwd) == "$gitdir/objects/info" ]] || {
        echo "seed-packages: refusing to edit linked Git metadata at $gitdir" >&2
        return 1
    }
    objects=$(<"$alt")
    name=${objects%/objects}
    name=${name##*/}
    mirror="$staged/repositories/$name"
    if [[ $gitdir == "$staged"/checkouts/* && $objects == /*/repositories/*/objects &&
          -d $mirror/objects ]]; then
        origin=$(git --git-dir="$gitdir" config --get remote.origin.url || true)
        if [[ $origin == /*/repositories/"$name" ]]; then
            git --git-dir="$gitdir" config remote.origin.url "$dest/repositories/$name"
        fi
        # A mirror that itself borrows objects might not retain the checkout's pin.
        if [[ ! -f $mirror/objects/info/alternates ]]; then
            mv "$alt" "$alt.old"
            printf '%s\n' "$mirror/objects" >"$alt"
            if [[ $objects == "$donor/repositories/$name/objects" ]] ||
                git --git-dir="$gitdir" fsck --connectivity-only --no-dangling >/dev/null 2>&1; then
                printf '%s\n' "$dest/repositories/$name/objects" >"$alt"
                rm -f "$alt.old"
                return 0
            fi
            mv -f "$alt.old" "$alt"
        fi
    fi

    # Import reachable objects while the original alternates are available.
    git --git-dir="$gitdir" repack -a -q
    rm -f "$alt"
    git --git-dir="$gitdir" fsck --connectivity-only --no-dangling
}

# Publish checkouts last. A failed copy or incomplete donor must not leave
# a checkouts directory that causes the next build to skip seeding.
seed() (
    local donor=$1 dest="$root/$2" staged part gitdir alt
    mkdir -p "$dest"
    staged=$(mktemp -d "$dest/.seed.XXXXXXXX")
    trap 'rm -rf "$staged"' EXIT
    shopt -s dotglob
    if [[ $2 == */SourcePackages ]]; then
        cp -cR "$donor"/* "$staged/"
    else
        for part in repositories checkouts artifacts workspace-state.json; do
            [[ ! -e $donor/$part ]] || cp -cR "$donor/$part" "$staged/"
        done
    fi
    export GIT_NO_LAZY_FETCH=1 GIT_ALLOW_PROTOCOL=file
    for gitdir in "$staged"/checkouts/*/.git "$staged"/repositories/*; do
        if [[ -d $gitdir/modules ]]; then
            while IFS= read -r -d '' alt; do
                rehome_git "$donor" "$staged" "$dest" "${alt%/objects/info/alternates}"
            done < <(find "$gitdir/modules" -path '*/objects/info/alternates' -print0)
        fi
        rehome_git "$donor" "$staged" "$dest" "$gitdir"
    done
    for part in "$staged"/*; do
        [[ ${part##*/} != checkouts ]] || continue
        if [[ -d $dest/${part##*/} ]]; then
            cp -cR "$part" "$dest/"
        else
            mv -f "$part" "$dest/"
        fi
    done
    mv "$staged/checkouts" "$dest/"
    echo "seed-packages: $2 from ${donor#"$HOME"/}"
)

states=()
for d in "${xcode_dirs[@]}"; do
    [[ $destination != tests && $destination != speech ]] || continue
    states+=("$d/SourcePackages/workspace-state.json")
    [ -d "$d/SourcePackages/checkouts" ] && continue
    donor=$(find_donor "$d") || donor=$(find_donor .build/xcode) || continue
    seed "$donor" "$d/SourcePackages"
done

for d in "${spm_dirs[@]}"; do
    [[ $destination == all || $destination == tests || $destination == speech ]] || continue
    states+=("$d/workspace-state.json")
    [ -d "$(dirname "$d")" ] || continue
    [ -d "$d/checkouts" ] && continue
    donor=""
    while IFS= read -r base; do
        [ -d "$base/$d/checkouts" ] || continue
        donor="$base/$d"
        [ -f "$donor/checkouts/mlx-swift/Source/Cmlx/mlx/CMakeLists.txt" ] && break
    done < <(others)
    [ -n "$donor" ] || continue
    seed "$donor" "$d"
done

# Package state stores absolute paths. Point every one that names another checkout's build
# folders at this checkout's own copy. Runs every time, so it also repairs older seeds.
rehome() {
    local f
    for f in "${states[@]}"; do
        [ -f "$f" ] || continue
        DEST="$root/${f%/*}" perl -pi -e 's#"[^"]*?/(?:\.build/xcode[^/"]*/SourcePackages|Packages/MorseKit/\.build|Tools/speech-bench/\.build)/#"$ENV{DEST}/#g' "$f"
    done
}
rehome
