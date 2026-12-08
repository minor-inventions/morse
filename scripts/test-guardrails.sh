#!/usr/bin/env bash
# Tests .claude/hooks/git-guardrails.sh against a throwaway repo with a worktree: a bare
# push is let through from a feature-branch worktree even when CLAUDE_PROJECT_DIR is a
# checkout on main (as in a desktop worktree session), and blocked on main.
set -uo pipefail

# Run from a git hook (pre-push → just check), GIT_DIR and friends point at the real repo.
# Clear them first, or the throwaway repo's commands below would act on the real one
# (an earlier version re-initialized it and set core.bare).
unset $(git rev-parse --local-env-vars)
hook="$(cd "$(dirname "$0")/.." && pwd)/.claude/hooks/git-guardrails.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git init -q -b main "$tmp/main"
git -C "$tmp/main" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$tmp/main" worktree add -q "$tmp/wt" -b feature
main=$(cd "$tmp/main" && pwd -P)
wt=$(cd "$tmp/wt" && pwd -P)

fails=0
expect() { # want (0 or 2), description, cwd, command, [CLAUDE_PROJECT_DIR]
    local want=$1 what=$2 cwd=$3 cmd=$4 project=${5:-}
    local json
    json=$(python3 -c 'import json,sys; print(json.dumps({"cwd": sys.argv[1], "tool_input": {"command": sys.argv[2]}}))' "$cwd" "$cmd")
    (cd / && printf '%s' "$json" | CLAUDE_PROJECT_DIR="$project" "$hook" 2>/dev/null)
    local got=$?
    if [[ $got != "$want" ]]; then
        echo "guardrails: $what: expected exit $want, got $got"
        fails=$((fails + 1))
    fi
}

expect 0 "bare push from a feature worktree, project dir on main" "$wt" "git push" "$main"
expect 0 "push -u origin from a feature worktree" "$wt" "git push -u origin HEAD" "$main"
expect 0 "a heredoc mentioning git push, in a worktree" "$wt" $'cat <<X\ngit push\nX' "$main"
expect 2 "bare push on main" "$main" "git push" "$main"
expect 2 "bare push on main, no project dir" "$main" "git push origin"
expect 2 "push to main by name, from a worktree" "$wt" "git push origin main" "$main"
expect 2 "force-push from a worktree" "$wt" "git push --force" "$main"
expect 2 "rm -rf of the worktree root" "$wt" "rm -rf ." "$main"
expect 0 "no cwd in the input falls back to the project dir" "" "git push" "$wt"

if ((fails)); then exit 1; fi
echo "guardrails: 9 cases pass"
