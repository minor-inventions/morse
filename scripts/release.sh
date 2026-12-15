#!/usr/bin/env bash
# Build a Morse release: Developer ID signed, notarized, stapled DMG plus a signed Sparkle
# appcast, in .build/release/<version>/. Uploads nothing. Steps and accounts: docs/RELEASING.md.
#
#   scripts/release.sh 0.3.0             the real thing (needs Savi's certificate and keys)
#   scripts/release.sh 0.3.0 --dry-run   same build and packaging with the Apple Development
#                                         identity and a throwaway update key; nothing is
#                                         notarized and the result must not be shipped
#   scripts/release.sh 0.3.3 --notes notes.md
#                                         also puts release notes in the update window: one
#                                         "- " line per change, in plain words
#
# Local releases sign with keys in the release keychain (docs/adr/0015-release-keychain.md).
# It asks for that keychain's password once, in this terminal or, without one, in macOS's own
# dialog, and locks the keychain again however the run ends. A password is never taken as an
# argument or from the environment. --dry-run never touches it.
# GitHub builds the unsigned archive and signs it in separate steps (ADR 0059).
set -euo pipefail

# The hosted signing step alone gets these. Keep them out of subprocess
# environments, including git, preflight tools and build scripts.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    export -n DEVELOPER_ID_P12_BASE64 DEVELOPER_ID_P12_PASSWORD SPARKLE_EDDSA_PRIVATE_KEY
    export -n APPLE_API_KEY_P8 APPLE_API_KEY_ID APPLE_API_ISSUER_ID
fi

TEAM_ID="7V37E9XS66"
BUNDLE_ID="fyi.savi.morse"
NOTARY_PROFILE="${MORSE_NOTARY_PROFILE:-morse-notary}"
RELEASES_REPO="minor-inventions/morse-releases"
FEED_URL="https://github.com/${RELEASES_REPO}/releases/latest/download/appcast.xml"
BETA_FEED_URL="https://raw.githubusercontent.com/${RELEASES_REPO}/main/beta/appcast.xml"
ENTITLEMENTS_ALLOWED="com.apple.security.device.audio-input"
RELEASE_KEYCHAIN="$HOME/Library/Keychains/morse-release.keychain-db"
KEYCHAIN_LOCK_AFTER=300     # its everyday idle timer, as scripts/release-keychain.sh create sets it
KEYCHAIN_DURING_RELEASE=1800  # app signing to feed signing is ~10 minutes, two notarizations apart

cd "$(dirname "$0")/.."
ROOT="$PWD"

fail() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
step() { printf '\n▸ %s\n' "$*"; }

# However the run ends: the temp folder goes, and the release keychain is locked again with
# its everyday timer back. INT and TERM go through exit so this still runs.
work=""
relock=false
phase=local
ci_keychain=""
cleanup() {
    if [[ -n "$ci_keychain" && -f "$ci_keychain" ]]; then
        security delete-keychain "$ci_keychain" || true
    fi
    [ -n "$work" ] && rm -rf "$work"
    if $relock; then
        security set-keychain-settings -l -u -t "$KEYCHAIN_LOCK_AFTER" "$RELEASE_KEYCHAIN" 2>/dev/null || true
        if security lock-keychain "$RELEASE_KEYCHAIN"; then
            printf '\n  Locked the release keychain again.\n' >&2
        else
            printf '\n✗ Couldn'"'"'t lock the release keychain. Lock it: security lock-keychain %s\n' "$RELEASE_KEYCHAIN" >&2
        fi
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

report_problems() {
    [ ${#problems[@]} -eq 0 ] && return
    printf '\n✗ Not ready to release %s:\n' "$version" >&2
    for p in "${problems[@]}"; do printf '  • %s\n' "$p" >&2; done
    exit 1
}

# One password per release. In a terminal, `security` asks for it there; without one (an
# agent started the run), touching the locked keychain makes macOS show its own dialog. Then
# the idle timer is stretched for this run only, so the keychain doesn't lock between
# signing the app and signing the feed and ask again.
unlock_release_keychain() {
    step "Unlocking the release keychain"
    relock=true
    if [ "$(scripts/release-keychain.sh state)" != unlocked ]; then
        if [ -t 0 ]; then
            echo "  Type the release keychain's password (it's in your password manager)."
            security unlock-keychain "$RELEASE_KEYCHAIN" || true
        else
            echo "  macOS is asking for the release keychain's password in a dialog."
            security show-keychain-info "$RELEASE_KEYCHAIN" >/dev/null 2>&1 || true
        fi
    fi
    [ "$(scripts/release-keychain.sh state)" = unlocked ] || \
        fail "The release keychain is still locked (the password was cancelled or wrong). Nothing was built."
    security set-keychain-settings -l -u -t "$KEYCHAIN_DURING_RELEASE" "$RELEASE_KEYCHAIN"
    echo "  Unlocked until this run ends (it locks again on its own after $((KEYCHAIN_DURING_RELEASE / 60)) idle minutes at most)."
}

version="${1:-}"
. scripts/release-version.sh
version_fields "$version" "$(git rev-list --count HEAD)" || fail "Give a version like 0.4.0 or 0.4.0-beta.1"
shift
dry_run=false
notes=""
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) dry_run=true ;;
        --beta-archive|--beta-sign)
            [[ "$phase" == local ]] || fail "Choose one beta phase"
            phase="${1#--beta-}" ;;
        --notes)
            [ -n "${2:-}" ] && [ -f "$2" ] || fail "--notes needs a file, like: just release $version --notes notes.md"
            notes="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
            shift
            ;;
        *) fail "Unknown option '$1'. The options are --dry-run and --notes <file>." ;;
    esac
    shift
