#!/bin/bash
# Work only on a throwaway bundle. This needs a previously prepared driver.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f .build/cua/cua-driver ]]; then
    echo "No prepared Cua Driver in this worktree: run just prepare-cua first." >&2
    exit 1
fi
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

# A signed app (ad hoc here) is signed again by the embed step exactly when its seal stops
# holding: a driver added or taken away, or a seal broken some other way. The copy of
# cua.sh below has its own prepared driver, and a codesign shim counts the signings.
repo="$scratch/repo"
mkdir -p "$repo/scripts" "$repo/.build/cua" "$scratch/bin"
cp scripts/cua.sh "$repo/scripts/"
cp .build/cua/cua-driver .build/cua/Cua-*.md "$repo/.build/cua/"
signings="$scratch/signings"
: >"$signings"
cat >"$scratch/bin/codesign" <<SHIM
#!/bin/bash
for argument in "\$@"; do [[ \$argument == --sign ]] && echo signed >>"$signings"; done
exec /usr/bin/codesign "\$@"
SHIM
chmod 755 "$scratch/bin/codesign"
embed() { PATH="$scratch/bin:$PATH" "$repo/scripts/cua.sh" embed; }
expect() { # signings, what
    [[ $(wc -l <"$signings" | tr -d ' ') == "$1" ]] || { echo "$2: signed $(wc -l <"$signings") times, not $1"; exit 1; }
    codesign --verify --deep --strict "$app" || { echo "$2: the seal doesn't hold"; exit 1; }
    : >"$signings"
}
mkdir -p "$app/Contents/MacOS"
cp /usr/bin/true "$app/Contents/MacOS/Fixture"
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleExecutable</key><string>Fixture</string><key>CFBundleIdentifier</key><string>fyi.savi.morse.fixture</string></dict></plist>\n' >"$app/Contents/Info.plist"
export CODE_SIGNING_ALLOWED=YES EXPANDED_CODE_SIGN_IDENTITY=- WRAPPER_NAME=Fixture.app
embed
codesign --force --sign - "$app"
embed
expect 0 "Nothing changed"
mv "$repo/.build/cua" "$scratch/cua-aside"
embed
[[ ! -e "$helper" && ! -e "$notice" ]] || { echo "Driver left in after it was taken away"; exit 1; }
expect 1 "Driver taken away"
mv "$scratch/cua-aside" "$repo/.build/cua"
embed
[[ -x "$helper" && -s "$notice" ]] || { echo "Driver not put back"; exit 1; }
expect 1 "Driver added"
printf '\n' >>"$app/Contents/Info.plist"
embed
expect 1 "Seal broken"
# Finder's .DS_Store beside the code isn't code: a seal broken while it's there is signed again.
touch "$app/Contents/MacOS/.DS_Store"
printf '\n' >>"$app/Contents/Info.plist"
embed
expect 1 "Seal broken beside a .DS_Store"
rm "$app/Contents/MacOS/.DS_Store"
# A Swift change: Xcode links its debug dylib again, unsigned, and signs the app after this step.
dylib="$app/Contents/MacOS/Fixture.debug.dylib"
cp /usr/bin/true "$dylib"
codesign --remove-signature "$dylib"
embed
[[ ! -s $signings ]] || { echo "Signed an app holding code Xcode just linked"; exit 1; }
codesign --force --sign - "$dylib"
codesign --force --sign - "$app"
expect 0 "Code linked"
echo "Signed again when the driver was added or taken away, or the seal broke; never when nothing changed"
echo "or Xcode had just linked code it signs next."
