#!/usr/bin/env bash
# app-lock.sh [--no-wait] <command...>
#
# Runs a command while holding a lock for the whole Mac, so two sessions (each in its own
# worktree) don't quit or drive each other's Morse. `just run`, `install`, `live-test`,
# `live-test-release` and `snapshots` go through it. A second one waits, saying which
# worktree holds the lock. `--no-wait` (anywhere in the arguments) fails at once instead.
#
# Keep the kernel lock on a stable file. app.lock is the compatibility
# marker for older worktrees that still use mkdir.
set -uo pipefail

wait=1
args=()
for arg in "$@"; do
    if [[ "$arg" == "--no-wait" ]]; then wait=0; else args+=("$arg"); fi
done
if ((${#args[@]} == 0)); then
    echo "usage: app-lock.sh [--no-wait] <command...>" >&2
    exit 2
fi

dir="$HOME/Library/Caches/fyi.savi.morse"
lock="$dir/app.lock"
mkdir -p "$dir" || exit 1
me="$(git rev-parse --show-toplevel 2>/dev/null || pwd): ${args[0]##*/}"

# Older checkouts put private command arguments in "holder". Never read it.
holder() { cat "$lock/holder.safe" 2>/dev/null || echo "unknown"; }

waited=-1
while true; do
    exec 9>>"$dir/app.guard" || exit 1
    if python3 "$(dirname "$0")/app-lock-acquire.py" "$lock" "$$"; then
        break
    else
        status=$?
        exec 9>&-
        ((status == 75)) || exit "$status"
    fi
    if ((!wait)); then
        echo "app lock: Morse is in use by $(holder). Try again when it's done." >&2
        exit 75
    fi
    if ((waited < 0 || waited >= 30)); then
        echo "app lock: waiting for $(holder) to finish…"
        waited=0
    fi
    sleep 1
    waited=$((waited + 1))
done
echo "$me" >"$lock/holder.safe"
trap 'rm -f "$lock"; rm -rf "$dir/app.owner"' EXIT
trap 'exit 130' INT TERM
# Keeps the display and the Mac awake while the command drives Morse: an idle pause (live-test's
# --pause) mustn't let the screen saver or display sleep come between the keys and the app.
caffeinate -di -w $$ 9>&- &

"${args[@]}" 9>&-
