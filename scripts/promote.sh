#!/usr/bin/env bash
# Stable release, step 1 of 2, on GitHub only (ADR 0083): check a published beta and write the
# stable feed for its exact DMG, in .build/stable/<version>/. Rebuilds nothing, uploads nothing.
#
#   scripts/promote.sh 0.4.0-beta.264 notes.md
#
# Checks that the checks passed on the beta's commit, the DMG's update signature, notarization and Gatekeeper, and the app inside (bundle,
# version, build, team, Developer ID). Then signs the stable feed with the update key.
# Writes version, build and commit to $GITHUB_OUTPUT. The publish step is
# `beta_publish.py promote`, with the releases token this step never sees.
set -euo pipefail

TEAM_ID="7V37E9XS66"
BUNDLE_ID="fyi.savi.morse"
RELEASES_REPO="minor-inventions/morse-releases"

cd "$(dirname "$0")/.."
fail() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
step() { printf '\n▸ %s\n' "$*"; }

beta="${1:-}"
notes="${2:-}"
[[ -r "$notes" ]] || fail "Usage: scripts/promote.sh <beta> <notes file>"
[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REPOSITORY:-}" == minor-inventions/morse &&
    "${GITHUB_REF:-}" == refs/heads/main && "${GITHUB_EVENT_NAME:-}" == workflow_dispatch ]] ||
    fail "Requires a requested run on GitHub main"
[[ "$beta" =~ ^([0-9]+\.[0-9]+\.[0-9]+)-beta\.([1-9][0-9]*)$ ]] || fail "Give a beta like 0.4.0-beta.264"
version="${BASH_REMATCH[1]}"
count="${BASH_REMATCH[2]}"
build="$count.1"

# Keep the key out of every subprocess's environment, and out of Keychain.
key="${SPARKLE_EDDSA_PRIVATE_KEY:?}"
unset SPARKLE_EDDSA_PRIVATE_KEY

work=$(mktemp -d "${TMPDIR:-/tmp}/morse-promote.XXXXXX")
mount="$work/mount"
cleanup() {
    [[ -d "$mount" ]] && hdiutil detach -quiet -force "$mount" 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

# The commit the beta was built from: its commit count on main is the beta's number.
step "Finding the commit Morse $beta was built from"
commit=""
while read -r sha; do
    n=$(git rev-list --count "$sha")
    if (( n == count )); then commit=$sha; break; fi
    (( n > count )) || break
done < <(git rev-list --first-parent HEAD)
[[ -n "$commit" ]] || fail "No commit on main has count $count"
echo "  $commit"
# A beta someone asked for doesn't wait for the checks; a stable release does.
passed=$(gh api "repos/minor-inventions/morse/actions/workflows/checks.yml/runs?head_sha=$commit&event=push&status=success" --jq .total_count)
[[ "$passed" =~ ^[1-9] ]] || fail "The checks never passed on $commit, the commit Morse $beta was built from. Release a beta whose commit passed them."
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null &&
    [[ "$(git rev-parse "v$version^{commit}")" != "$commit" ]]; then
    fail "Tag v$version is already on another commit"
fi

step "Downloading Morse $beta"
gh release download "v$beta" --repo "$RELEASES_REPO" --pattern Morse.dmg --pattern appcast.xml --dir "$work/beta"
# The one reader of the beta's feed: its signature for the DMG and the oldest macOS it names.
read -r dmg_sig min_macos < <(python3 scripts/beta_publish.py check-beta "$work/beta" "$beta")
[[ -n "$min_macos" ]] || fail "The beta's feed doesn't match Morse $beta"
dmg="$work/beta/Morse.dmg"

# Only Sparkle's tools, at the pinned version: a package that depends on nothing else, so
# this needs no Xcode project and none of the app's other packages. SwiftPM checks the
# download against Sparkle's published checksum; the revision must match our pin.
step "Fetching Sparkle's tools"
pin() {
    python3 -I -c 'import json,sys; print(next(p["state"][sys.argv[2]] for p in json.load(open(sys.argv[1]))["pins"] if p["identity"] == "sparkle"))' "$@"
}
sparkle_version=$(pin Packages/MorseKit/Package.resolved version)
# Not named "sparkle": SwiftPM names the root package after its folder, and it would clash.
mkdir "$work/sparkle-tools"
cat > "$work/sparkle-tools/Package.swift" <<EOF
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "SparkleTools", dependencies: [
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "$sparkle_version"),
])
EOF
swift package --package-path "$work/sparkle-tools" resolve >/dev/null
[[ "$(pin "$work/sparkle-tools/Package.resolved" revision)" == "$(pin Packages/MorseKit/Package.resolved revision)" ]] ||
    fail "Sparkle $sparkle_version isn't the revision Package.resolved pins"
