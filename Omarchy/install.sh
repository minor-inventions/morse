#!/usr/bin/env bash
# Puts the build in ~/.local, for this user only. It changes no shortcut and starts nothing.
#   install.sh                  after build.sh
#   install.sh --remove         takes it all out except your words
set -euo pipefail
cd "$(dirname "$0")"
home=$HOME/.local/share/morse bin=$HOME/.local/bin config=${XDG_CONFIG_HOME:-$HOME/.config}
unit=$config/systemd/user/morse-dictation.service
menu=$config/omarchy/extensions/omarchy-menu.jsonc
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
mkdir -p "$home/lib" "$home/parakeet-v3" "$bin" "$config/morse" "${unit%/*}"

# The speech model, checked every time: a half-finished download must not look installed.
model=https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/1b9656b62082e659d631466eedad15e7fa75b2e0
while read -r sum name; do
    file=$home/parakeet-v3/$name
    if ! echo "$sum  $file" | sha256sum --check --status 2>/dev/null; then
        echo "Downloading $name"
        curl --proto '=https' -fL --retry 2 -o "$file.part" "$model/$name"
        echo "$sum  $file.part" | sha256sum --check --quiet
        mv "$file.part" "$file"
    fi
done <<'SUMS'
75746d7d8c3c386eb12e4a853f97bc821c577f2635aba078777ed3466c5dfd2f encoder.int8.onnx
0222a86147299d4dee90edf95b6d13827edb42ad8b7c9cf0b2582f030937c0b5 decoder.int8.onnx
cbd02f3696e9944970111fb439d9c3fd365a80374565f13f2b9c7007d253fc98 joiner.int8.onnx
d58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d tokens.txt
SUMS

install -m 755 .build/out/morse "$home/"
install -m 755 .build/out/lib/*.so "$home/lib/"
install -m 644 ../Packages/MorseKit/Sources/MorseDictation/Resources/starter-{words,code-only}.txt "$home/"
install -m 755 desktop/morse desktop/omarchy-dictation-morse desktop/omarchy-install-dictation-morse "$bin/"
install -m 644 desktop/shortcuts.lua "$config/morse/"
install -m 644 desktop/morse-dictation.service "$unit"
systemctl --user daemon-reload

# Beside Superwhisper and Voxtype in Setup > Defaults > Dictation.
if [[ -f $menu ]] && ! grep -q '"setup.default.dictation.morse"' "$menu"; then
    text=$(ROW=$row awk '{ print } !done && /^\{[[:space:]]*$/ { print ENVIRON["ROW"]; done = 1 }' "$menu")
    new_menu "$text"
fi
echo "Installed. Choose it with: omarchy-install-dictation-morse"
grep -qs '"setup.default.dictation.morse"' "$menu" || echo "Setup > Defaults > Dictation won't list it: $menu has a layout this script leaves alone."
! systemctl --user is-active --quiet morse-dictation || echo "The old version is still running: systemctl --user restart morse-dictation"