done

if [[ "$phase" != local ]]; then
    [[ -n "$beta_number" && "$dry_run" == false && -z "$notes" &&
        "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REPOSITORY:-}" == minor-inventions/morse &&
        "${GITHUB_REF:-}" == refs/heads/main && "${GITHUB_SHA:-}" == "$(git rev-parse HEAD)" &&
        "${GITHUB_EVENT_NAME:-}" =~ ^(push|workflow_dispatch)$ ]] || fail "Requires a beta on GitHub main"
fi
[[ "$(git rev-parse --is-shallow-repository)" == false ]] || fail "Release builds need full git history"

out="$ROOT/.build/release/$version"
derived="$ROOT/.build/xcode-dist"
sparkle_bin="$derived/SourcePackages/artifacts/sparkle/Sparkle/bin"
public_key=$(sed -n 's/^ *MORSE_UPDATE_PUBLIC_KEY: *"\(.*\)"$/\1/p' project.yml)

# ── Preflight: find every missing piece before spending ten minutes building ──────────
step "Checking what a release needs"
problems=()
for tool in xcodegen xcodebuild xcrun hdiutil ditto codesign plutil openssl osascript tiffutil; do
    command -v "$tool" >/dev/null || problems+=("$tool is not installed")
done
if [ -n "$(git status --porcelain)" ]; then
    problems+=("The working tree has uncommitted changes. Release from a clean checkout so the build matches a commit.")
fi
branch=$(git rev-parse --abbrev-ref HEAD)
if [[ "$phase" == local ]] && ! $dry_run && [ "$branch" != "main" ] && [ "${MORSE_RELEASE_ANY_BRANCH:-}" != "1" ]; then
    problems+=("You're on '$branch'. Releases come from main (MORSE_RELEASE_ANY_BRANCH=1 overrides).")
fi
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null && \
    [ "$(git rev-parse "v$version^{commit}")" != "$(git rev-parse HEAD)" ]; then
    problems+=("Tag v$version already exists on another commit. Pick a new version.")
fi

# Only stable releases use Finder. The beta job needs no Finder access on its runner Mac.
if [[ -z "$beta_number" ]]; then
    [ -e /Volumes/Morse ] && problems+=("A disk called Morse is mounted. Eject it first.")
    osascript -e 'tell application "Finder" to get name' >/dev/null 2>&1 ||
        problems+=("This app can't control Finder. Allow it in System Settings → Privacy & Security → Automation.")
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/morse-release.XXXXXX")
key_args=()
notary_args=(--keychain-profile "$NOTARY_PROFILE")
archive="$work/Morse.xcarchive"
if [[ "$phase" != local ]]; then
    report_problems
    archive="$derived/Morse.xcarchive"
    identity=unsigned
    if [[ "$phase" == sign ]]; then
        [[ -d "$archive" && -x "$sparkle_bin/sign_update" ]] || fail "Missing beta archive or Sparkle"
        . scripts/beta-signing.sh
        ci_keychain="$work/beta.keychain-db"
        prepare_beta_keys
        check_beta_key
    fi
