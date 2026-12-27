#!/usr/bin/env bash
# Runs on the check host, sent over SSH by scripts/on-host.sh (it isn't run from
# the host's own copy of the repo):
#   check-host-run.sh <dir under home> <id> <commit> <caller's Xcode> <caller's worktree> <command>
#
# Checks <commit> out in one worktree, ~/<dir>/worktree (under home: EditorProjectTests
# needs that), and runs <command> (a shell string: `just _run-here`, `just _install-here`…)
# there at normal priority, in your login session on the host (for the signing key and the
# screen, below) and keeping the host awake. $MORSE_HOST_OUT is ~/<dir>/out/<id>, a folder
# the command can leave files in for the caller to copy (scripts/host-lib.sh, host_fetch). The worktree is kept, so
# builds are incremental and packages aren't fetched again; each run resets it to exactly
# <commit> first, removing every untracked file except ignored build products.
#
# One check at a time: a second one waits for the first, saying whose it is, rather than
# sharing the worktree and the caches or slowing both down.
#
# Exits with the command's status, or 75 when the host itself can't run it (another Xcode,
# nobody logged in, signing), so the caller can run it elsewhere.
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

dir=$1 id=$2 commit=$3 caller_xcode=$4 who=$5 command=$6
base="$HOME/$dir"
repo="$base/repo.git"
slot="$base/worktree"
lock="$base/lock"
host=$(hostname -s)

cd "$repo" || exit 75

