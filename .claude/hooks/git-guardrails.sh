#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash). Blocks destructive git and rm commands.
# Exit 2 with a reason on stderr blocks the call; exit 0 lets it through.

input=$(cat)
if command -v jq >/dev/null 2>&1; then
  cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)
  cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
else
  cmd=$(printf '%s' "$input" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("tool_input",{}).get("command",""))
except Exception: pass' 2>/dev/null)
  cwd=$(printf '%s' "$input" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("cwd",""))
except Exception: pass' 2>/dev/null)
fi
[ -z "$cmd" ] && exit 0

block() { echo "Blocked by .claude/hooks/git-guardrails.sh: $1. Ask Savi to do this himself if it's really needed." >&2; exit 2; }

# The checkout the command runs in. In a worktree session CLAUDE_PROJECT_DIR is still the
# main checkout (which sits on main), so go by the session's cwd from the hook input.
root=""
if [ -n "$cwd" ] && [ -d "$cwd" ]; then
  cd "$cwd" || exit 0
  root=$(git rev-parse --show-toplevel 2>/dev/null)
fi
[ -z "$root" ] && root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}"

# Check each sub-command separately (split on ; && || | and newlines).
while IFS= read -r part; do
  part=$(printf '%s' "$part" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
  [ -z "$part" ] && continue
  # Normalize "git -C path ..." / "git -c k=v ..." to "git ...".
  g=$(printf '%s' "$part" | sed -E 's/(^|[[:space:]])git([[:space:]]+-(C|c)[[:space:]]+[^[:space:]]+)+/\1git/g')

  if [[ $g =~ (^|[[:space:]])git[[:space:]]+push([[:space:]]|$) ]]; then
    [[ $g =~ [[:space:]](--force|--force-with-lease|--force-if-includes|-[a-zA-Z]*f[a-zA-Z]*)([[:space:]=]|$) ]] && block "force-push is not allowed"
    [[ $g =~ [[:space:]]\+[^[:space:]]+ ]] && block "force-push (+refspec) is not allowed"
    [[ $g =~ [[:space:]](--mirror|--all|--delete|-d)([[:space:]]|$) ]] && block "this kind of push can overwrite or delete remote branches"
    [[ $g =~ [[:space:]:]((refs/heads/)?(main|master))([[:space:]]|$) ]] && block "pushing to main is not allowed; open a PR"
    # Bare "git push" / "git push origin" while on main.
    if [[ $g =~ git[[:space:]]+push([[:space:]]+(-u|--set-upstream))?([[:space:]]+[^-[:space:]][^[:space:]]*)?[[:space:]]*$ ]]; then
      branch=$(git -C "${root:-.}" branch --show-current 2>/dev/null)
      [[ $branch == main || $branch == master ]] && block "you're on main, so this push would go to main; open a PR from a branch"
    fi
  fi
  [[ $g =~ (^|[[:space:]])git[[:space:]]+reset([[:space:]].*)?[[:space:]]--hard([[:space:]]|$) ]] && block "git reset --hard discards work"
  [[ $g =~ (^|[[:space:]])git[[:space:]]+clean([[:space:]].*)?[[:space:]](-[a-zA-Z]*f[a-zA-Z]*|--force)([[:space:]]|$) ]] && block "git clean -f deletes untracked files"
  [[ $g =~ (^|[[:space:]])git[[:space:]]+branch([[:space:]].*)?[[:space:]](-D|-[a-zA-Z]*D[a-zA-Z]*|--delete[[:space:]].*--force|--force[[:space:]].*--delete)([[:space:]]|$) ]] && block "git branch -D force-deletes a branch"

  # rm -rf (any flag order) aimed at the repo root.
  if [[ $part =~ (^|[[:space:]])rm[[:space:]] ]] && [[ $part =~ [[:space:]]-[a-zA-Z]*[rR] || $part =~ --recursive ]]; then
    for t in $part; do
      case "$t" in rm|-*) continue ;; esac
      t=${t%\"}; t=${t#\"}; t=${t%\'}; t=${t#\'}
      case "$t" in
        .|./|..|../|/|'~'|'~/'|'*'|'$CLAUDE_PROJECT_DIR'|'${CLAUDE_PROJECT_DIR}'|'$CLAUDE_PROJECT_DIR/'|"$HOME/morse"|"$HOME/morse/"|'~/morse'|'~/morse/')
          block "rm -rf of the repo root is not allowed" ;;
      esac
      if [ -n "$root" ]; then
        resolved=$(cd "$t" 2>/dev/null && pwd -P)
        rootp=$(cd "$root" 2>/dev/null && pwd -P)
        [ -n "$resolved" ] && [ "$resolved" = "$rootp" ] && block "rm -rf of the repo root is not allowed"
      fi
    done
  fi
done < <(printf '%s\n' "$cmd" | sed -E 's/(&&|\|\||;|\|)/\n/g')

exit 0