elif $dry_run; then
    identity="Apple Development"
    security find-identity -v -p codesigning | grep -q "Apple Development: .*" || \
        problems+=("No Apple Development identity in the Keychain, needed even for a dry run")
else
    # The release keys live only in the release keychain. Check it's there before asking
    # for its password, and ask only once everything else is ready.
    case "$(scripts/release-keychain.sh state)" in
        missing) problems+=("There's no release keychain at $RELEASE_KEYCHAIN. Make it and move the keys into it (docs/RELEASING.md, \"The release keychain\").") ;;
        *) security list-keychains -d user | grep -qF "\"$RELEASE_KEYCHAIN\"" || \
            problems+=("The release keychain isn't in the keychain search list, so nothing can find the keys. Run scripts/release-keychain.sh create (it only adds it to the list).") ;;
    esac
    report_problems
    unlock_release_keychain
    identity_line=$(security find-identity -v -p codesigning "$RELEASE_KEYCHAIN" | grep "Developer ID Application: .*($TEAM_ID)" | head -1 || true)
    if [ -z "$identity_line" ]; then
        problems+=("No 'Developer ID Application' identity for team $TEAM_ID in the release keychain (docs/RELEASING.md, \"Moving the keys\").")
    else
        identity=$(echo "$identity_line" | awk '{print $2}')  # the SHA-1, unambiguous
    fi
    # Nothing to sign with left in the login keychain, where any process could use it.
    scripts/release-keychain.sh verify >/dev/null || \
        problems+=("A release key is still outside the release keychain: scripts/release-keychain.sh verify says where.")
    if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
        problems+=("No working notarytool profile '$NOTARY_PROFILE'. Create it with: xcrun notarytool store-credentials $NOTARY_PROFILE (docs/RELEASING.md, step 2).")
    fi
    if [ -z "$public_key" ] || [[ "$public_key" == REPLACE_* ]]; then
        problems+=("MORSE_UPDATE_PUBLIC_KEY in project.yml is still a placeholder. Run Sparkle's generate_keys and paste the public key there (docs/RELEASING.md, step 3).")
    fi
fi
# The update key in the release keychain must be the one the app will trust. Sparkle's tools
# come with the package, so fetch it first (seconds once cached). Sparkle looks for the key
# across the keychain search list; verify above made sure the release keychain is the only
# place it is.
if [[ "$phase" == local ]] && ! $dry_run && [ -n "$public_key" ] && [[ "$public_key" != REPLACE_* ]]; then
    xcodegen generate --quiet
    xcodebuild -project Morse.xcodeproj -scheme Morse -resolvePackageDependencies -derivedDataPath "$derived" \
        -onlyUsePackageVersionsFromResolvedFile -quiet >/dev/null 2>&1 || true
    if [ ! -x "$sparkle_bin/generate_keys" ]; then
        problems+=("Couldn't fetch Sparkle's tools into $sparkle_bin")
    elif [ "$("$sparkle_bin/generate_keys" -p 2>/dev/null)" != "$public_key" ]; then
        problems+=("The Sparkle key in the release keychain is missing or doesn't match MORSE_UPDATE_PUBLIC_KEY in project.yml (docs/RELEASING.md, \"Moving the keys\").")
    fi
fi
report_problems

commit=$(git rev-parse --short HEAD)
echo "  Morse $version (build $build, commit $commit), signing with $identity"

rm -rf "$out" && mkdir -p "$out"
if $dry_run; then
    # The system LibreSSL cannot generate Ed25519 seeds on every supported Mac.
    public_key=$(swift - "$work/dry.key" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
    )
    key_args=(--ed-key-file "$work/dry.key")
fi

