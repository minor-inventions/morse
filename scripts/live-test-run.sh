#!/usr/bin/env bash
# live-test-run.sh <Morse.app> [live-test options...]: runs .build/live-test. Run it
# through app-lock.sh; `just live-test` does.
#
# Here, it runs as a child of your terminal, which has Accessibility. On the check host
# ($MORSE_HOST_OUT set, scripts/check-host-run.sh) there's no terminal: it runs as its own
# launchd job in your login session, signed with your Apple Development identity as
# fyi.savi.morse.live-test, so macOS asks Accessibility of it, and a grant outlasts rebuilds.
# Grant it once on the host: docs/check-host.md, "Live test".
set -uo pipefail

if [[ ${2:-} == --planner-benchmark ]]; then
    app=$1
    shift
    . "$(dirname "$0")/dev-app.sh"
    require_dev_app "$app" || exit 1
    [[ $app == */Debug/* ]] || { echo "Planner benchmarks require Debug Morse Dev."; exit 1; }
    if pgrep -x 'Morse Dev' >/dev/null; then
        echo "Morse Dev is already running. Quit Dev before benchmarking to avoid simultaneous sign-in refreshes."
        exit 1
    fi
    exec env MORSE_LIVE_TEST=1 NSUnbufferedIO=YES "$app/Contents/MacOS/Morse Dev" "$@"
fi

if [[ -z ${MORSE_HOST_OUT:-} ]]; then
    exec .build/live-test "$@"
fi

# The first Apple Development identity: by its hash, as a name can match several.
identity=$(security find-identity -v -p codesigning | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "Apple Development: .*/\1/p' | head -1)
codesign --force -s "${identity:?no Apple Development identity on $(hostname -s)}" -i fyi.savi.morse.live-test .build/live-test || exit 1

uid=$(id -u)
label=fyi.savi.morse.live-test
dir=$(mktemp -d "$MORSE_HOST_OUT/live-test-job.XXXXXX")
plist="$dir/job.plist"
plutil -create xml1 "$plist" &&
    plutil -insert Label -string "$label" "$plist" &&
    plutil -insert ProgramArguments -array "$plist" &&
    plutil -insert ProgramArguments -string "$PWD/.build/live-test" -append "$plist" &&
    plutil -insert WorkingDirectory -string "$PWD" "$plist" &&
    plutil -insert StandardOutPath -string "$dir/output.log" "$plist" &&
    plutil -insert StandardErrorPath -string "$dir/output.log" "$plist" &&
    plutil -insert EnvironmentVariables -dictionary "$plist" &&
    plutil -insert EnvironmentVariables.PATH -string "$PATH" "$plist" &&
    plutil -insert RunAtLoad -bool true "$plist" || exit 1
for arg in "$@"; do plutil -insert ProgramArguments -string "$arg" -append "$plist" || exit 1; done
: >"$dir/output.log"

launchctl bootout "gui/$uid/$label" 2>/dev/null
trap 'launchctl bootout "gui/$uid/$label" 2>/dev/null; rm -rf "$dir"' EXIT
launchctl bootstrap "gui/$uid" "$plist" || exit 1
tail -n +1 -f "$dir/output.log" &
tailer=$!
# Running until launchd says it ran and isn't running now: an exit code, or a signal.
status=""
while [[ -z $status ]]; do
    sleep 1
    info=$(launchctl print "gui/$uid/$label" 2>/dev/null) || { status=1; break; }
    [[ $info == *"state = running"* ]] && continue
    if [[ $info =~ last\ exit\ code\ =\ ([0-9]+) ]]; then
        status=${BASH_REMATCH[1]}
    elif [[ $info =~ runs\ =\ [1-9] ]]; then
        status=1 # ended by a signal
    fi
done
sleep 1
{ kill "$tailer" && wait "$tailer"; } 2>/dev/null
if [[ $status == 1 ]] && grep -q "needs Accessibility" "$dir/output.log"; then
    echo "live test: grant Accessibility to .build/live-test on $(hostname -s) once: docs/check-host.md, \"Live test\""
fi
exit "${status:-1}"
