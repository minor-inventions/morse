#!/usr/bin/env bash
# Build a Morse prerelease: a Developer ID signed, notarized, stapled DMG and a signed Sparkle
# appcast, in .build/release/<version>/. Uploads nothing. Betas build only on GitHub,
# and a stable release publishes a beta again unchanged (scripts/promote.sh). Steps:
# docs/RELEASING.md.
#
#   scripts/release.sh 0.4.0-beta.N --beta-archive   GitHub only: build the unsigned archive
#   scripts/release.sh 0.4.0-beta.N --beta-sign      GitHub only: sign, notarize and verify it
#   scripts/release.sh 0.4.0-beta.1 --dry-run        any Mac: the same build, signature checks,
#                                                     DMG and signed feed, with this Mac's Apple
#                                                     Development identity and a throwaway update
#                                                     key; not notarized, never to be shipped
set -euo pipefail

# The hosted signing step alone gets these. Keep them out of subprocess
# environments, including git, preflight tools and build scripts.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    export -n DEVELOPER_ID_P12_BASE64 DEVELOPER_ID_P12_PASSWORD SPARKLE_EDDSA_PRIVATE_KEY
    export -n APPLE_API_KEY_P8 APPLE_API_KEY_ID APPLE_API_ISSUER_ID
fi

TEAM_ID="7V37E9XS66"
RELEASES_REPO="minor-inventions/morse-releases"
FEED_URL="https://github.com/${RELEASES_REPO}/releases/latest/download/appcast.xml"
BETA_FEED_URL="https://raw.githubusercontent.com/${RELEASES_REPO}/main/beta/appcast.xml"
DEVELOPMENT_FEED_URL="https://raw.githubusercontent.com/${RELEASES_REPO}/main/development/appcast.xml"
ENTITLEMENTS_ALLOWED="com.apple.security.device.audio-input com.apple.security.personal-information.calendars com.apple.security.personal-information.photos-library"

cd "$(dirname "$0")/.."
ROOT="$PWD"
. scripts/release-identity.sh
BUNDLE_ID=$RELEASE_BUNDLE_ID

fail() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
step() { printf '\n▸ %s\n' "$*"; }

# However the run ends, the temp folder and the hosted run's keychain go.
# INT and TERM go through exit so this still runs.
work=""
ci_keychain=""
cleanup() {
    if [[ -n "$ci_keychain" && -f "$ci_keychain" ]]; then
        security delete-keychain "$ci_keychain" || true
    fi
    [ -n "$work" ] && rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

version="${1:-}"
. scripts/release-version.sh
version_fields "$version" "$(git rev-list --count HEAD)" || fail "Give a beta version like 0.4.0-beta.1"
shift
phase=""
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run|--beta-archive|--beta-sign)
            [[ -z "$phase" ]] || fail "Choose one of --beta-archive, --beta-sign and --dry-run"
            phase="${1#--}"; phase="${phase#beta-}" ;;
        *) fail "Unknown option '$1'. The options are --beta-archive, --beta-sign and --dry-run." ;;
    esac
    shift
done
[[ -n "$phase" ]] || fail "Betas build on GitHub (just beta). Here, only --dry-run."

if [[ "$phase" != dry-run ]]; then
    if [[ "$channel" == development && "${GITHUB_EVENT_NAME:-}" != workflow_dispatch ]]; then
        fail "Development requires a requested run on main"
    fi
    [[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REPOSITORY:-}" == minor-inventions/morse &&
        "${GITHUB_REF:-}" == refs/heads/main && "${GITHUB_SHA:-}" == "$(git rev-parse HEAD)" &&
        "${GITHUB_EVENT_NAME:-}" =~ ^(workflow_dispatch|push)$ ]] || fail "Requires a beta on GitHub main"
fi
[[ "$(git rev-parse --is-shallow-repository)" == false ]] || fail "Release builds need full git history"