# ── Build ────────────────────────────────────────────────────────────────────────────
if [[ "$phase" != sign ]]; then
    step "Building Release"
    scripts/cua.sh ensure
    xcodegen generate --quiet
    # Hosted Macs have no Apple Development identity. Sign inside-out below.
    archive_flags=()
    if [[ -n "$beta_number" ]]; then archive_flags=(CODE_SIGNING_ALLOWED=NO); fi
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -derivedDataPath "$derived" -archivePath "$archive" -quiet archive \
        -onlyUsePackageVersionsFromResolvedFile \
        MARKETING_VERSION="$short_version" CURRENT_PROJECT_VERSION="$build" \
        MORSE_UPDATE_FEED="$FEED_URL" MORSE_BETA_UPDATE_FEED="$BETA_FEED_URL" MORSE_UPDATE_PUBLIC_KEY="$public_key" \
        CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO ${archive_flags[@]+"${archive_flags[@]}"}
    scripts/cua.sh check "$archive/Products/Applications/Morse.app"
    if [[ "$phase" == archive ]]; then exit 0; fi
fi

[ -x "$sparkle_bin/sign_update" ] || fail "Sparkle's tools are missing from $sparkle_bin"

step "Signing"
app="$work/Morse.app"
ditto "$archive/Products/Applications/Morse.app" "$app"
scripts/cua.sh check "$app"
# Xcode signs Morse but leaves Sparkle's helpers with Sparkle's own signature. Sign every
# piece inside-out with our identity and the hardened runtime, as Sparkle's docs say for a
# non-sandboxed app, then Morse itself last with its entitlements.
keychain_flags=()
$dry_run || keychain_flags=(--keychain "$RELEASE_KEYCHAIN")
sign_flags=(--force --sign "$identity" --options runtime ${keychain_flags[@]+"${keychain_flags[@]}"})
timestamp=--timestamp
if $dry_run; then timestamp=--timestamp=none; fi
sign_flags+=("$timestamp")
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign "${sign_flags[@]}" "$sparkle/XPCServices/Installer.xpc"
codesign "${sign_flags[@]}" --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
codesign "${sign_flags[@]}" "$sparkle/Autoupdate"
codesign "${sign_flags[@]}" "$sparkle/Updater.app"
codesign "${sign_flags[@]}" "$app/Contents/Frameworks/Sparkle.framework"
# With CODE_SIGNING_ALLOWED=NO Xcode leaves ONNX Runtime ad hoc signed.
if [[ -n "$beta_number" ]]; then
    codesign "${sign_flags[@]}" "$app/Contents/Frameworks/onnxruntime.framework"
fi
# The vendor hash was checked again on the copied app before signing.
# Seal the re-signed helper's digest in the outer signature.
driver="$app/Contents/Helpers/cua-driver"
codesign "${sign_flags[@]}" --identifier "$BUNDLE_ID.cua-driver" "$driver"
driver_hash=$(shasum -a 256 "$driver" | awk '{print $1}')
plutil -insert MorseCuaDriverSHA256 -string "$driver_hash" "$app/Contents/Info.plist"
codesign "${sign_flags[@]}" --entitlements App/Morse.entitlements "$app"

# ── Check the signature before Apple does ─────────────────────────────────────────────
step "Checking the app's signature"
info="$app/Contents/Info.plist"
[ "$(plutil -extract CFBundleIdentifier raw "$info")" = "$BUNDLE_ID" ] || fail "Bundle id is not $BUNDLE_ID"
[ "$(plutil -extract CFBundleShortVersionString raw "$info")" = "$short_version" ] || fail "Info.plist version is not $short_version"
[ "$(plutil -extract CFBundleVersion raw "$info")" = "$build" ] || fail "Info.plist build is not $build"
[ "$(plutil -extract SUFeedURL raw "$info")" = "$FEED_URL" ] || fail "Info.plist has the wrong update feed"
[ "$(plutil -extract MorseBetaUpdateFeed raw "$info")" = "$BETA_FEED_URL" ] || fail "Info.plist has the wrong beta feed"
[ "$(plutil -extract SUPublicEDKey raw "$info")" = "$public_key" ] || fail "Info.plist has the wrong update key"
codesign --verify --deep --strict "$app" || fail "codesign --verify failed"

# Every piece of code inside: same team, hardened runtime, secure timestamp (real release).
while IFS= read -r -d '' code; do
    details=$(codesign -dvv "$code" 2>&1)
    name="${code#"$app"/}"
    grep -q "TeamIdentifier=$TEAM_ID" <<<"$details" || fail "$name is not signed by team $TEAM_ID"
    grep -q "flags=.*runtime" <<<"$details" || fail "$name is missing the hardened runtime"
    if ! $dry_run; then
        grep -q "Authority=Developer ID Application" <<<"$details" || fail "$name is not signed with Developer ID"
        grep -q "^Timestamp=" <<<"$details" || fail "$name has no secure timestamp"
    fi
