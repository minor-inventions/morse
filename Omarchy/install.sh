#!/usr/bin/env bash
# Puts the build in ~/.local, for this user only. It changes no shortcut and starts nothing.
#   install.sh                  after build.sh
#   install.sh --remove         preserves settings, vocabulary and saved history
set -euo pipefail
cd "$(dirname "$0")"
home=$HOME/.local/share/morse bin=$HOME/.local/bin config=${XDG_CONFIG_HOME:-$HOME/.config}
unit=$config/systemd/user/morse-dictation.service
menu=$config/omarchy/extensions/omarchy-menu.jsonc
# shellcheck disable=SC2016 # evaluated by the menu
row='  "setup.default.dictation.morse": {"icon":"󰍬","label":"Morse","checked":"[[ \"$(omarchy-default-dictation)\" == \"morse\" ]]","action":"omarchy-default-dictation morse"},'
# new_menu TEXT: rewrites the menu file, in place so a link stays a link, after keeping a copy.
new_menu() {
    [[ $1 != "$(cat "$menu")" ]] || return 0
    cp "$menu" "$menu.bak.$(date +%s)"
    printf '%s\n' "$1" >"$menu"
}
[[ $# -eq 0 || $* == --remove ]] || { echo "usage: install.sh [--remove]" >&2; exit 2; }
if [[ ${1:-} == --remove ]]; then
    if [[ $(omarchy-default-dictation 2>/dev/null) == morse ]]; then
        echo "Morse is your dictation app. Pick another in Setup > Defaults > Dictation first." >&2
        exit 1
    fi
    systemctl --user disable --now morse-dictation morse-calls 2>/dev/null || true
    if [[ -f $menu ]] && grep -qxF -- "$row" "$menu"; then
        text=$(grep -vxF -- "$row" "$menu")
        new_menu "$text"
    fi
    rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/applications/morse-"{settings,meetings}.desktop
    # State and app data can share a directory. A meeting must outlive the app.
    rm -rf "${home:?}"/{cleaner,lib}
    rm -f "$home"/{morse,morse-model,morse-command,morse-meaning,meetings.py,window.py,meeting_keys.py,starter-words.txt,starter-code-only.txt}
    rm -f "$home"/{cohere-nano,openwhispr-small,gemma,embeddinggemma-2}.gguf
    rmdir "$home" 2>/dev/null || true
    rm -f "$unit" "${unit%/*}/morse-calls.service" "$bin/morse" "$bin/omarchy-dictation-morse" "$bin/omarchy-install-dictation-morse" "$config/morse/shortcuts.lua"
    systemctl --user daemon-reload
    echo "Removed. Your settings, words and any saved history are still in $config/morse."
    exit
fi
[[ -x .build/out/morse && -x .build/out/cleaner/morse-cleaner && -x .build/out/cleaner/meaning &&
    -x .build/out/morse-command && -f .build/out/lib/libtranscribe.so ]] || { echo "Run build.sh first." >&2; exit 1; }
mkdir -p "$home" "$bin" "$config/morse" "${unit%/*}"

MORSE_HOME="$home" desktop/morse-model nano
if [[ ${MORSE_CLEANUP:-} != off ]]; then MORSE_HOME="$home" desktop/morse-model edit; fi
install -m 755 desktop/morse-model desktop/morse-meaning .build/out/morse-command "$home/"
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications
mkdir -p "$apps"
install -m 644 desktop/morse-{settings,meetings}.desktop "$apps/"
install -m 644 desktop/meetings.py desktop/window.py desktop/meeting_keys.py "$home/"

# Copied whole before the old ones go, so a failed copy leaves a working Morse.
rm -rf "$home/cleaner.new"
cp -r .build/out/cleaner "$home/cleaner.new"
rm -rf "$home/cleaner"
mv "$home/cleaner.new" "$home/cleaner"
rm -rf "$home/lib.new"
cp -r .build/out/lib "$home/lib.new"
rm -rf "${home:?}/lib"
mv "$home/lib.new" "$home/lib"
install -m 755 .build/out/morse "$home/"
install -m 644 ../Packages/MorseKit/Sources/MorseDictation/Resources/starter-{words,code-only}.txt "$home/"
install -m 755 desktop/morse desktop/omarchy-dictation-morse desktop/omarchy-install-dictation-morse "$bin/"
install -m 644 desktop/shortcuts.lua "$config/morse/"
install -m 644 desktop/morse-{dictation,calls}.service "${unit%/*}/"
# The models of earlier versions.
rm -rf "$home/parakeet-v3" "$home/parakeet-unified-en.gguf"
systemctl --user daemon-reload

# Beside Superwhisper and Voxtype in Setup > Defaults > Dictation.
if [[ -f $menu ]] && ! grep -q '"setup.default.dictation.morse"' "$menu"; then
    text=$(ROW=$row awk '{ print } !done && /^\{[[:space:]]*$/ { print ENVIRON["ROW"]; done = 1 }' "$menu")
    new_menu "$text"
fi
echo "Installed. Choose it with: omarchy-install-dictation-morse"
grep -qs '"setup.default.dictation.morse"' "$menu" || echo "Setup > Defaults > Dictation won't list it: $menu has a layout this script leaves alone."
! systemctl --user is-active --quiet morse-dictation || echo "The old version is still running: systemctl --user restart morse-dictation"
! systemctl --user is-active --quiet morse-calls || systemctl --user restart morse-calls
