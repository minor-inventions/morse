#!/usr/bin/env bash
# relaunch.sh <Morse Dev.app> [NAME=VALUE...]: restart only Dev, under app-lock.sh.
set -euo pipefail
app=${1%/}
shift
. "$(dirname "$0")/dev-app.sh"
require_dev_app "$app"
name="Morse Dev"
pkill -x "$name" || true
for _ in $(seq 1 100); do pgrep -x "$name" >/dev/null || break; sleep 0.1; done
# LaunchServices learns the old copy died 8–70 ms after it's gone (measured on the MacBook
# Pro). Until then `open` sends the dead copy a reopen event and fails with -600, so wait for
# LaunchServices to stop listing the app, up to 1 s.
for _ in $(seq 1 20); do
    [[ -z $(lsappinfo find bundleid=fyi.savi.morse.dev 2>/dev/null) ]] && break
    sleep 0.05
done
env_args=()
for pair in "$@"; do
    case "$pair" in MORSE_SNAPSHOTS=*|MORSE_SNAPSHOT_FILM=*|MORSE_PILL_STAGE=1) env_args=(-g); break ;; esac
done
for pair in "$@"; do env_args+=(--env "$pair"); done
# If it still raced (-600, procNotFound), try again; any other error isn't.
for attempt in 1 2 3; do
    if err=$(open ${env_args[@]+"${env_args[@]}"} "$app" 2>&1); then exit 0; fi
    [[ $err == *"-600"* && $attempt -lt 3 ]] || break
    sleep 0.5
done
echo "$err" >&2
exit 1
