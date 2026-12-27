#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash). Blocks commands that destroy work: force-pushes and
# remote branch deletes, `git reset --hard`, `git clean -f`, `git branch -D`, `rm -rf` of the
# repository, and unlocking, exporting or reading a keychain password. GitHub's ruleset already refuses any push to main, so that isn't
# repeated here. Exit 2 with a reason on stderr blocks the call; exit 0 lets it through.

input=$(cat)
read_field() { # python expression over the hook input d
  printf '%s' "$input" | python3 -c "import json,sys
try: d=json.load(sys.stdin); print($1 or '')
except Exception: pass" 2>/dev/null
}
cmd=$(read_field 'd.get("tool_input", {}).get("command")')
cwd=$(read_field 'd.get("cwd")')
[ -z "$cmd" ] && exit 0

block() { echo "Blocked by .claude/hooks/git-guardrails.sh: $1. Ask the person you work with to do it if it's really needed." >&2; exit 2; }

[ -n "$cwd" ] && [ -d "$cwd" ] && cd "$cwd"
root=$(git rev-parse --show-toplevel 2>/dev/null || printf '%s' "${CLAUDE_PROJECT_DIR:-}")
# From a linked worktree, the main checkout is protected too.
common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
[[ $common == */.git ]] && main=${common%/.git} || main=""

# Read literal arguments without running substitutions or expanding globs.
# The existing separator pass can leave unmatched quotes in a fragment.
read_words() {
  words=()
  local word
  while IFS= read -r -d '' word; do
    words+=("$word")
  done < <(printf '%s' "$1" | python3 -c '
import shlex, sys
text = sys.stdin.read()
try:
    words = shlex.split(text)
except ValueError:
    words = text.split()
for word in words:
    sys.stdout.write(word + "\0")
' 2>/dev/null)
  (( ${#words[@]} )) || block "cannot read command arguments"
}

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
    read_words "$g"
    push_seen=false options=true skip=false
    for word in "${words[@]}"; do
      if ! $push_seen; then
        [[ $word == push ]] && push_seen=true
        continue
      fi
      if $skip; then skip=false; continue; fi
      if $options; then
        case "$word" in
          --) options=false; continue ;;
          -o|--push-option|--repo|--receive-pack|--exec) skip=true; continue ;;
        esac
      fi
      [[ $word == :?* ]] && block "this kind of push can overwrite or delete remote branches"
    done
  fi
  [[ $g =~ (^|[[:space:]])git[[:space:]]+reset([[:space:]].*)?[[:space:]]--hard([[:space:]]|$) ]] && block "git reset --hard discards work"
  [[ $g =~ (^|[[:space:]])git[[:space:]]+clean([[:space:]].*)?[[:space:]](-[a-zA-Z]*f[a-zA-Z]*|--force)([[:space:]]|$) ]] && block "git clean -f deletes untracked files"
  [[ $g =~ (^|[[:space:]])git[[:space:]]+branch([[:space:]].*)?[[:space:]](-D|-[a-zA-Z]*D[a-zA-Z]*|--delete[[:space:]].*--force|--force[[:space:]].*--delete)([[:space:]]|$) ]] && block "git branch -D force-deletes a branch"

  # Keychains hold people's own keys: agents never unlock, export or read them.
  # Only as the command itself (maybe by path or after sudo/env), not words in a message.
  sec='^((sudo|env)[[:space:]]+)?([^[:space:]]*/)?security[[:space:]]+'
  [[ $part =~ ${sec}(unlock-keychain|export|dump-keychain)([[:space:]]|$) ]] && block "only a person unlocks or exports a keychain"
  [[ $part =~ ${sec}find-[a-z]+-password([[:space:]].*)?[[:space:]]-[a-zA-Z]*[wg][a-zA-Z]*([[:space:]]|$) ]] && block "only a person reads a password from a keychain"

  # rm -rf (any flag order) aimed at the repo root or the main checkout, or a folder holding one.
  if [[ $part =~ (^|[[:space:]])rm[[:space:]] ]] && [[ $part =~ [[:space:]]-[a-zA-Z]*[rR] || $part =~ --recursive ]]; then
    for t in $part; do
      case "$t" in rm|-*) continue ;; esac
      t=${t%\"}; t=${t#\"}; t=${t%\'}; t=${t#\'}
      case "$t" in
        .|./|..|../|/|'~'|'~/'|'*'|'$CLAUDE_PROJECT_DIR'|'${CLAUDE_PROJECT_DIR}'|'$CLAUDE_PROJECT_DIR/')
          block "rm -rf of the repo root is not allowed" ;;
      esac
      t=${t/#\~/$HOME}; t=${t/#\$HOME/$HOME}; t=${t/#\$\{HOME\}/$HOME}
      resolved=$(cd "$t" 2>/dev/null && pwd -P)
      [ -n "$resolved" ] || continue
      for keep in "$root" "$main"; do
        [ -n "$keep" ] || continue
        keep=$(cd "$keep" 2>/dev/null && pwd -P) || continue
        [[ "$keep/" == "${resolved%/}/"* ]] && block "rm -rf of the repo root, or a folder holding it, is not allowed"
      done
    done
  fi
done < <(printf '%s\n' "$cmd" | sed -E 's/(&&|\|\||;|\|)/\n/g')

exit 0