out="$ROOT/.build/release/$version"
derived="$ROOT/.build/xcode-dist"
sparkle_bin="$derived/SourcePackages/artifacts/sparkle/Sparkle/bin"
public_key=$(sed -n 's/^ *MORSE_UPDATE_PUBLIC_KEY: *"\(.*\)"$/\1/p' project.yml)

# ── Preflight: find every missing piece before spending ten minutes building ──────────
step "Checking what a release needs"
problems=()
# Signing builds nothing: it runs on its own machine, with no build tools.
tools=(xcrun hdiutil ditto codesign plutil openssl swift)
[[ "$phase" == sign ]] || tools+=(xcodegen xcodebuild)
for tool in "${tools[@]}"; do
    command -v "$tool" >/dev/null || problems+=("$tool is not installed")
done
if [ -n "$(git status --porcelain)" ]; then
    problems+=("The working tree has uncommitted changes. Release from a clean checkout so the build matches a commit.")
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/morse-release.XXXXXX")
key_args=()
notary_args=()
archive="$derived/Morse.xcarchive"
case "$phase" in
    archive) identity=unsigned ;;
    sign)
        [[ -d "$archive" ]] || fail "Missing beta archive"
        . scripts/beta-signing.sh
        # Not the build machine's copy: the tool that gets the update key comes from Sparkle.
        fetch_sparkle_tools
        ci_keychain="$work/beta.keychain-db"
        prepare_beta_keys
        check_beta_key
        ;;
    dry-run)
        archive="$work/Morse.xcarchive"
        identity="Apple Development"
        security find-identity -v -p codesigning | grep -q "Apple Development: .*" || \
            problems+=("No Apple Development identity in the Keychain, needed even for a dry run")
        ;;
