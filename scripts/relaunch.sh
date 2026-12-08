#!/usr/bin/env bash
# relaunch.sh <Morse.app> [NAME=VALUE...]: quit any running Morse, wait for it to go,
# then open this one with the given environment. Run it through app-lock.sh.
set -euo pipefail
app=$1
shift
pkill -x Morse || true
for _ in $(seq 1 50); do pgrep -x Morse >/dev/null || break; sleep 0.1; done
env_args=()
for pair in "$@"; do env_args+=(--env "$pair"); done
open ${env_args[@]+"${env_args[@]}"} "$app"
