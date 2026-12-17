#!/bin/bash
# Work only on a throwaway bundle. This needs a previously prepared driver.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d "$PWD/.build/test-cua.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
export TARGET_BUILD_DIR="$scratch"
export CONTENTS_FOLDER_PATH=Fixture.app/Contents
export UNLOCALIZED_RESOURCES_FOLDER_PATH="$CONTENTS_FOLDER_PATH/Resources"
app="$scratch/Fixture.app"
helper="$app/Contents/Helpers/cua-driver"
notice="$app/Contents/Resources/Cua-NOTICES.md"

for configuration in Debug Release; do
    CONFIGURATION=$configuration scripts/cua.sh embed
    [[ -x "$helper" && -s "$notice" ]] || { echo "No driver in $configuration"; exit 1; }
    # Unchanged files are left alone, so a signed app's seal holds.
    before=$(stat -f %m%c "$helper" "$notice")
    sleep 1
    CONFIGURATION=$configuration scripts/cua.sh embed
    [[ $(stat -f %m%c "$helper" "$notice") == "$before" ]] || { echo "Unchanged files copied again"; exit 1; }
    scripts/cua.sh check "$app"
    printf '\n' >>"$notice"
    if scripts/cua.sh check "$app" 2>/dev/null; then echo "Changed notices accepted"; exit 1; fi
    CONFIGURATION=$configuration scripts/cua.sh embed
    printf '\0' >>"$helper"
    if scripts/cua.sh check "$app" 2>/dev/null; then echo "Changed code accepted"; exit 1; fi
    rm "$helper"
    ln -s "$PWD/.build/cua/cua-driver" "$helper"
    if scripts/cua.sh check "$app" 2>/dev/null; then echo "Symbolic link accepted"; exit 1; fi
    rm "$helper"
    echo "Verified $configuration Cua Driver and notices. Refused modified files and links."
done
