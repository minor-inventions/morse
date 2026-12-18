#!/usr/bin/env bash
# install-app.sh <Morse Dev.app>: replace only Dev, under app-lock.sh (ADR 0088).
set -euo pipefail
app=${1%/}
. "$(dirname "$0")/dev-app.sh"
require_dev_app "$app"
name="Morse Dev"
if [[ -e "/Applications/$name.app" || -L "/Applications/$name.app" ]]; then
    require_dev_app "/Applications/$name.app"
fi
pkill -x "$name" || true
for _ in $(seq 1 50); do pgrep -x "$name" >/dev/null || break; sleep 0.1; done
rm -rf "/Applications/$name.app"
cp -R "$app" /Applications/
open "/Applications/$name.app"
echo "install: $(shasum -a 256 "/Applications/$name.app/Contents/MacOS/$name" | cut -c1-12) in /Applications/$name.app on $(hostname -s), running"
