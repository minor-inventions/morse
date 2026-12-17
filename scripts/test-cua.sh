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
    # Unchanged files are left alone, so a signed app's seal holds; a lost mode is put back.
    license="$app/Contents/Resources/Cua-LICENSE.md"
    before=$(stat -f %m%c "$helper" "$notice" "$license")
    sleep 1
    CONFIGURATION=$configuration scripts/cua.sh embed
    [[ $(stat -f %m%c "$helper" "$notice" "$license") == "$before" ]] || { echo "Unchanged files copied again"; exit 1; }
    chmod 644 "$helper"
    CONFIGURATION=$configuration scripts/cua.sh embed
    [[ -x "$helper" ]] || { echo "A helper that lost its mode was left so"; exit 1; }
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

# A signed app (ad hoc here) whose driver changes, or whose seal is already broken, is signed
# again by the embed step, so its seal verifies.
mkdir -p "$app/Contents/MacOS"
cp /usr/bin/true "$app/Contents/MacOS/Fixture"
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleExecutable</key><string>Fixture</string><key>CFBundleIdentifier</key><string>fyi.savi.morse.fixture</string></dict></plist>\n' >"$app/Contents/Info.plist"
export CODE_SIGNING_ALLOWED=YES EXPANDED_CODE_SIGN_IDENTITY=- WRAPPER_NAME=Fixture.app
scripts/cua.sh embed
codesign --force --sign - "$app"
cdhash() { codesign -dvvv "$app" 2>&1 | grep '^CDHash='; }
signed=$(cdhash)
scripts/cua.sh embed
[[ $(cdhash) == "$signed" ]] || { echo "Signed again with nothing changed"; exit 1; }
rm "$notice"
scripts/cua.sh embed
codesign --verify --deep --strict "$app" || { echo "Changed driver left the seal broken"; exit 1; }
mv .build/cua "$scratch/cua-aside"
trap 'mv "$scratch/cua-aside" .build/cua; rm -rf "$scratch"' EXIT
scripts/cua.sh embed
[[ ! -e "$helper" ]] || { echo "Driver left in after it was taken away"; exit 1; }
codesign --verify --deep --strict "$app" || { echo "Removed driver left the seal broken"; exit 1; }
mv "$scratch/cua-aside" .build/cua
trap 'rm -rf "$scratch"' EXIT
scripts/cua.sh embed
printf '\n' >>"$app/Contents/Info.plist"
scripts/cua.sh embed
codesign --verify --deep --strict "$app" || { echo "A broken seal was left broken"; exit 1; }
echo "Signed again when the driver changed, went away or the seal was broken; not when nothing changed."

