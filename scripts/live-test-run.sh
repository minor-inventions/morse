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

if [[ -z ${MORSE_HOST_OUT:-} ]]; then
    exec .build/live-test "$@"
fi

codesign --force -s "Apple Development" -i fyi.savi.morse.live-test .build/live-test || exit 1

uid=$(id -u)
label=fyi.morse.live-test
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
# Running until launchd says it has exited at least once.
status=""
while [[ -z $status ]]; do
    sleep 1
    info=$(launchctl print "gui/$uid/$label" 2>/dev/null) || break
    if [[ $info != *"state = running"* ]] && [[ $info =~ last\ exit\ code\ =\ ([0-9]+) ]]; then
        status=${BASH_REMATCH[1]}
    fi
done
sleep 1
{ kill "$tailer" && wait "$tailer"; } 2>/dev/null
if [[ $status == 1 ]] && grep -q "needs Accessibility" "$dir/output.log"; then
    echo "live test: grant Accessibility to .build/live-test on $(hostname -s) once: docs/check-host.md, \"Live test\""
fi
exit "${status:-1}"
