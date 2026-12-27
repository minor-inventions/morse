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
spm_parts=(repositories checkouts artifacts workspace-state.json)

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

others() { git worktree list --porcelain | sed -n 's/^worktree //p' | grep -vx "$root" || true; }

# Prefers a donor whose MLX submodule is complete (the slow part to clone), else any.
find_donor() { # $1: kind (xcode), $2: relative dir in the donor
    local want=$1 rel=$2 base cand pass
    for pass in full any; do
        while IFS= read -r base; do
            for cand in "$base/$rel"; do
                [ "$want" = xcode ] && cand="$cand/SourcePackages"
                [ -d "$cand/checkouts" ] || continue
                if [ "$pass" = full ] && [ ! -f "$cand/checkouts/mlx-swift/Source/Cmlx/mlx/CMakeLists.txt" ]; then continue; fi
                echo "$cand"; return 0
            done
        done < <(others)
    done
    return 1
}

states=()
for d in "${xcode_dirs[@]}"; do
    [[ $destination != tests && $destination != speech ]] || continue
    states+=("$d/SourcePackages/workspace-state.json")
    [ -d "$d/SourcePackages/checkouts" ] && continue
    donor=$(find_donor xcode "$d") || donor=$(find_donor xcode .build/xcode) || continue
    mkdir -p "$d"
    cp -cR "$donor" "$d/" && echo "seed-packages: $d/SourcePackages from ${donor#"$HOME"/}"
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
    mkdir -p "$d"
    for part in "${spm_parts[@]}"; do
        [ -e "$donor/$part" ] && cp -cR "$donor/$part" "$d/"
    done
    echo "seed-packages: $d from ${donor#"$HOME"/}"
done

# Package state stores absolute paths. Point every one that names another checkout's build
# folders at this checkout's own copy. Runs every time, so it also repairs older seeds.
rehome() {
    local f
    for f in "${states[@]}"; do
        [ -f "$f" ] || continue
        ROOT="$root" perl -pi -e 's#"[^"]*?(?=/(?:\.build/xcode[^/"]*/SourcePackages|Packages/MorseKit/\.build|Tools/speech-bench/\.build)/)#"$ENV{ROOT}#g' "$f"
    done
}
rehome