# Another Xcode can compile or format the same code differently, so a pass here would not
# mean a pass there.
xcode=$(xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')
if [[ $xcode != "$caller_xcode" ]]; then
    echo "check host: $host has ${xcode:-no Xcode}, the Mac checking has $caller_xcode. Install the same one there (just check-host-setup)."
    exit 75
fi

# Keep the guard outside the replaceable directory. flock belongs to the open file
# description shared with this shell and is released on close, even after a crash.
guard() {
    exec 9>>"$base/lock.guard" || return 1
    python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'
}

job_label=""
owned=0
cleanup() {
    [[ -n $job_label ]] && launchctl bootout "gui/$(id -u)/$job_label" 2>/dev/null
    git -C "$repo" update-ref -d "refs/check/$id" 2>/dev/null
    if ((owned)) && guard; then
        rm -rf "$lock"
        exec 9>&-
    fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

# Wait for any check already running. The lock is a folder (mkdir is atomic) holding the
# runner's pid, the host's boot time and whose check it is. A lock whose runner is gone
# (killed, or from before a restart, when its pid may belong to something else now) is
# stale. Serialize inspection, takeover and publication so a delayed waiter can
# never act on an earlier owner's pid. Release the guard before waiting on stdin.
boot=$(sysctl -n kern.boottime | sed 's/.*sec = \([0-9]*\).*/\1/') || exit 75
waiting_for=""
while true; do
    guard || exit 75
    if [[ -d $lock ]]; then
        holder=$(cat "$lock/pid" 2>/dev/null)
        holder_boot=$(cat "$lock/boot" 2>/dev/null)
        if [[ -n $holder ]]; then
            if [[ $holder_boot != "$boot" ]] || ! kill -0 "$holder" 2>/dev/null; then
                rm -rf "$lock" || exit 75
            fi
        elif [[ -n $(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null) ]]; then
            rm -rf "$lock" || exit 75 # died before writing its pid
        fi
    fi
    if [[ ! -d $lock ]]; then
        mkdir "$lock" || exit 75
        echo "$boot" >"$lock/boot" &&
            echo $$ >"$lock/pid" &&
            echo "$who" >"$lock/who" || exit 75
        exec 9>&-
        owned=1
        break
    fi
    owner=$(cat "$lock/who" 2>/dev/null)
    exec 9>&-
    if [[ -n $owner && $owner != "$waiting_for" ]]; then
        echo "check host: waiting for $owner's check on $host"
        waiting_for=$owner
    fi
    waited=$SECONDS
    if ! read -r -t 5 _ && ((SECONDS - waited < 3)); then exit 130; fi
done
# A runner that was killed outright may have left its check running.
launchctl bootout "gui/$(id -u)/fyi.savi.morse.check" 2>/dev/null

# Exactly <commit>: tracked files as committed, untracked files gone, ignored build
# products (.build, Morse.xcodeproj) kept for an incremental build. Housekeeping first:
# refs of runs that died a day ago or more (a run deletes its own when it ends), and
# worktrees whose folder is gone.
now=$(date +%s)
git for-each-ref --format='%(refname)' refs/check/ | while read -r ref; do
    started=${ref#refs/check/}
    started=${started%%-*}
    [[ $started =~ ^[0-9]+$ ]] && ((now - started > 86400)) && git update-ref -d "$ref"
done
git worktree prune
find "$base/out" -mindepth 1 -maxdepth 1 -mtime +1 -exec rm -rf {} + 2>/dev/null
if [[ -e $slot/.git ]]; then
    git -C "$slot" checkout -q --detach --force "$commit" && git -C "$slot" clean -ffdq || exit 75
else
    rm -rf "$slot"
    git worktree add -q --detach "$slot" "$commit" || exit 75
fi

cd "$slot" || exit 75

# The check runs in your login (Aqua) session on the host, as a short-lived launchd job,
# not in this SSH session: SSH sessions can't use the login keychain ("User interaction is
# not allowed"), so codesign fails there. That needs you logged in on the host.
uid=$(id -u)
if ! launchctl print "gui/$uid" >/dev/null 2>&1; then
    echo "check host: nobody is logged in on $host, so the signing key can't be used"
    exit 75
fi
label=fyi.savi.morse.check
log="$lock/output.log"
status_file="$lock/status"
plist="$lock/job.plist"
: >"$log"
out="$base/out/$id"
mkdir -p "$out"
script="cd $(printf '%q' "$slot") && export MORSE_HOST_OUT=$(printf '%q' "$out") && caffeinate -i bash -c $(printf '%q' "$command")"
script="($script) >>$(printf '%q' "$log") 2>&1; echo \$? >$(printf '%q' "$status_file")"
plutil -create xml1 "$plist" &&
    plutil -insert Label -string "$label" "$plist" &&
    plutil -insert ProgramArguments -array "$plist" &&
    plutil -insert ProgramArguments -string /bin/bash -append "$plist" &&
    plutil -insert ProgramArguments -string -c -append "$plist" &&
    plutil -insert ProgramArguments -string "$script" -append "$plist" &&
    plutil -insert EnvironmentVariables -dictionary "$plist" &&
    plutil -insert EnvironmentVariables.PATH -string "$PATH" "$plist" &&
    plutil -insert RunAtLoad -bool true "$plist" || exit 75
launchctl bootout "gui/$uid/$label" 2>/dev/null
launchctl bootstrap "gui/$uid" "$plist" || exit 75
job_label=$label

# Stream the output until the job writes its status. The caller keeps our stdin open while
# it waits; when it closes (the caller is gone) the job is stopped. Stopping a launchd job
# also stops everything it started.
tail -n +1 -f "$log" &
tailer=$!
exec 3<&0 </dev/null
(
    cat >/dev/null
    launchctl bootout "gui/$uid/$label" 2>/dev/null
    echo 143 >"$status_file"
) <&3 2>/dev/null &
watcher=$!
while [[ ! -s $status_file ]]; do sleep 1; done
sleep 1
pkill -P "$watcher" 2>/dev/null # its cat, which holds ssh's stdin
kill "$tailer" "$watcher" 2>/dev/null
wait "$tailer" "$watcher" 2>/dev/null
status=$(cat "$status_file")
[[ $status =~ ^[0-9]+$ ]] || status=1

rmdir "$out" 2>/dev/null # nothing left for the caller

# A build that failed because codesign couldn't use the signing key is the host's problem,
# not the commit's. The command's own output says so, or a check's build log does.
signing='errSecInternalComponent|User interaction is not allowed|The specified item could not be found in the keychain'
if ((status != 0)); then
    build_log=""
    [[ -n $(find .build/check/build.log -newer "$plist" 2>/dev/null) ]] && build_log=.build/check/build.log
    if grep -qE "$signing" "$log" $build_log 2>/dev/null; then
        echo "check host: codesign couldn't use the signing key on $host."
        echo "  Fix it once on that Mac: docs/check-host.md, \"Signing\"."
        exit 75
    fi
fi
exit "$status"