done < <(find "$app" \( -name "*.app" -o -name "*.xpc" -o -name "*.framework" -o -perm -u+x -type f -path "*/MacOS/*" \
    -o -name Autoupdate -type f -o -name cua-driver -type f \) -print0)

# Entitlements: only the microphone. Accessibility needs none: it's a grant in Privacy &
# Security, tied to this signature. get-task-allow (debugging) would fail notarization.
codesign -d --entitlements "$work/entitlements.plist" --xml "$app" 2>/dev/null || fail "Couldn't read the app's entitlements"
keys=$(/usr/bin/python3 -I -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); print(" ".join(sorted(k for k,v in d.items() if v)))' "$work/entitlements.plist")
[ "$keys" = "$ENTITLEMENTS_ALLOWED" ] || fail "Entitlements are '$keys', expected only '$ENTITLEMENTS_ALLOWED'"
echo "  Signed by team $TEAM_ID, hardened runtime everywhere, entitlements: $keys"

notarize() {  # $1: file to submit (zip or dmg)
    local result id
    result=$(xcrun notarytool submit "$1" "${notary_args[@]}" --wait --output-format json) || true
    id=$(plutil -extract id raw - <<<"$result" 2>/dev/null || true)
    if [ "$(plutil -extract status raw - <<<"$result" 2>/dev/null || true)" != "Accepted" ]; then
        echo "$result" >&2
        [ -n "$id" ] && xcrun notarytool log "$id" "${notary_args[@]}" >&2 || true
        fail "Apple did not accept $(basename "$1") for notarization (log above)"
    fi
    echo "  Accepted ($id)"
}

if ! $dry_run; then
    step "Notarizing the app (a few minutes)"
    ditto -c -k --keepParent "$app" "$work/Morse.zip"
    notarize "$work/Morse.zip"
    xcrun stapler staple -q "$app"
    xcrun stapler validate -q "$app"
    spctl --assess --type execute "$app" || fail "Gatekeeper rejects the stapled app"
fi

# ── DMG: the app and a link to Applications, in a laid-out window ─────────────────────
# Finder lays the window out from a .DS_Store, and only Finder writes one, so the image is
# made writable, mounted, arranged by Finder and compressed. The background comes from
# scripts/brand.swift (`just brand`); its size and the icon spots below must match it.
step "Making the DMG"
dmg="$out/Morse.dmg"
mkdir -p "$work/dmg/.background"
ditto "$app" "$work/dmg/Morse.app"
ln -s /Applications "$work/dmg/Applications"
if [[ -n "$beta_number" ]]; then
    hdiutil create -quiet -volname Morse -srcfolder "$work/dmg" -fs HFS+ -format UDZO -ov "$dmg"
else
tiffutil -cathidpicheck scripts/dmg/background.png scripts/dmg/background@2x.png \
    -out "$work/dmg/.background/background.tiff" 2>/dev/null
megabytes=$(( $(du -sm "$work/dmg" | cut -f1) + 20 ))
hdiutil create -quiet -volname "Morse" -srcfolder "$work/dmg" -fs HFS+ -format UDRW -size "${megabytes}m" \
    -ov "$work/rw.dmg"
mount="/Volumes/Morse"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$work/rw.dmg"
[ -d "$mount/Morse.app" ] || fail "The DMG didn't mount at $mount"
# Window: 560 × 360 inside, plus the title bar. Icon spots are their centres.
osascript <<'APPLESCRIPT' || fail "Finder couldn't lay out the DMG window. Allow Terminal to control Finder in System Settings → Privacy & Security → Automation."
tell application "Finder"
    tell disk "Morse"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set bounds of container window to {200, 120, 760, 508}
        set options to icon view options of container window
        set arrangement of options to not arranged
        set icon size of options to 112
        set text size of options to 13
        set label position of options to bottom
        set background picture of options to file ".background:background.tiff"
        set position of item "Morse.app" of container window to {150, 200}
        set position of item "Applications" of container window to {410, 200}
        close
        open
        delay 1
        close
    end tell
