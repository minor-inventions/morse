# Sourced by the app-lock launch helpers. Never derive a kill pattern or an install
# destination from an unchecked path, even when someone passes a renamed app.
require_dev_app() {
    local app=${1%/} info
    info="$app/Contents/Info.plist"
    [[ $(basename "$app") == "Morse Dev.app" &&
       $(plutil -extract CFBundleIdentifier raw "$info") == fyi.savi.morse.dev &&
       $(plutil -extract CFBundleExecutable raw "$info") == "Morse Dev" ]] ||
        { echo "Refusing $app: expected Morse Dev (fyi.savi.morse.dev)." >&2; return 1; }
}
