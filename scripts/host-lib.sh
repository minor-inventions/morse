# Sourced by scripts/on-host.sh: running something on the
# check host, another Mac of yours over SSH (docs/check-host.md). Functions only.
#
#   host_find             sets $host from MORSE_CHECK_HOST or ~/.config/morse/check.env;
#                         fails when there's none
#   host_answers          the host is there, takes our key, and has a repository to push to
#   host_snapshot         prints a commit of the working tree as it is (HEAD if it's clean),
#                         made from a throwaway index so nothing here changes
#   host_send <commit>    pushes it, and this Mac's origin/main, to the host; sets $host_id
#   host_run <command>    runs <command> (a shell string) in the host's worktree at that
#                         commit, in your login session there, one at a time, streaming its
#                         output; returns its status. 255: the connection dropped. 75: the
#                         host can't run it (another Xcode, nobody logged in, signing).
#                         $MORSE_HOST_OUT is a folder the command can leave files in, for
#                         host_fetch.
#   host_fetch <from> <to>  copies <from> (relative to $MORSE_HOST_OUT) here, then removes
#                         the run's folder on the host

host_ssh_opts=(-o BatchMode=yes -o ConnectTimeout=3 -o ServerAliveInterval=15 -o ServerAliveCountMax=4)
host_dir=morse-check
host_repo=$host_dir/repo.git

host_find() {
    host=${MORSE_CHECK_HOST:-}
    local config="$HOME/.config/morse/check.env"
    if [[ -z "$host" && -f "$config" ]]; then
        host=$(sed -n 's/^[[:space:]]*MORSE_CHECK_HOST=["'\'']\{0,1\}\([^"'\'' ]*\).*/\1/p' "$config" | tail -1)
    fi
    [[ -n "$host" ]]
}

host_answers() {
    ssh "${host_ssh_opts[@]}" "$host" "test -d $host_repo || git init --bare -q $host_repo" 2>/dev/null
}

host_snapshot() (
    local commit head_tree tree temp
    commit=$(git rev-parse --verify HEAD) || return 1
    head_tree=$(git rev-parse --verify "$commit^{tree}") || return 1
    temp=$(mktemp -d "${TMPDIR:-/tmp}/morse-host-index.XXXXXXXX") || return 1
    trap 'rm -rf "$temp"' EXIT
    export GIT_INDEX_FILE="$temp/index"
    git read-tree "$commit" || return 1
    git add -A || return 1
    tree=$(git write-tree) || return 1
    if [[ $tree == "$head_tree" ]]; then
        echo "$commit"
    else
        git commit-tree "$tree" -p "$commit" -m "working tree"
    fi
)

host_send() {
    host_commit=$1
    host_id="$(date +%s)-${host_commit:0:8}-$$"
    local refs=("+$host_commit:refs/check/$host_id") main
    main=$(git rev-parse --verify -q origin/main) && refs+=("+$main:refs/remotes/origin/main")
    git push -q --no-verify "$host:$host_repo" "${refs[@]}" 2>&1
}

host_run() {
    local command=$1 xcode who fifo keeper status root
    root=$(git rev-parse --show-toplevel)
    xcode=$(xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')
    who=$(basename "$root")
    # ssh's stdin stays open while this runs. When it closes (Ctrl-C here, or the connection
    # drops), the host stops the command instead of finishing it for nobody.
    fifo=$(mktemp -u -t morse-host-stdin)
    mkfifo "$fifo"
    sleep 86400 >"$fifo" &
    keeper=$!
    # ssh joins its arguments into one command line for the host's shell, so quote them.
    ssh "${host_ssh_opts[@]}" "$host" "bash -c $(printf '%q' "$(cat "$root/scripts/check-host-run.sh")") check-host-run" \
        "$host_dir" "$host_id" "$host_commit" "$(printf '%q' "$xcode")" "$(printf '%q' "$who")" \
        "$(printf '%q' "$command")" <"$fifo"
    status=$?
    kill "$keeper" 2>/dev/null
    wait "$keeper" 2>/dev/null
    rm -f "$fifo"
    return $status
}

host_fetch() {
    local from=$1 to=$2
    rsync -a -e "ssh ${host_ssh_opts[*]}" "$host:$host_dir/out/$host_id/$from" "$to"
    local status=$?
    ssh "${host_ssh_opts[@]}" "$host" "rm -rf $host_dir/out/$host_id" 2>/dev/null
    return $status
}
