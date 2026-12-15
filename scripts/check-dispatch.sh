#!/usr/bin/env bash
# `just check` and the pre-push hook start here. It runs scripts/check.sh on the check host
# (another Mac of yours, over SSH) when one is set up and answers, and on this Mac
# otherwise.
#
#   just check                 the working tree as it is, uncommitted changes included
#   just check --commit <sha>  that commit (the pre-push hook passes what's going up)
#   just check --local         on this Mac, never the check host
#
# On this Mac it always runs at background priority, so the Mac stays usable.
#
# Other options (--verbose, --unsigned) go to scripts/check.sh as they are.
#
# The check host is this Mac's own setting, never committed: MORSE_CHECK_HOST in the
# environment, else in ~/.config/morse/check.env. `just check-host-setup <host>` writes it
# after checking the host has what a check needs. Setup: docs/check-host.md.
#
# On the host, commits go into a bare repository at ~/morse-check/repo.git, along with this
# Mac's origin/main, so the guard scripts judge the commit against the same main as here
# (scripts/from-main.sh). scripts/host-lib.sh sends it; scripts/check-host-run.sh checks it
# out in ~/morse-check/worktree and runs scripts/check.sh there.
set -uo pipefail

# All of it in one function, read in full before it starts: bash reads a script as it
# runs, so a checkout or an edit that changes this file mid-check would otherwise break it.
main() {
    local_only=0
    commits=()
    args=()
    while (($#)); do
        case "$1" in
            --local) local_only=1 ;;
            --commit) commits+=("${2:?--commit needs a sha}"); shift ;;
            *) args+=("$1") ;;
        esac
        shift
    done
    asked=(${commits[@]+"${commits[@]}"}) # the commits asked for, not one made below

    root=$(git rev-parse --show-toplevel)
    cd "$root"

    # On this Mac the check runs once, on the working tree, which may not be the commits
    # asked for. Always at background QoS (efficiency cores, throttled disk), so the Mac stays
    # responsive however many sessions check at once; slower than full speed
    # (docs/check-host.md).
    check_local() {
        local c
        for c in ${asked[@]+"${asked[@]}"}; do
            if [[ $(git rev-parse HEAD) != $(git rev-parse "$c^{commit}" 2>/dev/null) ]]; then
                echo "check: on this Mac this checks the working tree at HEAD, not ${c:0:8}"
            elif [[ -n $(git status --porcelain --untracked-files=normal) ]]; then
                echo "check: on this Mac this checks the working tree, uncommitted changes included"
            fi
        done
        # Bash 3.2 (macOS's) calls "${args[@]}" on an empty array unbound under set -u.
        exec taskpolicy -b bash scripts/check.sh ${args[@]+"${args[@]}"}
    }

    if ((local_only)); then
        echo "check: on this Mac at background priority (--local)"
        check_local
    fi

    # shellcheck source=scripts/host-lib.sh
    source scripts/host-lib.sh
    if ! host_find; then
        echo "check: no check host set up (docs/check-host.md), so checking on this Mac at background priority"
        check_local
    fi
    if ! host_answers; then
        echo "check: $host didn't answer (asleep, off or away), so checking on this Mac at background priority"
        check_local
    fi

    # What to check. Without --commit, the working tree as it is.
    if ((${#commits[@]} == 0)); then
        commits=("$(host_snapshot)")
        [[ ${commits[0]} != "$(git rev-parse HEAD)" ]] && echo "check: uncommitted changes included"
    fi

    command="bash scripts/check.sh"
    for arg in ${args[@]+"${args[@]}"}; do command+=" $(printf '%q' "$arg")"; done
    for commit in "${commits[@]}"; do
        commit=$(git rev-parse --verify "$commit^{commit}") || exit 1
        check_remote
    done
    exit 0
}

# Checks $commit on $host, and returns if it passed. Anything else ends the script: a failed
# check exits with its status; a host that can't run it checks on this Mac instead.
check_remote() {
    started=$SECONDS
    if ! host_send "$commit"; then
        echo "check: couldn't send ${commit:0:8} to $host, so checking on this Mac at background priority"
        check_local
    fi
    echo "check: running on $host (${commit:0:8}; --local to run on this Mac)"
    host_run "$command"
    status=$?
    case $status in
        255)
            echo "check: lost $host partway, so checking on this Mac at background priority"
            check_local
            ;;
        75)
            # check.sh exits 0, 1 or 2; 75 is the runner's: the host's own setup failed
            # (signing, Xcode, nobody logged in), not the code.
            echo "check: $host couldn't run the check (above), so checking on this Mac at background priority"
            check_local
            ;;
        *)
            echo "check: ran on $host in $((SECONDS - started))s"
            ((status == 0)) || exit $status
            ;;
    esac
}
main "$@"
