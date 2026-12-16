#!/usr/bin/env bash
# What a Checks run has left to check. Prints `static=` and `code=` (true or false) and the
# `tree=` it checks, for $GITHUB_OUTPUT, and why on stderr. Used by
# .github/workflows/checks.yml; a skipped job counts as passed.
#
#   scripts/checks-scope.sh pull_request <base commit>
#   scripts/checks-scope.sh push                          (needs gh and GH_TOKEN)
#
# A pull request always runs static; tests and build skip when only docs changed since its
# base. Every pull request's run records the tree it checked (the `checked-tree-<tree>`
# artifact). A push to main skips all three when the pull request it merged passed static,
# tests and build on this exact tree, in a run of this repository's own checks: what an
# up-to-date pull request merges as one commit. Otherwise tests and build skip when only docs
# changed since the commit before, and the checks passed on that one. Anything else runs
# everything.
set -euo pipefail

event=$1 base=${2:-}
# Paths that never reach the app or its tests.
docs=(. ':(exclude)docs' ':(exclude).agents' ':(exclude).out-of-scope' ':(exclude,glob)**/*.md')

tree=$(git rev-parse "HEAD^{tree}")
scope() { printf 'static=%s\ncode=%s\ntree=%s\n' "$1" "$2" "$tree"; echo "checks: $3" >&2; exit 0; }

# Whether the commit exists and nothing but docs changed in the range.
docs_only() { # commit, range
    git cat-file -e "$1^{commit}" 2>/dev/null &&
        [[ -z $(git diff --name-only --no-renames "$2" -- "${docs[@]}") ]]
}

if [[ $event == pull_request ]]; then
    [[ -n $base ]] && docs_only "$base" "$base...HEAD" &&
        scope true false "only docs changed since the base, so tests and build skip"
    scope true true "the change touches code"
fi
[[ $event == push ]] || { echo "checks-scope: unknown event $event" >&2; exit 2; }

repo=${GITHUB_REPOSITORY:?}
sha=$(git rev-parse HEAD)

# The pull request this push merged into main, its runs at the head it merged (from its branch
# in this repository), and of those the one that checked this exact tree and passed static,
# tests and build. A run's own list of pull requests is empty once they merge, so the branch
# and commit name the pull request instead.
# Values reach jq through the environment, never pasted into a filter.
merged=$(REPO=$repo gh api "repos/$repo/commits/$sha/pulls" \
    --jq '.[] | select(.merged_at and .base.ref == "main" and .head.repo.full_name == env.REPO) |
          "\(.head.sha) \(.head.ref)"')
while read -r head branch; do
    [[ -n $head ]] || continue
    runs=$(REPO=$repo BRANCH=$branch gh api "repos/$repo/actions/workflows/checks.yml/runs?head_sha=$head&event=pull_request&status=success" \
        --jq '.workflow_runs[] | select(.head_repository.full_name == env.REPO and .head_branch == env.BRANCH) | .id')
    for id in $runs; do
        recorded=$(gh api "repos/$repo/actions/runs/$id/artifacts?name=checked-tree-$tree" \
            --jq '[.artifacts[] | select(.expired | not)] | length')
        ((recorded > 0)) || continue
        passed=$(gh api "repos/$repo/actions/runs/$id/jobs?filter=latest" --jq \
            '[.jobs[] | select((.name == "static" or .name == "tests" or .name == "build") and
                               .conclusion == "success")] | length')
        ((passed == 3)) && scope false false \
            "this tree ($tree) already passed static, tests and build in https://github.com/$repo/actions/runs/$id"
    done
done <<<"$merged"

parent=$(git rev-parse -q --verify HEAD^ || true)
if [[ -n $parent ]] && docs_only "$parent" "$parent..HEAD"; then
    green=$(gh api "repos/$repo/actions/workflows/checks.yml/runs?head_sha=$parent&event=push&status=success" --jq .total_count)
    ((green > 0)) && scope true false "only docs changed since ${parent:0:8}, whose checks passed, so tests and build skip"
fi
scope true true "no green run on this tree; checking everything"