end tell
APPLESCRIPT
[ -f "$mount/.DS_Store" ] || fail "Finder didn't save the DMG window's layout"
rm -rf "$mount/.fseventsd"
sync
hdiutil detach -quiet "$mount" || { sleep 2; hdiutil detach -quiet -force "$mount"; }
hdiutil convert -quiet "$work/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -o "$dmg"
fi
codesign --sign "$identity" ${keychain_flags[@]+"${keychain_flags[@]}"} "$timestamp" "$dmg"

if ! $dry_run; then
    step "Notarizing the DMG"
    notarize "$dmg"
    xcrun stapler staple -q "$dmg"
    xcrun stapler validate -q "$dmg"
    spctl --assess --type open --context context:primary-signature "$dmg" || fail "Gatekeeper rejects the DMG"
fi

# ── Appcast: one item, the newest. Signed whole, so nobody can change what it points at ─
step "Signing the update and writing the appcast"
# After stapling: stapling changes the DMG, and the signature covers its final bytes.
enclosure_sig=$("$sparkle_bin/sign_update" ${key_args[@]+"${key_args[@]}"} "$dmg")  # sparkle:edSignature="…" length="…"
# Release notes for Sparkle's update window: "- " lines become a list, other lines
# paragraphs, everything escaped so the notes can't add markup of their own.
description=""
if [ -n "$notes" ]; then
    description=$(/usr/bin/python3 -I -c '
import html, sys
items, paras = [], []
for line in open(sys.argv[1], encoding="utf-8"):
    line = line.strip()
    if line.startswith("- "):
        items.append("<li>" + html.escape(line[2:].strip()) + "</li>")
    elif line:
        paras.append("<p>" + html.escape(line) + "</p>")
body = "".join(paras) + ("<ul>" + "".join(items) + "</ul>" if items else "")
print("<description><![CDATA[" + body + "]]></description>")
' "$notes")
fi
min_macos=$(plutil -extract LSMinimumSystemVersion raw "$info") || fail "Info.plist has no LSMinimumSystemVersion"
channel=""
[ -z "$beta_number" ] || channel='<sparkle:channel>beta</sparkle:channel>'
cat >"$out/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Morse</title>
        <item>
            <title>Morse $version</title>
            <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
            <sparkle:version>$build</sparkle:version>
            <sparkle:shortVersionString>$version</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$min_macos</sparkle:minimumSystemVersion>
            $channel
            $description
            <enclosure url="https://github.com/$RELEASES_REPO/releases/download/v$version/Morse.dmg"
                type="application/octet-stream" $enclosure_sig/>
        </item>
    </channel>
</rss>
EOF
"$sparkle_bin/sign_update" ${key_args[@]+"${key_args[@]}"} "$out/appcast.xml"
"$sparkle_bin/sign_update" ${key_args[@]+"${key_args[@]}"} --verify "$out/appcast.xml" >/dev/null || fail "The appcast's signature doesn't verify"
dmg_sig=$(sed -n 's/.*edSignature="\([^"]*\)".*/\1/p' <<<"$enclosure_sig")
"$sparkle_bin/sign_update" ${key_args[@]+"${key_args[@]}"} --verify "$dmg" "$dmg_sig" >/dev/null || fail "The DMG's update signature doesn't verify"

# ── Done ──────────────────────────────────────────────────────────────────────────────
size=$(du -h "$dmg" | cut -f1 | tr -d ' ')
step "Done: Morse $version (build $build)"
echo "  $dmg ($size)"
echo "  $out/appcast.xml"
if $dry_run; then
    echo
    echo "  DRY RUN: Apple Development signature, not notarized, throwaway update key."
    echo "  Don't hand this DMG to anyone."
elif [[ "$phase" == sign ]]; then
    echo "  Beta verified. No release or feed was published."
else
    notes_flag=""
    prerelease_flag=""
    [ -n "$notes" ] && notes_flag=" --notes-file \"$notes\""
    [ -z "$beta_number" ] || prerelease_flag=" --prerelease"
    cat <<EOF

  Nothing has been uploaded. To publish (docs/RELEASING.md, "Publish"):
    git tag v$version $commit && git push origin v$version
    gh release create v$version --repo $RELEASES_REPO --title "Morse $version"$notes_flag$prerelease_flag \\
        "$dmg" "$out/appcast.xml"
EOF
    echo "  Before changing the beta feed, compare build numbers (docs/RELEASING.md)."
fi
