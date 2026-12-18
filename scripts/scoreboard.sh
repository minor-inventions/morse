#!/usr/bin/env bash
# scoreboard.sh [--live] [--cleanup] [--model ID] [--version X] [--out DIR]
#
# `just scoreboard`: the numbers for the next row of docs/quality/scoreboard.md, checked
# against the budgets in docs/quality/budgets.json. Exits 1, loudly, if any is over.
#
#   (always)   the four eval sets through the real pipeline: word error rate, code words,
#              everyday sentences, the cleanup gate, model open time. No voice, no keyboard.
#              Then three of them again with a project's names around them,
#              and file names said fast with this repo's names around.
#   --cleanup  also sends the cleanup set's prompts to the cleanup model picked in Settings
#              (a fraction of a cent): reply quality and how often the meaning guard throws
#              a reply out. Key: MORSE_CLEANUP_KEY, else the Keychain (macOS asks once).
#   --live     also `just live-test-release`: release → paste on the skip and cleanup paths,
#              cold start, memory, idle CPU and energy. Takes over the keyboard for about
#              six minutes on a free Mac with installed Morse closed. Restores Dev if running.
#   --model    the speech model, by its Settings id (default parakeet-clean). Rows for
#              another model say which, and are checked against its budgets ("models" in
#              budgets.json). --live measures whatever model the app has picked: pick it first.
#   --version  the version the row is for (default: the last tag, plus "+" if HEAD isn't it).
#   --out      where the raw JSON and logs go (default: .build/scoreboard/<time>).
#
# A release row needs --live --cleanup; without them those columns read "not run".
set -euo pipefail
cd "$(dirname "$0")/.."

live=0
cleanup=0
model=parakeet-clean
version=""
out=".build/scoreboard/$(date +%Y%m%d-%H%M%S)"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --live) live=1 ;;
        --cleanup) cleanup=1 ;;
        --model) model="${2:?--model needs a model id}"; shift ;;
        --version) version="${2:?--version needs a value}"; shift ;;
        --out) out="${2:?--out needs a folder}"; shift ;;
        *) echo "scoreboard: unknown option $1" >&2; exit 2 ;;
    esac
    shift
done
if [[ $live == 1 ]] && pgrep -x Morse >/dev/null; then
    echo "Installed Morse is running. Live tests need exclusive shortcuts." >&2
    exit 1
fi
if [[ -z "$version" ]]; then
    tag=$(git describe --tags --abbrev=0 2>/dev/null || echo "untagged")
    version="${tag#v}"
    [[ "$(git rev-list -n1 "$tag" 2>/dev/null)" == "$(git rev-parse HEAD)" ]] || version="$version+"
fi
mkdir -p "$out"
echo "Scoreboard for $version ($model) at $(git rev-parse --short HEAD); raw results in $out"

step() {  # step <name> <command...>: runs quietly into $out/<name>.log, says how it went
    local name=$1
    shift
    printf '  %-10s ' "$name"
    if "$@" >"$out/$name.log" 2>&1; then
        echo "done"
    else
        echo "FAILED (log: $out/$name.log)"
        tail -20 "$out/$name.log"
        exit 1
    fi
}

for set in synthetic holdout prose cleanup; do
    extra=()
    [[ "$set" == cleanup && $cleanup == 1 ]] && extra=(--cleanup)
    step "$set" just eval --model "$model" --set "evals/$set.json" --json "$PWD/$out/$set.json" ${extra[@]+"${extra[@]}"}
done
# The same sets with names around them, as in real use: the synthetic set's
# prompts are about this repo, so its names stand in for a terminal at ~/morse; the
# holdout's are about a web project, so a terminal screen from one stands in. Prose runs
# with this repo's names too, to show they don't change everyday sentences.
step "syn+names" just eval --model "$model" --set evals/synthetic.json --project . --json "$PWD/$out/synthetic-names.json"
step "hold+names" just eval --model "$model" --set evals/holdout.json --nearby evals/screens/web-project.txt \
    --json "$PWD/$out/holdout-names.json"
step "prose+names" just eval --model "$model" --set evals/prose.json --project . --json "$PWD/$out/prose-names.json"
# File names said fast (`say -r 300`), where "dot swift" blurs into "docs work".
step "fast+names" just eval --model "$model" --set evals/fast.json --project . --json "$PWD/$out/fast-names.json"

if [[ $live == 1 ]]; then
    installed_running=0
    pgrep -f '^/Applications/Morse Dev[.]app/' >/dev/null && installed_running=1
    step live just live-test-release --mode hold --runs 20 --cleanup --idle 60 --json "$PWD/$out/live.json"
    # Restore the previous Dev under the same lock and bundle checks as just run.
    if [[ $installed_running == 1 ]]; then
        scripts/app-lock.sh scripts/relaunch.sh "/Applications/Morse Dev.app"
    fi
fi

echo
swift scripts/scoreboard.swift "$out" "$version" "$(git rev-parse --short HEAD)" docs/quality/budgets.json "$model"
