#!/usr/bin/env bash
# PreToolUse hook (matcher: Bash). Before `git push`, runs CI's `swift format lint --strict`
# on the Swift files this branch changed since it left origin/main (as committed, so what is
# pushed is what is linted), within CI's lint paths. Blocks the push if lint fails. Read-only:
# it never formats or commits. Skips quietly when nothing relevant changed or the tooling
# isn't there: only a lint failure blocks. Exit 2 with a reason on stderr blocks the call.

input=$(cat)
read_field() {
  printf '%s' "$input" | python3 -c "import json,sys
try: d=json.load(sys.stdin); print($1 or '')
except Exception: pass" 2>/dev/null
}
cmd=$(read_field 'd.get("tool_input", {}).get("command")')
cwd=$(read_field 'd.get("cwd")')
[ -z "$cmd" ] && exit 0

pushes=0
while IFS= read -r part; do
  g=$(printf '%s' "$part" | sed -E 's/(^|[[:space:]])git([[:space:]]+-(C|c)[[:space:]]+[^[:space:]]+)+/\1git/g')
  [[ $g =~ (^|[[:space:]])git[[:space:]]+push([[:space:]]|$) ]] && pushes=1
done < <(printf '%s\n' "$cmd" | sed -E 's/(&&|\|\||;|\|)/\n/g')
((pushes)) || exit 0

[ -n "$cwd" ] && [ -d "$cwd" ] && cd "$cwd"
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 0
base=$(git merge-base HEAD origin/main 2>/dev/null) || exit 0

files=()
while IFS= read -r f; do
  [[ $f == *.swift ]] && files+=("$f")
done < <(git diff --name-only --diff-filter=d "$base" HEAD -- \
  App Packages/MorseKit/Sources Packages/MorseKit/Tests Packages/MorseShared/Sources 2>/dev/null)
((${#files[@]})) || exit 0

swift format --version >/dev/null 2>&1 || exit 0

tmp=$(mktemp -d) || exit 0
trap 'rm -rf "$tmp"' EXIT
for f in "${files[@]}"; do
  mkdir -p "$tmp/$(dirname "$f")" && git show "HEAD:$f" >"$tmp/$f" 2>/dev/null || exit 0
done
[ -f .swift-format ] && cp .swift-format "$tmp/.swift-format"

out=$(cd "$tmp" && swift format lint --strict "${files[@]}" 2>&1)
status=$?
((status)) || exit 0
# A crash or usage error isn't a lint finding: only block when it names a file it checked.
bad=$(printf '%s\n' "$out" | grep -oE '^[^:]+\.swift:[0-9]+' | sed -E 's/:[0-9]+$//' | sort -u)
[ -z "$bad" ] && exit 0

{
  echo "Blocked by .claude/hooks/lint-before-push.sh: CI's swift format lint fails on this branch."
  echo "Run \`just format\`, commit, then push again. Files:"
  printf '%s\n' "$bad" | head -5 | sed 's/^/  /'
  n=$(printf '%s\n' "$bad" | wc -l | tr -d ' ')
  ((n > 5)) && echo "  … and $((n - 5)) more"
} >&2
exit 2
