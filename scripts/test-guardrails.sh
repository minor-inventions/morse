#!/usr/bin/env bash
# Tests .claude/hooks/git-guardrails.sh: what it blocks, and that ordinary commands pass.
# Then .claude/hooks/lint-before-push.sh: a push with unformatted Swift is blocked, others pass.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
hook=$here/.claude/hooks/git-guardrails.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
repo=$(cd "$tmp" && pwd -P)
git -C "$repo" init -q
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m start
git -C "$repo" worktree add -q "$repo/wt" 2>/dev/null
cwd=$repo

fails=0 cases=0
expect() { # want (0 or 2), description, command
    local json
    json=$(python3 -c 'import json,sys; print(json.dumps({"cwd": sys.argv[1], "tool_input": {"command": sys.argv[2]}}))' "$cwd" "$3")
    printf '%s' "$json" | "$hook" 2>/dev/null
    local got=$?
    cases=$((cases + 1))
    [[ $got == "$1" ]] || { echo "guardrails: $2: expected exit $1, got $got"; fails=$((fails + 1)); }
}

expect 0 "a plain push" "git push -u origin HEAD"
expect 0 "rm -rf of a build folder" "rm -rf .build/check"
expect 2 "force-push" "git push --force"
expect 2 "force-push with -f" "git -C . push -f origin feature"
expect 2 "+refspec push" "git push origin +feature"
expect 2 "delete a remote branch" "git push origin --delete feature"
expect 2 "reset --hard" "git reset --hard origin/main"
expect 2 "clean -f" "git clean -fdx"
expect 2 "branch -D" "git branch -D feature"
expect 2 "rm -rf of the repo root" "rm -rf ."
expect 2 "rm -rf of the repo root by path" "rm -rf $repo"
expect 2 "unlock a keychain" "security unlock-keychain login.keychain-db"
expect 2 "read a keychain password" "security find-generic-password -s x -w"
expect 2 "unlock a keychain by path" "/usr/bin/security unlock-keychain x"
expect 2 "read a keychain password with -gw" "security find-generic-password -s x -gw"
expect 2 "print a keychain password with -g" "security find-internet-password -s x -g"
expect 0 "list keychains" "security list-keychains"
expect 0 "a commit message that mentions it" "git commit -m 'Block security unlock-keychain in the hook'"
cwd=$repo/wt
expect 2 "rm -rf of the main checkout from a worktree" "rm -rf $repo"
expect 0 "rm -rf of a build folder in a worktree" "rm -rf .build"
HOME=$(dirname "$repo") expect 2 "rm -rf of the main checkout by ~/" "rm -rf ~/$(basename "$repo")"
HOME=$repo expect 2 "rm -rf of the main checkout by HOME" 'rm -rf "$HOME/"'
expect 2 "rm -rf of a folder holding the checkout" "rm -rf $(dirname "$repo")"
expect 2 "rm -rf of the parent by .." 'rm -rf ../..'
expect 0 "rm -rf of a sibling folder" "rm -rf $repo/wt/.build/x"

# The lint hook, in a repo whose origin/main is its first commit.
hook=$here/.claude/hooks/lint-before-push.sh
lint=$repo/lint
git init -q "$lint"
cp "$here/.swift-format" "$lint/"
commit() { git -C "$lint" add -A && git -C "$lint" -c user.name=t -c user.email=t@example.invalid commit -q -m "$1"; }
commit start
git -C "$lint" update-ref refs/remotes/origin/main HEAD
cwd=$lint
mkdir -p "$lint/App" "$lint/docs"
printf 'notes\n' >"$lint/docs/a.md"
commit docs
expect 0 "a push with no Swift changes" "git push -u origin HEAD"
printf 'let x  =  1\n' >"$lint/Tools.swift"
commit "Swift outside the lint paths"
expect 0 "a push with Swift outside CI's lint paths" "git push"
printf 'let x = 1\n' >"$lint/App/Good.swift"
commit formatted
expect 0 "a push with formatted Swift" "git push"
expect 0 "a command that isn't a push" "git status"
printf 'let x  =  1\n' >"$lint/App/Bad.swift"
commit unformatted
expect 2 "a push with unformatted Swift" "git push -u origin HEAD"
expect 2 "a push after another command" "git fetch && git -C . push"
printf 'let x = 1\n' >"$lint/App/Bad.swift"
expect 2 "a fix that isn't committed yet" "git push"
commit fixed
expect 0 "a push after the fix is committed" "git push"
printf 'let x  =  1\n' >"$lint/App/Bad.swift"
commit "unformatted again"
stub=$repo/stub
mkdir -p "$stub"
printf '#!/bin/sh\nexit 1\n' >"$stub/swift"
chmod +x "$stub/swift"
PATH=$stub:$PATH expect 0 "a push when swift format isn't there" "git push"

((fails)) && exit 1
echo "guardrails: $cases cases pass"
