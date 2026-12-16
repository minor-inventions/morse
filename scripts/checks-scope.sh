#!/usr/bin/env bash
# Whether a Checks run runs the tests and the build. Prints `code=true` or `code=false` for
# $GITHUB_OUTPUT, and why on stderr. Used by .github/workflows/checks.yml; a skipped job
# counts as passed.
#
#   scripts/checks-scope.sh pull_request <base commit>
#   scripts/checks-scope.sh merge_group
#   scripts/checks-scope.sh since <commit> <later commit>   whether code changed in between
#                                                           (warm.yml)
#
# Static always runs. On a pull request, tests and build skip when only docs changed since its
# base, for quick feedback. The merge queue runs everything on exactly what will land on main,
# so nothing reaches main unchecked.
set -euo pipefail

event=$1 base=${2:-} later=${3:-HEAD}
# Paths that never reach the app or its tests (warm.yml's paths-ignore lists the same).
docs=(. ':(exclude)docs' ':(exclude).agents' ':(exclude).out-of-scope' ':(exclude,glob)**/*.md')

scope() { echo "code=$1"; echo "checks: $2" >&2; exit 0; }
# Only docs changed from base to later. An unknown base, or a diff git can't make, counts as code.
docs_only() {
    local changed
    [[ -n $base ]] && git cat-file -e "$base^{commit}" 2>/dev/null &&
        changed=$(git diff --name-only --no-renames "$base...$later" -- "${docs[@]}") && [[ -z $changed ]]
}

case $event in
merge_group) scope true "the merge queue checks everything that will land on main" ;;
pull_request)
    docs_only && scope false "only docs changed since the base, so tests and build skip (the merge queue runs them)"
    scope true "the change touches code"
    ;;
since)
    docs_only && scope false "no code changed from ${base:0:8} to $later"
    scope true "code changed from ${base:0:8} to $later"
    ;;
*) echo "checks-scope: unknown event $event" >&2; exit 2 ;;
esac
