#!/usr/bin/env bash
# What a Checks run runs. Prints `code=true|false` (the tests and the build) and, for a pull
# request or the merge queue, `scripts=true|false` (the scripts' own tests, in static), for
# $GITHUB_OUTPUT, and why on stderr. Used by .github/workflows/checks.yml; a skipped job counts
# as passed.
#
#   scripts/checks-scope.sh pull_request <base commit>
#   scripts/checks-scope.sh merge_group
#   scripts/checks-scope.sh since <commit> <later commit>   whether code changed in between
#                                                           (warm.yml)
#
# Static guards always run. PRs skip Mac builds for unrelated paths and run the
# scripts' own tests when their inputs could change. The queue checks everything.
set -euo pipefail

event=$1 base=${2:-} later=${3:-HEAD}
# Inputs outside both Mac builds and the script fixtures. Keep warm.yml in sync.
standalone=(. ':(exclude)docs' ':(exclude).agents' ':(exclude).out-of-scope' ':(exclude,glob)**/*.md'
            ':(exclude)research' ':(exclude)iPhone' ':(exclude)Tools' ':(exclude)Omarchy')

# What the scripts' own tests never read: the app, its packages (scripts/boundaries.py checks
# MorseKit's manifest itself) and docs.
app=("${standalone[@]}" ':(exclude)App' ':(exclude)Packages')

scope() { echo "code=$1"; echo "checks: $2" >&2; }
# Nothing in the pathspecs given (what they exclude doesn't count) changed from base to later.
# An unknown base, or a diff git can't make, counts as a change.
unchanged() {
    local changed
    [[ -n $base ]] && git cat-file -e "$base^{commit}" 2>/dev/null &&
        changed=$(git diff --name-only --no-renames "$base...$later" -- "$@") && [[ -z $changed ]]
}
standalone_only() { unchanged "${standalone[@]}"; }

case $event in
merge_group)
    scope true "the merge queue checks everything that will land on main"
    echo "scripts=true"
    ;;
pull_request)
    if standalone_only; then
        scope false "only docs or standalone files changed, so tests and build skip (the merge queue runs them)"
    elif unchanged "${standalone[@]}" ':(exclude)scripts/live-test' \
        ':(exclude)scripts/release.sh' ':(exclude)scripts/beta_publish.py' ':(exclude)scripts/test-beta-publish.py' \
        ':(exclude).github/workflows/beta.yml' ':(exclude).github/workflows/stable.yml' \
        ':(exclude)scripts/omarchy_release.py' ':(exclude)scripts/test-omarchy-release.py' ':(exclude).github/workflows/omarchy.yml' \
        ':(exclude).github/workflows/auto-merge.yml' ':(exclude).github/workflows/pr-ready.yml'; then
        scope false "only release, automation or live harness files changed; static still runs script tests"
    else
        scope true "the change touches code"
    fi
    if unchanged "${app[@]}"; then
        echo "scripts=false"
        echo "checks: no script fixture inputs changed, so the scripts' own tests skip (the merge queue runs them)" >&2
    else
        echo "scripts=true"
    fi
    ;;
since)
    if standalone_only; then scope false "no code changed from ${base:0:8} to $later"; else scope true "code changed from ${base:0:8} to $later"; fi
    ;;
*) echo "checks-scope: unknown event $event" >&2; exit 2 ;;
esac
