#!/usr/bin/env bash
# What's using disk space for Morse on this Mac, and what is safe to remove. Read only.
#
# Lists free space, the build caches outside the repo, then every worktree with:
#   build   size of its build output (.build, Packages/MorseKit/.build, research .build)
#   dirty   files git sees as changed or new (never remove those)
#   loose   commits no branch, tag or remote holds (removing the worktree orphans them)
#   age     days since anything in it changed
# and a verdict per worktree. Nothing here deletes; the reclaim-disk skill does that, one
# path at a time, after the user says yes.
#
# Usage: scripts/reclaim-scan.sh [--fast]   (--fast skips sizes)
set -uo pipefail

fast=0
[ "${1:-}" = "--fast" ] && fast=1

size() { # kilobytes of a path, or empty
  [ -e "$1" ] || return 0
  [ "$fast" = 1 ] && return 0
  du -sk "$1" 2>/dev/null | awk '{print $1}'
}
human() { awk -v k="${1:-0}" 'BEGIN{ if (k>=1048576) printf "%.1fG", k/1048576; else if (k>=1024) printf "%.0fM", k/1024; else printf "%dK", k }'; }

root=$(git rev-parse --path-format=absolute --git-common-dir | xargs dirname)
here=$(git rev-parse --show-toplevel)

echo "== Free"
df -h / | tail -1 | awk '{print "  " $4 " free of " $2}'
echo

echo "== Caches outside the repo (rebuilt on demand)"
for p in "$HOME/Library/Developer/Xcode/DerivedData" "$HOME/Library/Caches/org.swift.swiftpm" \
         "$HOME/Library/Developer/CoreSimulator/Caches"; do
  [ -e "$p" ] || continue
  printf '  %-7s %s\n' "$(human "$(size "$p")")" "${p/#$HOME/~}"
done
echo

echo "== Worktrees (newest change last)"
git -C "$root" worktree list --porcelain | awk '/^worktree /{print $2}' | while read -r wt; do
  name=${wt/#$HOME/~}
  if [ ! -d "$wt" ]; then echo "  gone    $name  (git worktree prune)"; continue; fi
  build=0
  for b in .build Packages/MorseKit/.build Tools/speech-bench/.build research/turn-taking/.build; do
    k=$(size "$wt/$b"); build=$((build + ${k:-0}))
  done
  dirty=$(git --no-optional-locks -C "$wt" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  loose=$(git -C "$wt" rev-list --count HEAD --not --branches --tags --remotes 2>/dev/null || echo "?")
  branch=$(git -C "$wt" symbolic-ref --short -q HEAD || echo detached)
  newest=$(find "$wt" -maxdepth 3 -not -path '*/.build*' -newermt '-3650 days' -type f -print0 2>/dev/null \
    | xargs -0 stat -f %m 2>/dev/null | sort -n | tail -1)
  age=$(( ( $(date +%s) - ${newest:-0} ) / 86400 ))
  if [ "$wt" = "$root" ]; then verdict="keep: main checkout"
  elif [ "$wt" = "$here" ]; then verdict="keep: this session"
  elif [ "$dirty" != 0 ]; then verdict="keep: uncommitted work"
  elif [ "$loose" != 0 ]; then verdict="keep: $loose commit(s) only here; branch them first"
  else verdict="removable: everything is on a branch or remote"
  fi
  printf '%s\t  %-7s dirty=%-3s loose=%-2s %3sd  %s [%s]  %s\n' "${newest:-0}" "$(human $build)" "$dirty" "$loose" "$age" "$name" "$branch" "$verdict"
done | sort -n | cut -f2-
echo
echo "Ask before removing anything a live Claude session is working in (list_sessions shows their folders)."
