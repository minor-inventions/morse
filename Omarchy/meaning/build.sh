#!/usr/bin/env bash
# Built by scripts/build-cleaner.sh against the same verified llama.cpp headers and libraries.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
dest=$1
vendor=$2
scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT
# shellcheck source=scripts/blood.sh
. "$root/scripts/blood.sh"
find_blood
work=$(mktemp -d)
scratch+=("$work")
cd "$work"
mkdir meaning
cp "$root"/Omarchy/meaning/*.{blood,c} "$root"/Command/{library,answer}.blood meaning/
# The panel and the worker read the same library and opt-out file.
sed 's/^namespace morse_omarchy$/namespace morse_command/' "$root/Omarchy/app/search_state.blood" >meaning/search_state.blood
cp -r "$vendor" meaning/vendor
cp -r "$root/Core" morse
sed -i '/toolchain:/d' morse/package.blood
echo "Workspace { members: [\"meaning\", \"morse\"], toolchain: \"$version\" }" >workspace.blood
"$blood" build morse_command.main -o "$work/worker"
install -m755 "$work/worker" "$dest/meaning"
install -m755 "$root/Omarchy/desktop/morse-meaning" "$dest/../morse-meaning"
