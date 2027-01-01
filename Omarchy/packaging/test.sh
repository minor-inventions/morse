#!/usr/bin/env bash
# Test the actual package with a private home, without a desktop session or models.
set -euo pipefail
file=$(realpath "$1")
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
bsdtar -xf "$file" -C "$root"
grep -q '^pkgname = morse$' "$root/.PKGINFO"
cd "$root"
export HOME=$root/home XDG_CONFIG_HOME=$root/home/config XDG_STATE_HOME=$root/home/state
mkdir -p "$HOME/.local/share/morse" "$root/settings" "$root/meetings"
mkdir -p "$HOME/.local/state/omarchy/current/theme"
touch "$HOME/.local/state/omarchy/current/theme/colors.toml"
for f in bin/morse lib/morse/morse lib/morse/cleaner/morse-cleaner lib/morse/morse-model; do test -x "usr/$f"; done
test -f usr/lib/systemd/user/morse-dictation.service
test -f usr/lib/morse/meetings.py
test -z "$(find usr -name '*.gguf' -print -quit)"
for page in settings meetings; do
    MORSE_SETTINGS_PREVIEW="$root/settings" MORSE_MEETINGS_PREVIEW="$root/meetings" usr/bin/morse "$page"
    test -s "$page/0.png"
done
echo 'Package launchers passed'
