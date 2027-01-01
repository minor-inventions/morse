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
for f in bin/morse lib/morse/morse lib/morse/cleaner/morse-cleaner lib/morse/morse-model lib/morse/morse-command; do test -x "usr/$f"; done
for s in dictation calls; do grep -q '^ExecStart=/usr/lib/morse/morse ' usr/lib/systemd/user/morse-$s.service; done
test -f usr/lib/morse/meetings.py
test -z "$(find usr -name '*.gguf' -print -quit)"
for page in settings meetings; do
    MORSE_SETTINGS_PREVIEW="$root/settings" MORSE_MEETINGS_PREVIEW="$root/meetings" usr/bin/morse "$page"
    test -s "$page/0.png"
done
unset MORSE_MEETINGS
mkdir -p "$XDG_STATE_HOME/morse/meetings"
echo '{"call":"[18:42.0] Absorb the Stripe fee.","mic":""}' >"$XDG_STATE_HOME/morse/meetings/2026-12-16 14.00.00-ab12cd34.json"
usr/bin/morse search stripe fees | grep -q '18:42  Them: Absorb the Stripe fee.'
echo '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | usr/bin/morse mcp | grep -q search_meetings
echo 'Package launchers passed'
