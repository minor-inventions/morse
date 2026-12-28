#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash). Blocks commands that destroy work: force-pushes and
# remote branch deletes, `git reset --hard`, `git clean -f`, `git branch -D`, `rm -rf` of the
# repository, and unlocking, exporting or reading a keychain password. GitHub's ruleset already refuses any push to main, so that isn't
# repeated here. Exit 2 with a reason on stderr blocks the call; exit 0 lets it through.

block() { echo "Blocked by .claude/hooks/git-guardrails.sh: $1. Ask the person you work with to do it if it's really needed." >&2; exit 2; }

# The first line is the directory. The final marker preserves trailing newlines
# in the command and lets us reject an interpreter that produced no output.
invalid_input() { block "cannot read Bash hook input"; }
fields=$(python3 -c '
import json, sys
data = json.load(sys.stdin)
cwd = data.get("cwd", "")
command = data["tool_input"]["command"]
if not isinstance(cwd, str) or not isinstance(command, str):
    sys.exit(1)
if "\n" in cwd or "\0" in cwd or "\0" in command:
    sys.exit(1)
sys.stdout.write(cwd + "\n" + command + ".")
' 2>/dev/null) || invalid_input
[[ $fields == *$'\n'*. ]] || invalid_input
cwd=${fields%%$'\n'*}
cmd=${fields#*$'\n'}
cmd=${cmd%.}
[ -z "$cmd" ] && exit 0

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
    [[ $g =~ [[:space:]](--force|--force-with-lease|--force-if-includes|-[a-zA-Z]*f[a-zA-Z]*)([[:space:]=]|$) ]] && block "force-push is not allowed. Inspect the divergence and push a new branch if needed"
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
  [[ $g =~ (^|[[:space:]])git[[:space:]]+reset([[:space:]].*)?[[:space:]]--hard([[:space:]]|$) ]] && block "git reset --hard discards work. To advance a clean branch, fetch and use git merge --ff-only"
  [[ $g =~ (^|[[:space:]])git[[:space:]]+clean([[:space:]].*)?[[:space:]](-[a-zA-Z]*f[a-zA-Z]*|--force)([[:space:]]|$) ]] && block "git clean -f deletes untracked files"
  if [[ $g =~ (^|[[:space:]])git[[:space:]]+branch([[:space:]]|$) ]]; then
    read_words "$g"
    branch_seen=false delete=false force=false
    for word in "${words[@]}"; do
      if ! $branch_seen; then
        [[ $word == branch ]] && branch_seen=true
        continue
      fi
      case "$word" in
        --) break ;;
        --delete) delete=true ;;
        --no-delete) delete=false ;;
        --force) force=true ;;
        --no-force) force=false ;;
        -[a-zA-Z]*)
          [[ $word == *[dD]* ]] && delete=true
          [[ $word == *[fD]* ]] && force=true ;;
      esac
    done
    if $delete && $force; then block "git branch -D force-deletes a branch. Use git branch -d and leave it in place if Git refuses"; fi
  fi

  # Keychains hold people's own keys: agents never unlock, export or read them.
  # Only as the command itself (maybe by path or after sudo/env), not words in a message.
  sec='^((sudo|env)[[:space:]]+)?([^[:space:]]*/)?security[[:space:]]+'
  [[ $part =~ ${sec}(unlock-keychain|export|dump-keychain)([[:space:]]|$) ]] && block "only a person unlocks or exports a keychain"
  [[ $part =~ ${sec}find-[a-z]+-password([[:space:]].*)?[[:space:]]-[a-zA-Z]*[wg][a-zA-Z]*([[:space:]]|$) ]] && block "only a person reads a password from a keychain"

  # rm -rf (any flag order) aimed at the repo root or the main checkout, or a folder holding one.
  if [[ $part =~ (^|[[:space:]])rm[[:space:]] ]] && [[ $part =~ [[:space:]]-[a-zA-Z]*[rR] || $part =~ --recursive ]]; then
    read_words "$part"
    for t in "${words[@]}"; do
      case "$t" in rm|-*) continue ;; esac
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
