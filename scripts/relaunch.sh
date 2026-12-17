#!/usr/bin/env bash
# relaunch.sh <Morse Dev.app> [NAME=VALUE...]: quit any running copy of that app (by its
# name, so a downloaded Morse is left to the app, which quits it on start), wait for it to
# go, then open this one with the given environment. Run it through app-lock.sh.
set -euo pipefail
app=${1%/}
shift
name=$(basename "$app" .app)
pkill -x "$name" || true
for _ in $(seq 1 100); do pgrep -x "$name" >/dev/null || break; sleep 0.1; done
env_args=()
for pair in "$@"; do env_args+=(--env "$pair"); done
# LaunchServices can still count the old copy as running a moment after it has gone, and
# then `open` fails with -600 (procNotFound). That one is tried again; any other error isn't.
for attempt in 1 2 3; do
    if err=$(open ${env_args[@]+"${env_args[@]}"} "$app" 2>&1); then exit 0; fi
    [[ $err == *"-600"* && $attempt -lt 3 ]] || break
    sleep 0.5
done
echo "$err" >&2
exit 1
