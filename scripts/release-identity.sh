# release-identity.sh: sourced by release.sh and promote.sh. A shipped Morse is "Morse",
# fyi.savi.morse; every build made on a Mac is "Morse Dev", fyi.savi.morse.dev (ADR 0088).
# Shipping a Morse Dev would move every user to an id their privacy switches don't know.
#
#   release_identity <Morse.app>   prints why and returns 1 if it isn't the release identity

RELEASE_BUNDLE_ID="fyi.savi.morse"
RELEASE_APP_NAME="Morse"

release_identity() {
    local app=${1%/} info key value
    info="$app/Contents/Info.plist"
    [[ -f "$info" ]] || { echo "No Info.plist in $app"; return 1; }
    [[ "$(basename "$app")" == "$RELEASE_APP_NAME.app" ]] ||
        { echo "The app is $(basename "$app"), not $RELEASE_APP_NAME.app: a development build can't ship"; return 1; }
    value=$(plutil -extract CFBundleIdentifier raw "$info" 2>/dev/null || true)
    [[ "$value" == "$RELEASE_BUNDLE_ID" ]] ||
        { echo "Bundle id is ${value:-missing}, not $RELEASE_BUNDLE_ID: a development build can't ship"; return 1; }
    for key in CFBundleName CFBundleDisplayName CFBundleExecutable; do
        value=$(plutil -extract "$key" raw "$info" 2>/dev/null || true)
        [[ "$value" == "$RELEASE_APP_NAME" ]] ||
            { echo "$key is ${value:-missing}, not $RELEASE_APP_NAME: a development build can't ship"; return 1; }
    done
}
