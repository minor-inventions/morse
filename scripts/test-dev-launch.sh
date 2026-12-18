#!/usr/bin/env bash
# Launch helpers must reject the wrong bundle BEFORE signalling any process or replacing an app.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export calls="$temp/calls"
for command in pkill pgrep open cp rm just mv; do
    printf '#!/bin/bash\necho "$0 $*" >>"$calls"\nexit 1\n' >"$temp/$command"
done
cat >"$temp/plutil" <<'PLIST'
#!/bin/bash
case $2 in
    CFBundleIdentifier)
        if [[ $4 == */installed/* ]]; then echo fyi.savi.morse; else echo "$bundle"; fi ;;
    CFBundleExecutable) echo "$executable" ;;
    *) exit 1 ;;
esac
PLIST
chmod +x "$temp"/*
export bundle executable
refuse() {
    local helper=$1 name=$2
    bundle=$3 executable=$4
    if PATH="$temp:$PATH" "scripts/$helper.sh" "$temp/$name.app" "$temp" >"$temp/log" 2>&1 ||
        [[ -f $calls ]] || ! grep -q 'expected Morse Dev' "$temp/log"; then
        echo "$helper did not safely refuse $name ($bundle, $executable)"
        exit 1
    fi
}
for helper in relaunch snapshots install-app; do
    refuse "$helper" Morse fyi.savi.morse Morse
    refuse "$helper" "Morse Dev" fyi.savi.morse Morse
    refuse "$helper" "Morse Dev" fyi.savi.morse.dev Morse
    refuse "$helper" Morse fyi.savi.morse.dev "Morse Dev"
done

# An installed release renamed to Morse Dev.app is still a release. Redirect
# the entire install into a test directory and stub every modifying command.
mkdir -p "$temp/installed/Morse Dev.app"
cp scripts/dev-app.sh "$temp/"
sed "s|/Applications|$temp/installed|g" scripts/install-app.sh >"$temp/install.sh"
bundle=fyi.savi.morse.dev executable="Morse Dev"
if PATH="$temp:$PATH" bash "$temp/install.sh" "$temp/Morse Dev.app" >"$temp/log" 2>&1 ||
    [[ -f $calls ]] || ! grep -q 'expected Morse Dev' "$temp/log"; then
    echo "install would replace a renamed release"
    exit 1
fi

# An interrupted copy must leave the previous Dev intact and running.
mkdir -p "$temp/retry/Morse Dev.app"
sed "s|/Applications|$temp/retry|g" scripts/install-app.sh >"$temp/install.sh"
if PATH="$temp:$PATH" bash "$temp/install.sh" "$temp/Morse Dev.app" >"$temp/log" 2>&1 ||
    ! grep -q "^$temp/cp " "$calls" || grep -Eq "/(pkill|mv|open) |rm -rf $temp/retry/Morse Dev.app" "$calls"; then
    echo "install touched the old Dev before the new copy was ready"
    exit 1
fi

# Refuse before scoreboard can run paid evaluations or build a live app.
: >"$calls"
printf '#!/bin/bash\n[[ $* == "-x Morse" ]]\n' >"$temp/pgrep"
if PATH="$temp:$PATH" bash scripts/scoreboard.sh --live --cleanup --out "$temp/results" >"$temp/log" 2>&1 ||
    [[ -s $calls || -d $temp/results ]] || ! grep -q 'Installed Morse is running' "$temp/log"; then
    echo "live scoreboard did not refuse before setup"
    exit 1
fi

# A valid Dev still relaunches, with capture arguments intact. All process tools are stubs.
printf '#!/bin/bash\nexit 0\n' >"$temp/lsappinfo"
chmod +x "$temp/lsappinfo"
sed 's/exit 1/exit 0/' "$temp/pkill" >"$temp/open"
bundle=fyi.savi.morse.dev executable="Morse Dev"
PATH="$temp:$PATH" scripts/relaunch.sh "$temp/Morse Dev.app" MORSE_SNAPSHOTS=shots MORSE_SNAPSHOT_FILM=only
grep -Fx "$temp/pkill -x Morse Dev" "$calls"
grep -Fx "$temp/open -g --env MORSE_SNAPSHOTS=shots --env MORSE_SNAPSHOT_FILM=only $temp/Morse Dev.app" "$calls"

# Exercise each runner's first action with a synthetic running release. Compile
# only the preflight so a regression cannot reach the clipboard or post a key.
cat >"$temp/Running.swift" <<'SWIFT'
enum NSRunningApplication {
    static func runningApplications(withBundleIdentifier id: String) -> [Int] {
        id == "fyi.savi.morse" ? [1] : []
    }
}
SWIFT
sed 's/^import AppKit$/import Foundation/' scripts/live-test/AppUnderTest.swift >"$temp/AppUnderTest.swift"
for runner in live-test live-do; do
    first=$(grep -Ev '^(//|import |[[:space:]]*$)' "scripts/$runner/main.swift" | sed -n '1p')
    [[ $first == 'AppUnderTest.requireExclusive()' ]] || { echo "$runner must check first"; exit 1; }
done
echo "$first" >"$temp/main.swift"
swiftc "$temp/Running.swift" "$temp/AppUnderTest.swift" "$temp/main.swift" -o "$temp/preflight"
if "$temp/preflight" >"$temp/out" || ! grep -q 'Installed Morse is running' "$temp/out"; then
    echo "Live preflight did not stop before setup"
    exit 1
fi
