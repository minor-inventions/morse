#!/usr/bin/env bash
# Tests scripts/ci-mtimes.py in scratch repositories: a file's time follows its content, so a
# cached build recompiles exactly what changed.
set -uo pipefail
script="$(cd "$(dirname "$0")" && pwd)/ci-mtimes.py"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git() { command git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
commit() { # dir, unix time, message: commits everything at that time
    git -C "$1" add -A && GIT_COMMITTER_DATE="@$2 +0000" git -C "$1" commit -q -m "$3"
}
stamp() { (cd "$1" && GITHUB_ACTIONS=true python3 "$script"); }
times() { # dir: "path ns" for each tracked file
    (cd "$1" && git ls-files -z | xargs -0 python3 -c 'import os, sys
for f in sys.argv[1:]: print(f, os.lstat(f).st_mtime_ns)')
}
time_of() { times "$1" | sed -n "s|^$2 ||p"; }

fails=0 cases=0
expect() { # description, then a test command
    cases=$((cases + 1))
    "${@:2}" || { echo "ci-mtimes: $1"; fails=$((fails + 1)); }
}

main="$tmp/main"
git init -q -b main "$main"
mkdir -p "$main/Sources"
echo a >"$main/Sources/A.swift"; echo b >"$main/Sources/B.swift"; echo c >"$main/C.swift"
echo old >"$main/Old.swift"
commit "$main" 1000 one
echo b2 >"$main/Sources/B.swift"; git -C "$main" mv Old.swift New.swift
commit "$main" 2000 two
echo a2 >"$main/Sources/A.swift"
commit "$main" 2000 "three, in the same second"

git clone -q "$main" "$tmp/one" && git clone -q "$main" "$tmp/two"
stamp "$tmp/one" >/dev/null && stamp "$tmp/two" >/dev/null
expect "two checkouts of one commit disagree" [ "$(times "$tmp/one")" == "$(times "$tmp/two")" ]
expect "a file changed later isn't newer" [ "$(time_of "$tmp/one" Sources/B.swift)" -gt "$(time_of "$tmp/one" C.swift)" ]
expect "two commits in one second give one time" \
    [ "$(time_of "$tmp/one" Sources/A.swift)" != "$(time_of "$tmp/one" Sources/B.swift)" ]
expect "a renamed file doesn't take the rename's time" \
    [ "$(time_of "$tmp/one" New.swift)" == "$(time_of "$tmp/one" Sources/B.swift)" ]
expect "times aren't the commit's second" [ "$(( $(time_of "$tmp/one" Sources/B.swift) / 1000000000 ))" == 2000 ]

# A pull request's test merge: only what the pull request changed gets a new time.
git -C "$main" checkout -q -b feature HEAD~1
echo b3 >"$main/Sources/B.swift"
commit "$main" 3000 feature
git -C "$main" checkout -q main
git clone -q "$main" "$tmp/merge"
git -C "$tmp/merge" fetch -q origin feature
GIT_COMMITTER_DATE="@4000 +0000" git -C "$tmp/merge" merge -q --no-ff -m merge FETCH_HEAD
stamp "$tmp/merge" >/dev/null
expect "the merge moved a file the pull request didn't change" \
    [ "$(time_of "$tmp/merge" Sources/A.swift)" == "$(time_of "$tmp/one" Sources/A.swift)" ]
expect "the merge kept the old time of a file the pull request changed" \
    [ "$(( $(time_of "$tmp/merge" Sources/B.swift) / 1000000000 ))" == 4000 ]

git clone -q --depth 1 "file://$main" "$tmp/shallow"
expect "a shallow checkout was stamped" bash -c "! (cd '$tmp/shallow' && GITHUB_ACTIONS=true python3 '$script') 2>/dev/null"
expect "it ran outside CI" bash -c "! (cd '$tmp/one' && env -u GITHUB_ACTIONS python3 '$script') 2>/dev/null"

((fails)) && exit 1
echo "ci-mtimes: $cases cases pass"
