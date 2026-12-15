#!/usr/bin/env bash
# install-app.sh <Morse.app>: quit Morse, put this copy in /Applications in its place, and
# open it. Run it through app-lock.sh. `just install` runs it on each Mac it installs on.
set -euo pipefail
app=$1
pkill -x Morse || true
for _ in $(seq 1 50); do pgrep -x Morse >/dev/null || break; sleep 0.1; done
rm -rf /Applications/Morse.app
cp -R "$app" /Applications/
open /Applications/Morse.app
echo "install: $(shasum -a 256 /Applications/Morse.app/Contents/MacOS/Morse | cut -c1-12) in /Applications on $(hostname -s), running"
