#!/usr/bin/env bash
# Puts the build in ~/.local, for this user only. It changes no shortcut and starts nothing.
#   install.sh                  after build.sh
#   install.sh --remove         takes it all out except your words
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
    systemctl --user disable --now morse-dictation 2>/dev/null || true
    if [[ -f $menu ]] && grep -qxF -- "$row" "$menu"; then
        text=$(grep -vxF -- "$row" "$menu")
        new_menu "$text"
    fi
    rm -rf "$unit" "$home" "$bin/morse" "$bin/omarchy-dictation-morse" "$bin/omarchy-install-dictation-morse" "$config/morse/shortcuts.lua"
    systemctl --user daemon-reload
    echo "Removed. Your words are still in $config/morse."
    exit
fi
[[ -x .build/out/morse && -x .build/out/cleaner/morse-cleaner && -f .build/out/lib/libtranscribe.so ]] || { echo "Run build.sh first." >&2; exit 1; }
mkdir -p "$home" "$bin" "$config/morse" "${unit%/*}"

# The speech model, checked every time: a half-finished download must not look installed.
model=$home/cohere-nano.gguf
sum=2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89
if ! echo "$sum  $model" | sha256sum --check --status 2>/dev/null; then
    echo "Downloading the speech model (530 MB)"
    curl --proto '=https' -fL --retry 2 -o "$model.part" \
        https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf/resolve/e964315c3683c5c767418452ccce0819f455ac11/cohere-transcribe-2.0-nano-Q8_0.gguf
    echo "$sum  $model.part" | sha256sum --check --quiet
    mv "$model.part" "$model"
fi

# OpenWhispr Text Edit 0.8B, downloaded separately under AGPL-3.0.
model=$home/openwhispr-small.gguf
sum=ff8c0e370a6be9cc4e0cc7937fe2cc14a3257a657d73e72c688e6de5248733a2
if [[ ${MORSE_CLEANUP:-} != off ]] && ! echo "$sum  $model" | sha256sum --check --status 2>/dev/null; then
    echo "Downloading OpenWhispr Text Edit 0.8B (529 MB, AGPL-3.0)"
    curl --proto '=https' --proto-redir '=https' -fL --retry 2 -o "$model.part" \
        https://huggingface.co/OpenWhispr/openwhispr-text-edit-0.8b-GGUF/resolve/10d3c105d746f24f3ea7e18b151fef77ef62a39b/openwhispr-text-edit-0.8b-v1-Q4_K_M.gguf
    echo "$sum  $model.part" | sha256sum --check --quiet
    mv "$model.part" "$model"
fi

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
install -m 644 desktop/morse-dictation.service "$unit"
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