sparkle_bin="$work/sparkle-tools/.build/artifacts/sparkle/Sparkle/bin"
[[ -x "$sparkle_bin/sign_update" ]] || fail "Sparkle's tools are missing from $sparkle_bin"

step "Checking the update key"
public_key=$(sed -n 's/^ *MORSE_UPDATE_PUBLIC_KEY: *"\(.*\)"$/\1/p' project.yml)
(umask 077; printf '%s' "$key" > "$work/sparkle.key")
unset key
key_args=(--ed-key-file "$work/sparkle.key")
. scripts/beta-signing.sh
check_beta_key

step "Checking the DMG"
# The stable feed copies the beta feed's fields, so that feed must be ours, unchanged.
"$sparkle_bin/sign_update" "${key_args[@]}" --verify "$work/beta/appcast.xml" >/dev/null ||
    fail "The beta's feed doesn't match its update signature"
"$sparkle_bin/sign_update" "${key_args[@]}" --verify "$dmg" "$dmg_sig" >/dev/null ||
    fail "The DMG doesn't match its update signature"
xcrun stapler validate -q "$dmg" || fail "The DMG has no valid notarization ticket"
spctl --assess --type open --context context:primary-signature "$dmg" || fail "Gatekeeper rejects the DMG"

hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg"
app="$mount/Morse.app"
info="$app/Contents/Info.plist"
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == "$BUNDLE_ID" ]] || fail "Bundle id is not $BUNDLE_ID"
[[ "$(plutil -extract CFBundleShortVersionString raw "$info")" == "$version" ]] || fail "The app's version is not $version"
[[ "$(plutil -extract CFBundleVersion raw "$info")" == "$build" ]] || fail "The app's build is not $build"
[[ "$(plutil -extract SUPublicEDKey raw "$info")" == "$public_key" ]] || fail "The app trusts another update key"
[[ "$(plutil -extract SUFeedURL raw "$info")" == "https://github.com/$RELEASES_REPO/releases/latest/download/appcast.xml" ]] ||
    fail "The app reads another update feed"
[[ "$(plutil -extract LSMinimumSystemVersion raw "$info")" == "$min_macos" ]] ||
    fail "The beta's feed names another oldest macOS than the app"
codesign --verify --deep --strict "$app" || fail "codesign --verify failed"
details=$(codesign -dvv "$app" 2>&1)
grep -q "TeamIdentifier=$TEAM_ID" <<<"$details" || fail "The app is not signed by team $TEAM_ID"
grep -q "Authority=Developer ID Application" <<<"$details" || fail "The app is not signed with Developer ID"
spctl --assess --type execute "$app" || fail "Gatekeeper rejects the app"
hdiutil detach -quiet "$mount"
echo "  Notarized, Developer ID, team $TEAM_ID, build $build"

step "Writing the stable feed"
out=".build/stable/$version"
rm -rf "$out" && mkdir -p "$out"
cp "$dmg" "$out/Morse.dmg"
python3 scripts/beta_publish.py stable-feed "$work/beta/appcast.xml" "$beta" "$notes" > "$out/appcast.xml"
"$sparkle_bin/sign_update" "${key_args[@]}" "$out/appcast.xml"
"$sparkle_bin/sign_update" "${key_args[@]}" --verify "$out/appcast.xml" >/dev/null || fail "The feed's signature doesn't verify"
python3 scripts/beta_publish.py check-stable "$out" "$beta"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf 'version=%s\nbuild=%s\ncommit=%s\n' "$version" "$build" "$commit" >> "$GITHUB_OUTPUT"
fi
step "Ready: Morse $version (build $build, commit ${commit:0:7}). Nothing was published."
