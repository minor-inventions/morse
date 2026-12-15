#!/bin/bash
# The install and archive recipes prepare a worktree-local copy. The Xcode
# build phase is offline and never installs a helper outside the app.
set -euo pipefail

cd "$(dirname "$0")/.."
prepared="$PWD/.build/cua"
version=0.76.1
source_url="https://raw.githubusercontent.com/trycua/cua/cb8721be2e9e8a5cf2601e9148633ebee0b9b7c6"
archive="cua-driver-rs-$version-darwin-universal-binary.tar.gz"
url="https://github.com/trycua/cua/releases/download/cua-driver-rs-v$version/$archive"

verify() {
    if [[ ! -f "$1" || -L "$1" ]] || ! printf "%s  %s\n" "$2" "$1" | shasum -a 256 --check --status; then
        echo "error: Unexpected checksum for $1. Run just prepare-cua." >&2
        exit 1
    fi
}
check_bundle() {
    local resources=${2:-$1}
    [[ ! -L "$1" && ! -L "$resources" && -x "$1/cua-driver" ]] || exit 1
    verify "$1/cua-driver" 686d33f68150143b64b41e360bf0651a38d242540a7f9d51740743600aa34832
    codesign --verify --strict "$1/cua-driver"
    local signature
    signature=$(codesign -dv --verbose=4 "$1/cua-driver" 2>&1)
    if ! grep -x 'TeamIdentifier=YCK386LBJ7' <<<"$signature" >/dev/null; then
        echo "error: Unexpected Cua Driver developer signature." >&2
        exit 1
    fi
    verify "$resources/Cua-LICENSE.md" c0779290c1d4783169aa3dbfb55feb505e563ef8a004bbf55298ceffcfbda8d9
    verify "$resources/Cua-NOTICES.md" 86c61ad1c9e8067994e6df89e50497dd70b83e8a82fd6d43b2e197814f4bd6fc
}
case "$1" in
ensure)
    if [[ ! -e "$prepared/cua-driver" ]]; then exec scripts/cua.sh prepare; fi
    check_bundle "$prepared"
    ;;
check)
    check_bundle "$2/Contents/Helpers" "$2/Contents/Resources"
    ;;
prepare)
    mkdir -p .build
    temp=$(mktemp -d "$PWD/.build/prepare-cua.XXXXXXXX")
    trap 'rm -rf "$temp"' EXIT
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$url" -o "$temp/$archive"
    verify "$temp/$archive" 1417a2bd4a42f87506a17176ae18420916cdf8b857154b44bd260472b19f6a09
    tar -xzf "$temp/$archive" -C "$temp" cua-driver
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$source_url/LICENSE.md" -o "$temp/Cua-LICENSE.md"
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$source_url/libs/cua-driver/rust/THIRD_PARTY_NOTICES.md" -o "$temp/Cua-NOTICES.md"
    check_bundle "$temp"
    mkdir -p "$prepared"
    install -m 644 "$temp/"Cua-*.md "$prepared"
    install -m 755 "$temp/cua-driver" "$prepared"
    echo "Verified Cua Driver $version for this worktree."
    ;;
embed)
    helper="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers"
    resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
    if [[ -f "$prepared/cua-driver" ]]; then
        check_bundle "$prepared"
        mkdir -p "$helper" "$resources"
        install -m 755 "$prepared/cua-driver" "$helper"
        install -m 644 "$prepared/Cua-LICENSE.md" "$prepared/Cua-NOTICES.md" "$resources"
    else
        rm -f "$helper/cua-driver" "$resources/Cua-LICENSE.md" "$resources/Cua-NOTICES.md"
    fi
    ;;
*) exit 2 ;;
esac
