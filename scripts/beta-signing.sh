# Used only in the jobs that sign on GitHub's hosted runner (scripts/release.sh --beta-sign,
# scripts/promote.sh): a temporary keychain and key files in the caller's temp folder, both
# deleted when it exits. Keep the Sparkle key out of Keychain.

# Only Sparkle's tools, at the pinned version, into $work: a package that depends on nothing
# else, so this needs no Xcode project, none of the app's other packages and no build. SwiftPM
# checks the download against Sparkle's published checksum; the revision must match our pin.
# Sets sparkle_bin.
fetch_sparkle_tools() {
    local sparkle_version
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
}

prepare_beta_keys() {
    umask 077
    : "${DEVELOPER_ID_P12_BASE64:?}" "${DEVELOPER_ID_P12_PASSWORD:?}" "${SPARKLE_EDDSA_PRIVATE_KEY:?}"
    : "${APPLE_API_KEY_P8:?}" "${APPLE_API_KEY_ID:?}" "${APPLE_API_ISSUER_ID:?}"
    RELEASE_KEYCHAIN="$work/beta.keychain-db"
    local password
    password=$(openssl rand -hex 32)
    security create-keychain -p "$password" "$RELEASE_KEYCHAIN"
    security set-keychain-settings -lut 3600 "$RELEASE_KEYCHAIN"
    security unlock-keychain -p "$password" "$RELEASE_KEYCHAIN"
    printf '%s' "$DEVELOPER_ID_P12_BASE64" | base64 -D > "$work/id.p12"
    [[ -s "$work/id.p12" ]] || fail "Empty Developer ID archive"
    security import "$work/id.p12" -k "$RELEASE_KEYCHAIN" -f pkcs12 \
        -P "$DEVELOPER_ID_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
    rm -f "$work/id.p12"
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$RELEASE_KEYCHAIN" >/dev/null
    identity=$(security find-identity -v -p codesigning "$RELEASE_KEYCHAIN" |
        awk -v team="($TEAM_ID)" '/Developer ID Application:/ && index($0,team) {print $2}')
    [[ "$identity" =~ ^[A-Fa-f0-9]{40}$ ]] || fail "Expected a Developer ID Application identity for $TEAM_ID"

    printf '%s' "$APPLE_API_KEY_P8" > "$work/notary.p8"
    notary_args=(--key "$work/notary.p8" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
    printf '%s' "$SPARKLE_EDDSA_PRIVATE_KEY" > "$work/sparkle.key"
    key_args=(--ed-key-file "$work/sparkle.key")
    unset DEVELOPER_ID_P12_BASE64 DEVELOPER_ID_P12_PASSWORD SPARKLE_EDDSA_PRIVATE_KEY
    unset APPLE_API_KEY_P8 APPLE_API_KEY_ID APPLE_API_ISSUER_ID
}

# Sparkle's --verify uses the supplied private key file too. Check the public
# key that installed copies actually trust before submitting anything to Apple.
check_beta_key() {
    local signature
    printf 'Morse beta' > "$work/challenge"
    signature=$("$sparkle_bin/sign_update" "${key_args[@]}" -p "$work/challenge" 2>/dev/null) ||
        fail "Sparkle could not sign the test message"
    swift - "$public_key" "$signature" <<'SWIFT' || fail "Sparkle key does not match project.yml"
import CryptoKit
import Foundation
guard let raw = Data(base64Encoded: CommandLine.arguments[1]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
      let signature = Data(base64Encoded: CommandLine.arguments[2]),
      key.isValidSignature(signature, for: Data("Morse beta".utf8)) else { exit(1) }
SWIFT
}
