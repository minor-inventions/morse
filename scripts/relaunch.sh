#!/usr/bin/env bash
# relaunch.sh <Morse Dev.app> [NAME=VALUE...]: quit any running copy of that app (by its
# name, so a downloaded Morse is left to the app, which quits it on start), wait for it to
# go, then open this one with the given environment. Run it through app-lock.sh.
set -euo pipefail
app=${1%/}
shift
name=$(basename "$app" .app)
pkill -x "$name" || true
for _ in $(seq 1 50); do pgrep -x "$name" >/dev/null || break; sleep 0.1; done
env_args=()
for pair in "$@"; do env_args+=(--env "$pair"); done
open ${env_args[@]+"${env_args[@]}"} "$app"
