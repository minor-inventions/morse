#!/usr/bin/env bash
# Fails when Packages/MorseKit/Package.resolved changed since this branch left
# origin/main but nothing that decides the dependencies did (Packages/MorseKit/Package.swift,
# or the packages in project.yml, whose pins live in the same file). Builds used to rewrite
# it, and it showed up in unrelated PRs. Working-tree changes count.
set -euo pipefail

base_ref="origin/main"
if [[ "${1:-}" == "--base" ]]; then base_ref="$2"; fi
cd "$(git rev-parse --show-toplevel)"
resolved=Packages/MorseKit/Package.resolved

if ! git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    echo "package-resolved: no $base_ref to compare with, skipped (git fetch origin to check)."
    exit 0
fi
base=$(git merge-base "$base_ref" HEAD)

git diff --quiet "$base" -- "$resolved" && exit 0
git diff --quiet "$base" -- Packages/MorseKit/Package.swift project.yml || exit 0

echo "package-resolved: $resolved changed, but Package.swift and project.yml didn't."
echo "Dependencies didn't change, so it shouldn't either. Put it back:"
echo "  git checkout $base -- $resolved"
echo "(and commit that if the change was already committed)."
exit 1
