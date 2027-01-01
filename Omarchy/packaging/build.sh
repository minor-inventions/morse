#!/usr/bin/env bash
# Run after Omarchy/build.sh. Use a private makepkg work directory.
set -euo pipefail
cd "$(dirname "$0")/../.."
export MORSE_SOURCE=$PWD
[[ $1 =~ ^([0-9]+\.[0-9]+\.[0-9]+)-beta\.([1-9][0-9]*)$ ]] || exit 2
export MORSE_PKGVER="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
pkg="morse-$MORSE_PKGVER-1-x86_64.pkg.tar.zst"
dir=$PWD/Omarchy/.build/packages
mkdir -p "$dir"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cp Omarchy/packaging/PKGBUILD "$temp/"
(cd "$temp" && PKGDEST="$temp" PKGEXT=.pkg.tar.zst makepkg --nodeps --noconfirm --nosign)
Omarchy/packaging/test.sh "$temp/$pkg"
(cd "$temp" && repo-add -q morse.db.tar.gz "$pkg")
mv "$temp/$pkg" "$dir/"
mv "$temp/morse.db.tar.gz" "$dir/morse.db"
