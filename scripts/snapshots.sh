#!/usr/bin/env bash
# snapshots.sh <Morse.app> <folder> [NAME=VALUE...]: relaunch a Debug Morse with
# MORSE_SNAPSHOTS=<folder>, wait until it logs "snapshots done", then quit it. Extra
# NAME=VALUE pairs (MORSE_SNAPSHOT_LISTEN=1, MORSE_SNAPSHOT_SWITCH=<model>) are passed on.
# App/Snapshots.swift says what gets captured. Run it through app-lock.sh.
set -euo pipefail
app=${1%/}
. "$(dirname "$0")/dev-app.sh"
require_dev_app "$app"
name="Morse Dev"
folder=$2
shift 2
mkdir -p "$folder"
folder=$(cd "$folder" && pwd -P)
# Exercise the Dev binary under this lock, without relaunching or quitting
# anyone's running copy. Only the embedded fake can run in this mode.
if [[ -n ${MORSE_SNAPSHOT_CLAUDE+x} ]]; then
    set -- "MORSE_SNAPSHOT_CLAUDE=$MORSE_SNAPSHOT_CLAUDE" "$@"
fi
if [[ "$*" == *MORSE_SNAPSHOT_CLAUDE=* ]]; then
    [[ $# == 1 && $1 == MORSE_SNAPSHOT_CLAUDE=1 ]] || exit 2
    scratch=$(mktemp -d /tmp/morse-claude.XXXXXXXX)
    trap 'rm -rf "$scratch"' EXIT
    env -i PATH=/usr/bin:/bin HOME="$scratch" CFFIXED_USER_HOME="$scratch" TMPDIR="$scratch" \
        MORSE_SNAPSHOTS="$folder" MORSE_SNAPSHOT_CLAUDE=1 "$app/Contents/MacOS/Morse Dev" \
        > "$folder/claude-code.txt"
    cat "$folder/claude-code.txt"
    exit 0
fi
# Inside the app lock, before relaunch.sh can replace a developer's running app.
if [[ " $* " == *" MORSE_HUNT=1 "* ]] && pgrep -x "$name" >/dev/null; then
    echo "hunt: Morse Dev is already running. Leaving it alone." >&2
    exit 75
fi
started=$(date '+%Y-%m-%d %H:%M:%S')
"$(dirname "$0")/relaunch.sh" "$app" "MORSE_SNAPSHOTS=$folder" "$@"
echo "snapshots: running into $folder"
for _ in $(seq 1 180); do
    sleep 1
    status=$(/usr/bin/log show --start "$started" --style compact \
        --predicate 'subsystem == "fyi.savi.morse" AND category == "snapshots"' 2>/dev/null |
        grep -E 'snapshots done|snapshot failed for ' || true)
    if [[ $status == *"snapshots done"* ]]; then
        pkill -x "$name" || true
        if grep -F 'snapshot failed for ' <<<"$status" >&2; then exit 1; fi
        echo "snapshots: $(find "$folder" -name '*.png' | wc -l | tr -d ' ') images in $folder. $name is quit; just run brings it back."
        exit 0
    fi
    if ! pgrep -x "$name" >/dev/null; then
        echo "snapshots: $name quit before it finished (something outside the app lock quit it?). Images so far are in $folder." >&2
        exit 1
    fi
done
pkill -x "$name" || true
echo "snapshots: no \"snapshots done\" after 3 minutes; $name quit. Images so far are in $folder." >&2
exit 1