esac
if [ ${#problems[@]} -gt 0 ]; then
    printf '\n✗ Not ready to build %s:\n' "$version" >&2
    for p in "${problems[@]}"; do printf '  • %s\n' "$p" >&2; done
    exit 1
fi

commit=$(git rev-parse --short HEAD)
echo "  Morse $version (build $build, commit $commit), signing with $identity"

rm -rf "$out" && mkdir -p "$out"
if [[ "$phase" == dry-run ]]; then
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
    scripts/core.sh build
    xcodegen generate --quiet
    # Hosted Macs have no Apple Development identity, so Xcode signs nothing; every piece
    # is signed inside-out below. project.yml makes every build Morse Dev unless told
    # otherwise: this is the one place that says Morse (ADR 0088).
    # A build, not `xcodebuild archive`, which compiles everything again every time: a build
    # reuses what an earlier one left in $derived (beta.yml caches the packages' part).
    # Apple silicon only, as Morse is: TinyASR and the core have no Intel build to link.
    # DEPLOYMENT_POSTPROCESSING strips the app as an archive does, and the archive folder
    # holds what an archive would: the app, which is all the signing reads, and its dSYMs.
    built="$derived/Build/Products/Release"
    # Xcode leaves a removed resource or helper in an app it built before: start the app fresh.
    rm -rf "$built/Morse.app" "$built/Morse.app.dSYM"
    xcodebuild -project Morse.xcodeproj -scheme Morse -configuration Release \
        -destination generic/platform=macOS -derivedDataPath "$derived" -quiet build \
        -onlyUsePackageVersionsFromResolvedFile DEPLOYMENT_POSTPROCESSING=YES ARCHS=arm64 \
        MARKETING_VERSION="$short_version" CURRENT_PROJECT_VERSION="$build" \
        MORSE_UPDATE_FEED="$FEED_URL" MORSE_BETA_UPDATE_FEED="$BETA_FEED_URL" MORSE_UPDATE_PUBLIC_KEY="$public_key" \
        MORSE_DEVELOPMENT_UPDATE_FEED="$DEVELOPMENT_FEED_URL" \
        MORSE_APP_NAME="$RELEASE_APP_NAME" MORSE_BUNDLE_ID="$RELEASE_BUNDLE_ID" \
        CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO CODE_SIGNING_ALLOWED=NO
    rm -rf "$archive" && mkdir -p "$archive/Products/Applications" "$archive/dSYMs"
    ditto "$built/Morse.app" "$archive/Products/Applications/Morse.app"
    for dsym in "$built"/*.dSYM; do ditto "$dsym" "$archive/dSYMs/${dsym##*/}"; done
    why=$(release_identity "$archive/Products/Applications/Morse.app") || fail "$why"
    scripts/beta-symbols.sh "$archive/Products/Applications/Morse.app/Contents/MacOS/Morse" \
        "$archive/dSYMs/Morse.app.dSYM/Contents/Resources/DWARF/Morse"
    scripts/cua.sh check "$archive/Products/Applications/Morse.app"
    if [[ "$phase" == archive ]]; then exit 0; fi
fi

[ -x "$sparkle_bin/sign_update" ] || fail "Sparkle's tools are missing from $sparkle_bin"

step "Signing"
app="$work/Morse.app"
ditto "$archive/Products/Applications/Morse.app" "$app"
why=$(release_identity "$app") || fail "$why"
scripts/cua.sh check "$app"
# Sign every piece inside-out with our identity and the hardened runtime, as Sparkle's docs
# say for a non-sandboxed app, then Morse itself last with its entitlements.
keychain_flags=()
timestamp=--timestamp=none
if [[ "$phase" == sign ]]; then
    keychain_flags=(--keychain "$RELEASE_KEYCHAIN")
    timestamp=--timestamp
fi
sign_flags=(--force --sign "$identity" --options runtime ${keychain_flags[@]+"${keychain_flags[@]}"} "$timestamp")
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign "${sign_flags[@]}" "$sparkle/XPCServices/Installer.xpc"
codesign "${sign_flags[@]}" --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
codesign "${sign_flags[@]}" "$sparkle/Autoupdate"
codesign "${sign_flags[@]}" "$sparkle/Updater.app"
codesign "${sign_flags[@]}" "$app/Contents/Frameworks/Sparkle.framework"
codesign "${sign_flags[@]}" "$app/Contents/Frameworks/CTranscribe.framework"
# The vendor hash was checked again on the copied app before signing.
# Seal the re-signed helper's digest in the outer signature.
driver="$app/Contents/Helpers/cua-driver"
codesign "${sign_flags[@]}" --identifier "$BUNDLE_ID.cua-driver" "$driver"
driver_hash=$(shasum -a 256 "$driver" | awk '{print $1}')
plutil -insert MorseCuaDriverSHA256 -string "$driver_hash" "$app/Contents/Info.plist"
# The helper coding agents' hooks call (ADR 0093). Built here, so no vendor hash to check.
notify="$app/Contents/Helpers/morse-notify"
[ -x "$notify" ] || fail "Contents/Helpers/morse-notify is missing"
codesign "${sign_flags[@]}" --identifier "$BUNDLE_ID.morse-notify" "$notify"
codesign "${sign_flags[@]}" --entitlements App/Morse.entitlements "$app"

# ── Check the signature before Apple does ─────────────────────────────────────────────
step "Checking the app's signature"
info="$app/Contents/Info.plist"
[ "$(plutil -extract CFBundleIdentifier raw "$info")" = "$BUNDLE_ID" ] || fail "Bundle id is not $BUNDLE_ID"
[ "$(plutil -extract CFBundleShortVersionString raw "$info")" = "$short_version" ] || fail "Info.plist version is not $short_version"
[ "$(plutil -extract CFBundleVersion raw "$info")" = "$build" ] || fail "Info.plist build is not $build"
[ "$(plutil -extract SUFeedURL raw "$info")" = "$FEED_URL" ] || fail "Info.plist has the wrong update feed"
[ "$(plutil -extract MorseBetaUpdateFeed raw "$info")" = "$BETA_FEED_URL" ] || fail "Info.plist has the wrong beta feed"
[ "$(plutil -extract MorseDevelopmentUpdateFeed raw "$info")" = "$DEVELOPMENT_FEED_URL" ] || fail "Info.plist has the wrong development feed"
[ "$(plutil -extract SUPublicEDKey raw "$info")" = "$public_key" ] || fail "Info.plist has the wrong update key"
codesign --verify --deep --strict "$app" || fail "codesign --verify failed"

# Every piece of code inside: same team, hardened runtime, secure timestamp (real build).
# A dry run is signed by whoever runs it, so its team is the one on the app.
team=$TEAM_ID
if [[ "$phase" == dry-run ]]; then
    team=$(codesign -dvv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
    [[ -n "$team" && "$team" != "not set" ]] || fail "The app's signature names no team"
fi
while IFS= read -r -d '' code; do
    details=$(codesign -dvv "$code" 2>&1)
    name="${code#"$app"/}"
    grep -q "TeamIdentifier=$team" <<<"$details" || fail "$name is not signed by team $team"
    grep -q "flags=.*runtime" <<<"$details" || fail "$name is missing the hardened runtime"
    if [[ "$phase" == sign ]]; then
        grep -q "Authority=Developer ID Application" <<<"$details" || fail "$name is not signed with Developer ID"
        grep -q "^Timestamp=" <<<"$details" || fail "$name has no secure timestamp"
    fi
done < <(find "$app" \( -name "*.app" -o -name "*.xpc" -o -name "*.framework" -o -perm -u+x -type f -path "*/MacOS/*" \
    -o -name Autoupdate -type f -o -name cua-driver -type f -o -name morse-notify -type f \) -print0)

# Allow only the microphone and Photos library. Accessibility needs none: it's a grant in Privacy &
# Security, tied to this signature. get-task-allow (debugging) would fail notarization.
codesign -d --entitlements "$work/entitlements.plist" --xml "$app" 2>/dev/null || fail "Couldn't read the app's entitlements"
keys=$(/usr/bin/python3 -I -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); print(" ".join(sorted(k for k,v in d.items() if v)))' "$work/entitlements.plist")
[ "$keys" = "$ENTITLEMENTS_ALLOWED" ] || fail "Entitlements are '$keys', expected only '$ENTITLEMENTS_ALLOWED'"
echo "  Signed by team $team, hardened runtime everywhere, entitlements: $keys"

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

if [[ "$phase" == sign ]]; then
    step "Notarizing the app (a few minutes)"
    ditto -c -k --keepParent "$app" "$work/Morse.zip"
    notarize "$work/Morse.zip"
    xcrun stapler staple -q "$app"
    xcrun stapler validate -q "$app"
    spctl --assess --type execute "$app" || fail "Gatekeeper rejects the stapled app"
fi

# ── DMG: the app and a link to Applications ───────────────────────────────────────────
step "Making the DMG"
dmg="$out/Morse.dmg"
mkdir -p "$work/dmg"
ditto "$app" "$work/dmg/Morse.app"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -quiet -volname Morse -srcfolder "$work/dmg" -fs HFS+ -format UDZO -ov "$dmg"
codesign --sign "$identity" ${keychain_flags[@]+"${keychain_flags[@]}"} "$timestamp" "$dmg"

if [[ "$phase" == sign ]]; then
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
min_macos=$(plutil -extract LSMinimumSystemVersion raw "$info") || fail "Info.plist has no LSMinimumSystemVersion"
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
            <sparkle:channel>$channel</sparkle:channel>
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
if [[ "$phase" == dry-run ]]; then
    echo
    echo "  DRY RUN: Apple Development signature, not notarized, throwaway update key."
    echo "  Don't hand this DMG to anyone."
else
    echo "  Beta verified. No release or feed was published."
fi
