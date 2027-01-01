#!/usr/bin/env bash
# Decides whether a merge to main, whose checks passed in the merge queue, ships as a beta.
#
#   scripts/beta-ship.sh <checked commit> <main> [<number of the newest published beta>] [mac|omarchy]
#
# Prints `ship=true` or `ship=false` for $GITHUB_OUTPUT, and why on stderr. It ships when:
#   - the checked commit is on main;
#   - no later commit on main changes the app (that one's beta run will ship it instead);
#   - something in the app changed since the newest beta. Beta N was built from the
#     first-parent commit of main with N commits in its history (`git rev-list --count`).
# Docs, research, skills, evals and other files the app never builds from don't count.
set -euo pipefail

source=$1 main=$2 last=${3:-}
# shellcheck source=scripts/release-paths.sh
. "$(dirname "$0")/release-paths.sh"
case ${4:-mac} in
    mac) app=("${mac[@]}") ;;
    omarchy) app=("${omarchy[@]}") ;;
    *) echo "Unknown platform" >&2; exit 2 ;;
esac

ship() { echo "ship=$1"; echo "beta: $2" >&2; exit 0; }

source=$(git rev-parse --verify "$source^{commit}")
git merge-base --is-ancestor "$source" "$main" || ship false "${source:0:8} is not on main"

newer=$(git log --first-parent --format=%h "$source..$main" -- "${app[@]}" | tail -1)
[[ -z "$newer" ]] || ship false "$newer on main changes the app too, so its beta run ships it"

[[ -n "$last" ]] || ship true "no beta is published yet"
[[ "$last" =~ ^[1-9][0-9]*$ ]] || { echo "beta: not a beta number: $last" >&2; exit 1; }

built=""
while read -r commit; do
    count=$(git rev-list --count "$commit")
    ((count > last)) && continue
    ((count == last)) && built=$commit
    break
done < <(git rev-list --first-parent "$main")
if [[ -z "$built" ]]; then
    tip=$(git rev-list --count "$main")
    ((last < tip)) || { echo "beta: beta $last is newer than main ($tip commits); check the feed" >&2; exit 1; }
    ship true "beta $last isn't a commit on main, so ${source:0:8} ships"
fi

git merge-base --is-ancestor "$built" "$source" ||
    ship false "beta $last (${built:0:8}) is newer than ${source:0:8}"
changed=$(git diff --name-only "$built" "$source" -- "${app[@]}" | sed -n 1,3p)
[[ -n "$changed" ]] || ship false "nothing the app builds from changed since beta $last (${built:0:8})"
ship true "the app changed since beta $last (${built:0:8}): $changed"
