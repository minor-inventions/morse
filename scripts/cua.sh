#!/bin/bash
# The install and archive recipes prepare a worktree-local copy. The Xcode
# build phase is offline and never installs a helper outside the app.
set -euo pipefail

cd "$(dirname "$0")/.."
prepared="$PWD/.build/cua"
version=0.85.0
source_url="https://raw.githubusercontent.com/trycua/cua/202c54051f97dd5f1533a4377aa9bb3860662232"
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
    verify "$1/cua-driver" 8d10be7bad4b642519c8d62634386a4ab750ae4b24b4ff654769821d6222d61b
    codesign --verify --strict "$1/cua-driver"
    local signature
    signature=$(codesign -dv --verbose=4 "$1/cua-driver" 2>&1)
    if ! grep -x 'TeamIdentifier=YCK386LBJ7' <<<"$signature" >/dev/null; then
        echo "error: Unexpected Cua Driver developer signature." >&2
        exit 1
    fi
    verify "$resources/Cua-LICENSE.md" c0779290c1d4783169aa3dbfb55feb505e563ef8a004bbf55298ceffcfbda8d9
    verify "$resources/Cua-NOTICES.md" f40bbff2a1aad4076ae9c6900fb4f2f6c5d049ba218ef448b44c7907279dd334
}
case "$1" in
refresh)
    # A worktree kept across pin changes (the check host's) still holds the old driver,
    # which the build phase would refuse. Prepare it again, verified, before building.
    if [[ -e "$prepared/cua-driver" ]] && ! (check_bundle "$prepared") >/dev/null 2>&1; then
        echo "The prepared Cua Driver isn't the pinned $version; preparing it again."
        exec scripts/cua.sh prepare
    fi
    ;;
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
    verify "$temp/$archive" 24fc322ddaf3c195206c008cd1a5366e892be426beba7c09bed685345f1c0671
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
    # Only what differs is copied, so an unchanged build leaves a signed app's seal alone.
    put() { # mode, file, folder
        local target="$3/$(basename "$2")"
        if [[ -L "$target" ]] || ! cmp -s "$2" "$target" || [[ $(stat -f %Lp "$target") != "$1" ]]; then
            install -m "$1" "$2" "$3"
        fi
    }
    if [[ -f "$prepared/cua-driver" ]]; then
        check_bundle "$prepared"
        mkdir -p "$helper" "$resources"
        put 755 "$prepared/cua-driver" "$helper"
        put 644 "$prepared/Cua-LICENSE.md" "$resources"
        put 644 "$prepared/Cua-NOTICES.md" "$resources"
    else
        rm -f "$helper/cua-driver" "$resources/Cua-LICENSE.md" "$resources/Cua-NOTICES.md"
    fi
    # Xcode signs the app after this step only when its own inputs changed, so a driver
    # changed here, or a signing that failed, would leave an earlier build's seal broken and
    # macOS no longer knowing the app (its Keychain items and grants follow the signature).
    # A sealed app whose seal doesn't hold is signed again, as Xcode would. A clean build's
    # app has no seal yet, and code Xcode has just linked isn't signed yet: Xcode signs both
    # next (and codesign refuses an app holding unsigned code).
    app="$TARGET_BUILD_DIR/${WRAPPER_NAME:-}"
    linked() { # the app's executable or a dylib beside it is unsigned (not a stray .DS_Store)
        local file
        while IFS= read -r -d '' file; do
            codesign -d "$file" 2>/dev/null || return 0
        done < <(find "$app/Contents/MacOS" -type f \( -name '*.dylib' -o -name "${EXECUTABLE_NAME:-*.dylib}" \) \
            -print0 2>/dev/null)
        return 1
    }
    if [[ ${CODE_SIGNING_ALLOWED:-NO} == YES && -n ${EXPANDED_CODE_SIGN_IDENTITY:-} && -n ${WRAPPER_NAME:-} &&
        -f "$app/Contents/_CodeSignature/CodeResources" ]] && ! codesign --verify --strict "$app" 2>/dev/null &&
        ! linked; then
        codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none \
            --preserve-metadata=identifier,entitlements,requirements,flags,runtime "$app"
    fi
    ;;
*) exit 2 ;;
esac
