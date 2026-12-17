#!/usr/bin/env bash
# install-app.sh <Morse Dev.app>: quit that app, put this copy in /Applications in its place,
# and open it. The app's own name decides which: a build made here is "Morse Dev", so a
# downloaded Morse.app beside it stays installed (opening one quits the other, ADR 0088).
# Run it through app-lock.sh. `just install` runs it on each Mac it installs on.
set -euo pipefail
app=${1%/}
name=$(basename "$app" .app)
pkill -x "$name" || true
for _ in $(seq 1 50); do pgrep -x "$name" >/dev/null || break; sleep 0.1; done
rm -rf "/Applications/$name.app"
cp -R "$app" /Applications/
open "/Applications/$name.app"
echo "install: $(shasum -a 256 "/Applications/$name.app/Contents/MacOS/$name" | cut -c1-12) in /Applications/$name.app on $(hostname -s), running"
