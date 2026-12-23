#!/usr/bin/env bash
# No credentials or network. Exercise the release entry points and version policy.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/release-version.sh
version_fields 0.4.0-beta.220 220
[[ "$short_version" == 0.4.0 && "$build" == 220.1 && "$beta_number" == 220 ]]
version_fields 0.4.0-development.220 220
[[ "$channel" == development && "$short_version" == 0.4.0 && "$build" == 220.2 ]]
for v in 0.4.0 0.4.0-beta.0 0.4.0-beta.01 0.4.0-rc.1 0.4.0-beta.1/.. 0.4 0.4.0-beta.; do
    if version_fields "$v" 220; then echo "Accepted invalid version $v"; exit 1; fi
done
reject() {
    local result
    if result=$(scripts/release.sh "$@" 2>&1) || [[ "$result" != *"${expect:-Requires a beta on GitHub main}"* ]]; then
        echo "Missing CI guard for $*"; exit 1
    fi
}
expect="Betas build on GitHub" reject 0.4.0-beta.1
expect="Choose one of" reject 0.4.0-beta.1 --dry-run --beta-sign
export GITHUB_ACTIONS=true GITHUB_REPOSITORY=minor-inventions/morse GITHUB_SHA
GITHUB_SHA="$(git rev-parse HEAD)"
export GITHUB_EVENT_NAME=workflow_dispatch GITHUB_REF=refs/heads/main
expect="Development requires" GITHUB_EVENT_NAME=push reject 0.4.0-development.220 --beta-sign
expect="Give a beta version" reject 0.4.0 --beta-sign
GITHUB_REF=refs/heads/feature reject 0.4.0-beta.1 --beta-sign
GITHUB_EVENT_NAME=pull_request_target reject 0.4.0-beta.1 --beta-sign
GITHUB_EVENT_NAME=workflow_run reject 0.4.0-beta.1 --beta-archive
GITHUB_EVENT_NAME=pull_request reject 0.4.0-beta.1 --beta-sign
GITHUB_REPOSITORY=other/morse reject 0.4.0-beta.1 --beta-archive
GITHUB_SHA=wrong reject 0.4.0-beta.1 --beta-sign
promote_rejects() {
    local result
    if result=$(scripts/promote.sh "$@" 2>&1) || [[ "$result" != *"$expect"* ]]; then
        echo "Missing promote guard for $*"; exit 1
    fi
}
expect="Give a beta like" promote_rejects 0.4.0 /dev/null
expect="Give a beta like" promote_rejects 0.4.0-development.220 /dev/null
expect="Requires a requested run" GITHUB_EVENT_NAME=push promote_rejects 0.4.0-beta.1 /dev/null
expect="Requires a requested run" GITHUB_REF=refs/heads/feature promote_rejects 0.4.0-beta.1 /dev/null
expect="Requires a requested run" GITHUB_EVENT_NAME=workflow_run promote_rejects 0.4.0-beta.1 /dev/null
# A development build (Morse Dev, fyi.savi.morse.dev) never ships: ADR 0088.
. scripts/release-identity.sh
fake=$(mktemp -d "${TMPDIR:-/tmp}/morse-identity.XXXXXX")
trap 'rm -rf "$fake"' EXIT
fake_app() {  # fake_app <folder name> <bundle id> <name>
    local info="$fake/$1/Contents/Info.plist"
    mkdir -p "$(dirname "$info")"
    plutil -create xml1 "$info"
    plutil -insert CFBundleIdentifier -string "$2" "$info"
    for key in CFBundleName CFBundleDisplayName CFBundleExecutable; do plutil -insert "$key" -string "$3" "$info"; done
    echo "$fake/$1"
}
release_identity "$(fake_app Morse.app fyi.savi.morse Morse)" || { echo "Release guard refused a release bundle"; exit 1; }
refuses() {  # refuses <expected words> <app>
    local why
    if why=$(release_identity "$2") || [[ "$why" != *"$1"* ]]; then
        echo "Release guard shipped $2 (${why:-no reason})"; exit 1
    fi
}
refuses "not Morse.app" "$(fake_app "Morse Dev.app" fyi.savi.morse.dev "Morse Dev")"
refuses "Bundle id is fyi.savi.morse.dev" "$(fake_app dev-id/Morse.app fyi.savi.morse.dev Morse)"
refuses "is Morse Dev, not Morse:" "$(fake_app dev-name/Morse.app fyi.savi.morse "Morse Dev")"
# And what project.yml builds by default is Morse Dev: only release.sh names Morse.
grep -q '^    MORSE_BUNDLE_ID: fyi.savi.morse.dev$' project.yml || { echo "project.yml's default build isn't Morse Dev"; exit 1; }
python3 scripts/test-beta-publish.py
scripts/test-beta-ship.sh

# Exercise the post-publication hook without GitHub credentials or network access.
cat > "$fake/gh" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == 'workflow run update-morse.yml --repo minor-inventions/homebrew-tap --ref main' ]] || exit 1
echo dispatched
exit "${dispatch_status:-0}"
STUB
chmod +x "$fake/gh"
export PATH="$fake:$PATH"
[[ "$(GH_TOKEN='' bash scripts/notify-homebrew.sh)" == ::warning::* ]]
[[ "$(GH_TOKEN='test' bash scripts/notify-homebrew.sh)" == dispatched ]]
[[ "$(dispatch_status=1 GH_TOKEN='test' bash scripts/notify-homebrew.sh)" == *::warning::* ]]
echo "Homebrew notifications: 3 cases pass"
