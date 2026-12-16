#!/usr/bin/env bash
# Tests .claude/hooks/git-guardrails.sh: what it blocks, and that ordinary commands pass.
set -uo pipefail
hook="$(cd "$(dirname "$0")/.." && pwd)/.claude/hooks/git-guardrails.sh"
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
expect 2 "unlock a keychain" "security unlock-keychain morse-release.keychain-db"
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

((fails)) && exit 1
echo "guardrails: $cases cases pass"
