#!/usr/bin/env bash
# No credentials or network. Exercise the release entry points and version policy.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/release-version.sh
version_fields 0.4.0-beta.220 220
[[ "$short_version" == 0.4.0 && "$build" == 220.1 && "$beta_number" == 220 ]]
version_fields 0.4.0 220
[[ "$build" == 220.99 && -z "$beta_number" ]]
for v in 0.4.0-beta.0 0.4.0-beta.01 0.4.0-rc.1 0.4.0-beta.1/.. 0.4 0.4.0-beta.; do
    if version_fields "$v" 220; then echo "Accepted invalid version $v"; exit 1; fi
done
reject() {
    local result
    if result=$(scripts/release.sh "$@" 2>&1) || [[ "$result" != *"Requires a beta on GitHub main"* ]]; then
        echo "Missing CI guard for $*"; exit 1
    fi
}
export GITHUB_ACTIONS=true GITHUB_REPOSITORY=minor-inventions/morse GITHUB_SHA
GITHUB_SHA="$(git rev-parse HEAD)"
export GITHUB_EVENT_NAME=workflow_dispatch GITHUB_REF=refs/heads/main
reject 0.4.0 --beta-sign
GITHUB_REF=refs/heads/feature reject 0.4.0-beta.1 --beta-sign
GITHUB_EVENT_NAME=pull_request_target reject 0.4.0-beta.1 --beta-sign
GITHUB_EVENT_NAME=push reject 0.4.0-beta.1 --beta-archive
GITHUB_REPOSITORY=other/morse reject 0.4.0-beta.1 --beta-archive
GITHUB_SHA=wrong reject 0.4.0-beta.1 --beta-sign
reject 0.4.0-beta.1 --dry-run --beta-sign
python3 scripts/test-beta-publish.py

# The runner cleanup (ADR 0067), against a stand-in for `security` that keeps a search list
# in a file: leftover beta keychains go, Savi's release keychain and the login one stay.
fake=$(mktemp -d)
trap 'rm -rf "$fake"' EXIT
mkdir -p "$fake/bin" "$fake/tmp/morse-release.abc123" "$fake/work/.git" "$fake/work/.build" "$fake/work/Morse.xcodeproj"
: >"$fake/tmp/morse-release.abc123/beta.keychain-db"
cat >"$fake/bin/security" <<'SH'
#!/usr/bin/env bash
list="$FAKE/list"
case "$1 $2" in
    "list-keychains -d")
        if [[ ${4:-} == -s ]]; then shift 4; printf '    "%s"\n' "$@" >"$list"; else cat "$list"; fi ;;
    "delete-keychain "*)
        [[ -f $2 ]] || exit 50
        rm -f "$2"; grep -vF "\"$2\"" "$list" >"$list.new"; mv "$list.new" "$list" ;;
esac
SH
chmod +x "$fake/bin/security"
printf '    "%s"\n' "$HOME/Library/Keychains/login.keychain-db" \
    "$HOME/Library/Keychains/morse-release.keychain-db" \
    "$fake/tmp/morse-release.abc123/beta.keychain-db" \
    "/gone/morse-release.zzz999/beta.keychain-db" >"$fake/list"
FAKE=$fake PATH="$fake/bin:$PATH" RUNNER_TEMP="$fake/tmp" GITHUB_WORKSPACE="$fake/work" \
    scripts/beta-runner-clean.sh >/dev/null
[[ "$(grep -c . "$fake/list")" == 2 ]] && grep -q 'Keychains/morse-release.keychain-db' "$fake/list" &&
    ! grep -q beta.keychain-db "$fake/list" || { echo "Runner cleanup left the wrong keychains"; cat "$fake/list"; exit 1; }
[[ ! -e $fake/tmp/morse-release.abc123 && ! -e $fake/work/.build && ! -e $fake/work/Morse.xcodeproj && -d $fake/work/.git ]] ||
    { echo "Runner cleanup left files behind"; exit 1; }
echo "beta runner cleanup: ok"

scripts/test-beta-runner-setup.sh
