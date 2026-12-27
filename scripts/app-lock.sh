#!/usr/bin/env bash
# app-lock.sh [--no-wait] <command...>
#
# Runs a command while holding a lock for the whole Mac, so two sessions (each in its own
# worktree) don't quit or drive each other's Morse. `just run`, `install`, `live-test`,
# `live-test-release` and `snapshots` go through it. A second one waits, saying which
# worktree holds the lock. `--no-wait` (anywhere in the arguments) fails at once instead.
#
# The lock is a folder, ~/Library/Caches/fyi.savi.morse/app.lock, with a note of who holds
# it. A holder that died without cleaning up (its process is gone) is taken over. The display
# stays awake while the command runs.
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
mkdir -p "$dir"
me="$(git rev-parse --show-toplevel 2>/dev/null || pwd): ${args[0]##*/}"

# Older checkouts put private command arguments in "holder". Never read it.
holder() { cat "$lock/holder.safe" 2>/dev/null || echo "unknown"; }
holder_alive() {
    local pid
    pid=$(cat "$lock/pid" 2>/dev/null) || return 0 # just made, note not written yet
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null
}

waited=-1
until mkdir "$lock" 2>/dev/null; do
    if ! holder_alive; then
        echo "app lock: taking over from a holder that's gone ($(holder))"
        rm -rf "$lock"
        continue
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
echo "$$" >"$lock/pid"
echo "$me" >"$lock/holder.safe"
trap 'rm -rf "$lock"' EXIT
trap 'exit 130' INT TERM
# Keeps the display and the Mac awake while the command drives Morse: an idle pause (live-test's
# --pause) mustn't let the screen saver or display sleep come between the keys and the app.
caffeinate -di -w $$ &

"${args[@]}"
