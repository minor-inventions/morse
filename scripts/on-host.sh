#!/usr/bin/env bash
# on-host.sh <run|snapshots|live-test|install> [--here] [args...]: `just run`, `snapshots`,
# `live-test` and `install` start here. They build and drive the app on the check host
# (another Mac of yours, docs/check-host.md) when one is set up and answers, so this Mac
# stays usable, and here otherwise, saying so in one line. `--here` always runs here.
#
#   run        builds and opens Morse on the host, in your login session there
#   snapshots  takes them on the host and copies the PNGs back into <folder> here
#   live-test  runs on the host; `--json <file>` is copied back to <file> here
#   install    builds Release once on the host, installs it there and here: the same build,
#              the same binary. A Mac that doesn't answer is skipped, in one line.
#
# On the host it runs in ~/morse-check/worktree at the working tree as it is here, one
# thing at a time with checks (scripts/host-lib.sh, scripts/check-host-run.sh).
set -uo pipefail

main() {
    recipe=${1:?usage: on-host.sh <run|snapshots|live-test|install> [--here] [args...]}
    shift
    here=0
    args=()
    for arg in "$@"; do
        if [[ $arg == --here ]]; then here=1; else args+=("$arg"); fi
    done

    root=$(git rev-parse --show-toplevel) || exit 1
    cd "$root" || exit 1
    # shellcheck source=scripts/host-lib.sh
    source scripts/host-lib.sh

    if ((here)); then
        run_here
    fi
    if ! host_find; then
        run_here # no check host: as before, without a line about it
    fi
    if ! host_answers; then
        if [[ $recipe == install ]]; then
            echo "install: skipping $host, which didn't answer (asleep, off or away); building and installing on this Mac only"
        else
            echo "$recipe: $host didn't answer (asleep, off or away), so running on this Mac"
        fi
        run_here
    fi
    commit=$(host_snapshot) || {
        echo "$recipe: couldn't snapshot the working tree. Nothing sent to $host." >&2
        exit 1
    }
    if ! host_send "$commit"; then
        echo "$recipe: couldn't send the working tree to $host, so running on this Mac"
        run_here
    fi

    # The command for the host, and what to copy back after.
    fetch_from="" fetch_to=""
    case $recipe in
        run) command="just _run-here$(quote ${args[@]+"${args[@]}"})" ;;
        snapshots)
            fetch_to=${args[0]:?usage: just snapshots <folder> [NAME=VALUE...]}
            fetch_from=snapshots/
            # MORSE_SNAPSHOT_* settings from the environment go along. A path in this
            # checkout becomes the same path in the host's; one outside it isn't there.
            local env
            env=$(snapshot_env) || {
                echo "snapshots: a MORSE_SNAPSHOT_* path is outside this checkout, so running on this Mac"
                run_here
            }
            command="${env}just _snapshots-here \"\$MORSE_HOST_OUT/snapshots\"$(quote "${args[@]:1}")"
            ;;
        live-test)
            command="just _live-test-here"
            local i
            for ((i = 0; i < ${#args[@]}; i++)); do
                if [[ ${args[i]} == --json ]] && ((i + 1 < ${#args[@]})); then
                    fetch_to=${args[i + 1]}
                    i=$((i + 1))
                elif [[ ${args[i]} == --json=* ]]; then
                    fetch_to=${args[i]#--json=}
                else
                    command+=$(quote "${args[i]}")
                    continue
                fi
                fetch_from=live-test.json
                command+=' --json "$MORSE_HOST_OUT/live-test.json"'
            done
            ;;
        install)
            # Build, keep a copy for this Mac, then install there. The host's install is
            # recorded, not fatal: this Mac still gets the build if it fails there.
            command="just _install-build && ditto \".build/xcode-release/Build/Products/Release/Morse Dev.app\" \"\$MORSE_HOST_OUT/release/Morse Dev.app\" && { just _install-app \".build/xcode-release/Build/Products/Release/Morse Dev.app\"$(quote ${args[@]+"${args[@]}"}); echo \$? >\"\$MORSE_HOST_OUT/installed\"; true; }"
            # The folder, not the app: no space in the path rsync sends to the host.
            fetch_from=release/
            fetch_to=.build/host-release/
            ;;
        *) echo "on-host: unknown recipe $recipe" >&2; exit 2 ;;
    esac

    echo "$recipe: running on $host (${commit:0:8}; --here to run on this Mac)"
    host_run "$command"
    status=$?
    case $status in
        0) ;;
        255)
            if [[ $recipe == install ]]; then
                echo "install: lost $host partway (it may have installed its own build), so building and installing on this Mac"
            else
                echo "$recipe: lost $host partway, so running on this Mac"
            fi
            run_here
            ;;
        75) echo "$recipe: $host couldn't run it (above), so running on this Mac"; run_here ;;
        *) exit $status ;;
    esac

    if [[ -n $fetch_from ]]; then
        case $recipe in
            snapshots) mkdir -p "$fetch_to" ;;
            live-test) mkdir -p "$(dirname "$fetch_to")" ;;
            install) rm -rf .build/host-release && mkdir -p .build/host-release ;; # no stale files in the bundle
        esac
        [[ $recipe == install ]] && host_installed=$(ssh "${host_ssh_opts[@]}" "$host" "cat $host_dir/out/$host_id/installed" 2>/dev/null)
        if ! host_fetch "$fetch_from" "$fetch_to"; then
            echo "$recipe: couldn't copy $fetch_from back from $host" >&2
            exit 1
        fi
        [[ $recipe == install ]] || echo "$recipe: copied back to $fetch_to"
    fi

    if [[ $recipe == install ]]; then
        just _install-app ".build/host-release/Morse Dev.app" ${args[@]+"${args[@]}"} || exit 1
        here_hash=$(shasum -a 256 "/Applications/Morse Dev.app/Contents/MacOS/Morse Dev" | cut -c1-12)
        if [[ ${host_installed:-1} != 0 ]]; then
            echo "install: installed here ($here_hash), but not on $host (its install step failed, above)"
            exit 1
        fi
        there_hash=$(ssh "${host_ssh_opts[@]}" "$host" "shasum -a 256 '/Applications/Morse Dev.app/Contents/MacOS/Morse Dev'" | cut -c1-12)
        if [[ $here_hash != "$there_hash" ]]; then
            echo "install: the two Macs have different builds ($here_hash here, ${there_hash:-unknown} on $host)" >&2
            exit 1
        fi
        echo "install: the same build of ${commit:0:8} on $host and this Mac ($here_hash)"
    fi
}

# Each argument, quoted for the host's shell, with a space before it.
quote() {
    local arg
    for arg in "$@"; do printf ' %q' "$arg"; done
}

snapshot_env() {
    local name value
    for name in $(compgen -e | grep '^MORSE_SNAPSHOT'); do
        value=${!name}
        if [[ $value == "$root"/* ]]; then
            value=${value#"$root"/}
        elif [[ $value == /* ]]; then
            return 1
        fi
        printf '%s=%q ' "$name" "$value"
    done
}

run_here() {
    exec just "_${recipe}-here" ${args[@]+"${args[@]}"}
}

main "$@"
