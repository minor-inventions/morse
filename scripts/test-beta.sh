#!/usr/bin/env bash
# No credentials or network. Exercise the release entry points and version policy.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/release-version.sh
version_fields 0.4.0-beta.220 220
[[ "$short_version" == 0.4.0 && "$build" == 220.1 && "$beta_number" == 220 ]]
# Every build is a beta: a stable release is one published again (ADR 0083).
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
expect="Give a beta version" reject 0.4.0 --beta-sign
GITHUB_REF=refs/heads/feature reject 0.4.0-beta.1 --beta-sign
GITHUB_EVENT_NAME=pull_request_target reject 0.4.0-beta.1 --beta-sign
GITHUB_EVENT_NAME=push reject 0.4.0-beta.1 --beta-archive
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
expect="Requires a requested run" GITHUB_EVENT_NAME=push promote_rejects 0.4.0-beta.1 /dev/null
expect="Requires a requested run" GITHUB_REF=refs/heads/feature promote_rejects 0.4.0-beta.1 /dev/null
expect="Requires a requested run" GITHUB_EVENT_NAME=workflow_run promote_rejects 0.4.0-beta.1 /dev/null
python3 scripts/test-beta-publish.py
scripts/test-beta-ship.sh
