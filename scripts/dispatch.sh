#!/usr/bin/env bash
# dispatch.sh <workflow file> [gh workflow run flags]: start a workflow on main and print its
# run's URL. For `just beta` and `just stable`; works the same on macOS and Linux.
set -euo pipefail
repo=minor-inventions/morse
workflow="$1"
shift
since=$(python3 -I -c 'import datetime as d; print((d.datetime.now(d.timezone.utc) - d.timedelta(seconds=30)).strftime("%Y-%m-%dT%H:%M:%SZ"))')
gh workflow run "$workflow" --repo "$repo" --ref main "$@"
for _ in $(seq 15); do
    url=$(gh run list --repo "$repo" --workflow "$workflow" --event workflow_dispatch --limit 1 \
        --json url,createdAt --jq ".[] | select(.createdAt >= \"$since\") | .url")
    if [[ -n $url ]]; then echo "$url"; exit 0; fi
    sleep 2
done
echo "Started, but the run is not listed yet: gh run list --repo $repo --workflow $workflow"
