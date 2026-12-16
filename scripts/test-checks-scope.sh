#!/usr/bin/env bash
# Tests scripts/checks-scope.sh in a scratch repository: which changes skip the tests and build.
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
expect $'code=false\nexit=0' "docs only skips" pull_request "$base"
expect $'code=true\nexit=0' "the merge queue runs everything, even for docs" merge_group
expect $'code=false\nexit=0' "no code since a commit only docs followed" since "$base" HEAD
expect $'code=true\nexit=0' "an unknown base runs everything" pull_request 0000000000000000000000000000000000000000
expect $'code=true\nexit=0' "no base runs everything" pull_request
change Packages/MorseKit/README.txt
expect $'code=true\nexit=0' "a non-Markdown file outside docs runs everything" pull_request "$base"
expect $'code=false\nexit=0' "no code since the commit itself" since "$(git rev-parse HEAD)" HEAD
expect $'code=true\nexit=0' "code since a commit when code followed it" since "$base" HEAD
expect $'code=true\nexit=0' "a later commit git doesn't know counts as code" since "$base" no-such-ref
expect $'exit=2' "an unknown event fails" push

((fails)) && exit 1
echo "checks-scope: $cases cases pass"
