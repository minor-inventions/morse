#!/usr/bin/env bash
# Tests scripts/checks-scope.sh in a scratch repository: which changes skip the tests and build,
# and which skip the scripts' own tests.
set -uo pipefail
script="$(cd "$(dirname "$0")" && pwd)/checks-scope.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
git() { command git -C "$repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
change() { # path, then commit it
    mkdir -p "$repo/$(dirname "$1")" && echo "$RANDOM" >> "$repo/$1"
    git add -A && git commit -q -m "$1"
}
git init -q && change App/Main.swift
base=$(git rev-parse HEAD)

fails=0 cases=0
expect() { # want, description, args...
    local want=$1 why=$2 got
    shift 2
    got=$(cd "$repo" && "$script" "$@" 2>/dev/null; echo "exit=$?")
    cases=$((cases + 1))
    [[ $got == "$want" ]] || { echo "checks-scope: $why: expected ${want//$'\n'/ }, got ${got//$'\n'/ }"; fails=$((fails + 1)); }
}

change docs/guide.md && change README.md && change .agents/notes.md && change .out-of-scope/idea.md
docs=$(git rev-parse HEAD)
expect $'code=false\nscripts=false\nexit=0' "docs only skips" pull_request "$base"
expect $'code=true\nscripts=true\nexit=0' "the merge queue runs everything, even for docs" merge_group
expect $'code=false\nexit=0' "no code since a commit only docs followed" since "$base" HEAD
expect $'code=true\nscripts=true\nexit=0' "an unknown base runs everything" pull_request 0000000000000000000000000000000000000000
expect $'code=true\nscripts=true\nexit=0' "no base runs everything" pull_request
change Packages/MorseKit/README.txt && change App/Other.swift && change Packages/MorseKit/Package.swift
expect $'code=true\nscripts=false\nexit=0' "the app and its packages run tests and build, not the scripts' tests" pull_request "$base"
expect $'code=false\nexit=0' "no code since the commit itself" since "$(git rev-parse HEAD)" HEAD
expect $'code=true\nexit=0' "code since a commit when code followed it" since "$base" HEAD
expect $'code=true\nexit=0' "a later commit git doesn't know counts as code" since "$base" no-such-ref
(cd "$repo" && command git checkout -q "$docs")
change iPhone/Sources/Phone.swift && change research/experiment.py && change Tools/bench.swift && change Omarchy/app/main.blood
expect $'code=false\nscripts=false\nexit=0' "standalone paths" pull_request "$docs"
expect $'code=false\nexit=0' "standalone paths need no warming" since "$docs" HEAD
change scripts/live-test/main.swift && change scripts/release.sh && change .github/workflows/beta.yml
expect $'code=false\nscripts=true\nexit=0' "live and release tools retain script tests" pull_request "$docs"
change Packages/MorseShared/Sources/New.swift
expect $'code=true\nscripts=true\nexit=0' "shared code mixed with tooling runs everything" pull_request "$docs"
for path in scripts/cua.sh scripts/ci-setup.sh .claude/hooks/git-guardrails.sh project.yml justfile .github/workflows/checks.yml; do
    (cd "$repo" && command git checkout -q "$docs")
    change "$path"
    expect $'code=true\nscripts=true\nexit=0' "$path runs the scripts' tests" pull_request "$base"
done
(cd "$repo" && command git checkout -q "$docs")
change evals/synthetic.json
expect $'code=true\nscripts=true\nexit=0' "tests read evaluation fixtures" pull_request "$docs"
expect $'exit=2' "an unknown event fails" push
((fails)) && exit 1
echo "checks-scope: $cases cases pass"
