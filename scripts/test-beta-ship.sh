#!/usr/bin/env bash
# No network. Checks which merges to main ship a beta (scripts/beta-ship.sh).
set -euo pipefail
ship=$(cd "$(dirname "$0")" && pwd)/beta-ship.sh
repo=$(mktemp -d "${TMPDIR:-/tmp}/beta-ship.XXXXXX")
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git -c init.templateDir= init -q -b main
git config user.email test@example.com
git config user.name test
git config commit.gpgsign false
git config core.hooksPath /dev/null
commit() { mkdir -p "$(dirname "$1")"; echo "$RANDOM" >> "$1"; git add "$1"; git commit -qm "$1"; git rev-parse HEAD; }
c1=$(commit App/a.swift)   # 1 commit in its history
c2=$(commit docs/guide.md) # 2
c3=$(commit App/b.swift)   # 3
c4=$(commit README.md)     # 4
git switch -qc side
s1=$(commit Packages/x.swift)
git switch -q main
git merge -q --no-ff -m merge side
c5=$(git rev-parse HEAD)   # 6: the merge brings x.swift
git switch -qc wide "$c4"
for i in $(seq 1 3000); do echo "$i" > "App/wide$i.swift"; done
git add App && git commit -qm wide
wide=$(git rev-parse HEAD)  # more changed files than a pipe holds
git switch -qc elsewhere "$c4"
off=$(commit App/c.swift)
git switch -qc nested "$c4"
notes=$(commit App/Notes/README.md)
phone=$(commit iPhone/Sources/MorsePhone.swift)
shared=$(commit Packages/MorseShared/Sources/MorseSafety/ConsequentialLabel.swift)
checks=$(commit .github/workflows/checks.yml)
harness=$(commit scripts/live-test/main.swift)
setup=$(commit scripts/ci-setup.sh)
beta=$(commit .github/workflows/beta.yml)
unknown=$(commit scripts/future.sh)
git switch -q main

expect() {
    local want=$1; shift
    local got
    got=$("$ship" "$@" 2>/dev/null)
    [[ "$got" == "ship=$want" ]] || { echo "beta-ship $*: expected ship=$want, got '$got'"; exit 1; }
}
expect true  "$c3" "$c4"            # no beta yet
expect true  "$c3" "$c4" 2          # the app changed since beta 2
expect false "$c4" "$c4" 3          # only README.md since beta 3
expect false "$c2" "$c4" 1          # c3 changes the app later, so it ships
expect false "$c3" "$c4" 4          # beta 4 is newer than c3
expect true  "$c5" main 5            # beta 5 sits inside a merge, not on main's first parents
expect false "$off" main            # not on main
expect true  "$c5" main 4           # a merged pull request changed the app
expect false "$c4" main 4           # the merge after it ships instead
expect false "$harness" "$harness" 7
expect true "$shared" "$harness" 4  # later CI changes do not supersede an app change
expect true "$checks" "$harness" 4  # still ship any app change missing from the feed
expect true "$setup" "$setup" 9
expect true "$beta" "$beta" 10
expect true "$unknown" "$unknown" 11
for _ in 1 2 3; do expect true "$wide" wide 4; done
expect false "$phone" "$phone" 4   # iPhone-only changes do not ship the Mac app
expect true  "$shared" "$shared" 4 # shared code ships on Mac
expect false "$notes" "$notes" 4      # Markdown anywhere doesn't count
if "$ship" "$c4" "$c4" abc >/dev/null 2>&1; then echo "beta-ship accepted a bad beta number"; exit 1; fi
if "$ship" "$c4" "$c4" 9 >/dev/null 2>&1; then echo "beta-ship shipped below a newer published beta"; exit 1; fi
: "$c1" "$s1"
linux=$(commit Omarchy/app/main.blood)
both=$(commit Core/words.blood)
mac=$(commit App/New.swift)
version=$(commit VERSION)
expect false "$linux" "$linux" 6
expect true "$both" "$mac" 7 omarchy
expect false "$mac" "$mac" 8 omarchy
expect false "$c4" "$c4" 3 omarchy
expect true "$linux" "$linux" 6 omarchy
expect true "$version" "$version" 9 omarchy
expect true "$version" "$version" 9
starter=$(commit Packages/MorseKit/Sources/MorseDictation/Resources/starter-words.txt)
expect true "$starter" "$starter" 10 omarchy
expect true "$starter" "$starter" 10
for file in beta-ship.sh release-paths.sh release-notes.sh test-beta-ship.sh; do
    routing=$(commit "scripts/$file")     # deciding what ships doesn't change either app
done
expect false "$routing" "$routing" 11
expect false "$routing" "$routing" 11 omarchy
notes=$(dirname "$ship")/release-notes.sh
"$notes" omarchy HEAD > notes
grep -q '^Shared$' notes
grep -q '^Omarchy$' notes
grep -q 'Core/words.blood' notes
! grep -q 'App/New.swift' notes || exit 1
echo "beta-ship: routing and notes passed"
