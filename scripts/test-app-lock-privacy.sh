#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export HOME="$temp" PATH="$temp:$PATH"
export lock="$HOME/Library/Caches/fyi.savi.morse/app.lock"
printf '#!/bin/bash\necho /mock/worktree\n' >"$temp/git"
printf '#!/bin/bash\nexit 0\n' >"$temp/caffeinate"
cat >"$temp/live-test" <<'MOCK'
#!/bin/bash
set -eu
[[ $1 == TOKEN=private && $2 == "private request" ]]
grep -F '/mock/worktree: live-test' "$lock"/*
if grep -q private "$lock"/*; then exit 1; fi
scripts/app-lock.sh --no-wait false || [[ $? == 75 ]]
MOCK
chmod +x "$temp"/{git,caffeinate,live-test}
scripts/app-lock.sh "$temp/live-test" TOKEN=private 'private request' >"$temp/log" 2>&1
grep -q 'in use by /mock/worktree: live-test' "$temp/log"
mkdir "$lock"
echo "$$" >"$lock/pid"
echo 'old checkout: live-test private request' >"$lock/holder"
scripts/app-lock.sh false --no-wait >>"$temp/log" 2>&1 || [[ $? == 75 ]]
grep -q 'in use by unknown' "$temp/log"
if grep -q private "$temp/log"; then exit 1; fi
