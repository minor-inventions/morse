#!/usr/bin/env bash
# Exercise snapshots and their caller without a check host or a real checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
export HOME="$fixture" TMPDIR="$fixture/tmp" MORSE_CHECK_HOST=fixture
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$TMPDIR" "$fixture/bin" "$fixture/repo/scripts"
cp scripts/{host-lib,on-host}.sh "$fixture/repo/scripts/"
cd "$fixture"
export PATH="$fixture/bin:/usr/bin:/bin"
cat >bin/git <<'STUB'
#!/bin/bash
if [[ $1 == push ]]; then touch "$HOME/sent"; exit 1; fi
if [[ $1 == "${fail:-}" && $2 != --show-toplevel ]]; then exit 2; fi
exec /usr/bin/git "$@"
STUB
printf '#!/bin/bash\nexit 0\n' >bin/ssh
printf '#!/bin/bash\ntouch "$HOME/ran"\n' >bin/just
chmod +x bin/*
cd repo
git init -q
git config user.name Fixture
git config user.email fixture@example.invalid
git add .
git commit -qm initial
# shellcheck source=scripts/host-lib.sh
source scripts/host-lib.sh
[[ $(host_snapshot) == "$(git rev-parse HEAD)" ]]
echo changed >new
snapshot=$(host_snapshot)
[[ $(git show "$snapshot:new") == changed ]]
[[ -z $(git diff --cached --name-only) ]]
for fail in rev-parse read-tree add write-tree commit-tree; do
    export fail
    if bash scripts/on-host.sh install >log 2>&1; then
        echo "ignored $fail failure" >&2
        exit 1
    fi
    grep -q "couldn't snapshot" log
    [[ ! -e $HOME/sent && ! -e $HOME/ran && -z $(ls -A "$TMPDIR") ]]
done
