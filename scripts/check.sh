#!/usr/bin/env bash
# `just check`: every check a change must pass, quietly.
#
# Each stage prints one line when it passes. A failing stage prints what failed (the
# lint findings, the failing tests, the compiler errors) and where its full output is,
# and the run ends with one summary line. Compiler warnings in our own code fail the
# check too. `--verbose` prints everything, as the stages would on their own.
#
# The pre-push hook (.githooks/pre-push, installed by `just setup`) runs this. It
# checks the working tree as it is, uncommitted changes included.
set -uo pipefail

verbose=0
build_recipe=build
for arg in "$@"; do
    case "$arg" in
        -v | --verbose) verbose=1 ;;
        --unsigned) build_recipe=_build-unsigned-check ;;
        *) echo "check: unknown option $arg (options: --unsigned, --verbose)" >&2; exit 2 ;;
    esac
done

root=$(git rev-parse --show-toplevel)
cd "$root"
logs="$root/.build/check"
mkdir -p "$logs"
started=$SECONDS
failed=()

strip() { sed -E $'s/\x1b\\[[0-9;]*m//g; s/\x1b\\]8;;[^\x1b]*\x1b\\\\//g'; }

# Our own warnings, one line each: path:line:col: warning: text.
# Packages' .build/ holds third-party checkouts (MLX and others): their warnings aren't ours.
warnings_in() { strip <"$1" | grep -E "^$root/(App|Packages)/[^:]+:[0-9]+:[0-9]+: warning:" | grep -v "/\.build/" | sed "s|^$root/||" | sort -u; }

# What to show from a failing stage's log, capped so it can't flood the screen.
show() { # log, [filter regex]
    local out
    if [[ -n "${2:-}" ]]; then out=$(strip <"$1" | grep -E -- "$2" | sed "s|$root/||"); else out=$(strip <"$1"); fi
    [[ -z "$out" ]] && out=$(strip <"$1" | tail -20)
    local n
    n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    printf '%s\n' "$out" | head -40 | sed 's/^/    /'
    ((n > 40)) && echo "    … $((n - 40)) more lines"
    echo "    full output: ${1#"$root/"}"
}

run() { # name, summary function, failure filter, command...
    local name=$1 summarize=$2 filter=$3
    shift 3
    local log="$logs/$name.log"
    local status
    if ((verbose)); then
        echo "── $name: $*"
        "$@" 2>&1 | tee "$log"
        status=${PIPESTATUS[0]}
    else
        "$@" >"$log" 2>&1
        status=$?
    fi
    if ((status == 0)); then
        echo "$($summarize "$log")"
    else
        failed+=("$name")
        echo "$name FAILED"
        ((verbose)) || show "$log" "$filter"
    fi
}

ok() { echo "$(basename "$1" .log) ok"; }

tests_summary() {
    local line
    line=$(strip <"$1" | grep -E 'Test run with [0-9]+ tests? in [0-9]+ suites? passed' | tail -1)
    if [[ $line =~ with\ ([0-9]+)\ tests?\ in\ ([0-9]+)\ suites? ]]; then
        echo "tests: ${BASH_REMATCH[1]} passed in ${BASH_REMATCH[2]} suites"
    else
        echo "tests ok"
    fi
}

# The ADR check's own lines: its count, and which ADRs cover the files this branch changes.
adr_summary() { strip <"$1" | grep -v '^(This ran'; }

lint_filter='warning|error'
test_filter='^✘|: error:|^error:|fatal error|Fatal error'
build_filter='error:|warning:|BUILD FAILED'

run lint ok "$lint_filter" \
    swift format lint --strict --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests
run no-audio ok "" just no-audio
run network-guard ok "" scripts/from-main.sh scripts/network-guard.sh
run adrs adr_summary "" scripts/from-main.sh scripts/adr-check.sh
run guards ok "" scripts/from-main.sh scripts/guards.sh
run file-size ok "" scripts/from-main.sh scripts/file-size-ratchet.sh
run package-resolved ok "" scripts/resolved-guard.sh
run guardrails ok "" scripts/test-guardrails.sh
run beta ok "" scripts/test-beta.sh
# A fresh worktree borrows the package downloads another checkout already has (no network).
scripts/seed-packages.sh >/dev/null
run tests tests_summary "$test_filter" bash -c 'cd Packages/MorseKit && swift test --force-resolved-versions'
run build ok "$build_filter" just "$build_recipe"

# On CI (GitHub's virtual Macs) some tests skip because they need a real Mac
# (`.needsRealMac`, ADR 0073). Say which, so a skip never goes unnoticed.
if [[ ${GITHUB_ACTIONS:-} == true || ${CI:-} == true ]]; then
    skipped=$(strip <"$logs/tests.log" | grep -E 'skipped: "needs a real Mac' | sed -E 's/^.*Test "([^"]*)" skipped: "needs a real Mac: ([^"]*)".*$/    \1 (\2)/' | sort -u)
    if [[ -n "$skipped" ]]; then
        echo "skipped here, need a real Mac: $(printf '%s\n' "$skipped" | wc -l | tr -d ' ')"
        printf '%s\n' "$skipped"
    fi
fi

# Warnings only show when a file recompiles, so a warm build may not repeat one.
cat "$logs/tests.log" "$logs/build.log" >"$logs/all.log" 2>/dev/null
warnings=$(warnings_in "$logs/all.log")
if [[ -n "$warnings" ]]; then
    count=$(printf '%s\n' "$warnings" | wc -l | tr -d ' ')
    failed+=("warnings")
    echo "warnings FAILED: $count in our code (fix them; warnings fail the check)"
    printf '%s\n' "$warnings" | head -20 | sed 's/^/    /'
else
    echo "warnings: none"
fi
rm -f "$logs/all.log"

elapsed=$((SECONDS - started))
if ((${#failed[@]})); then
    echo "check FAILED in ${elapsed}s: ${failed[*]}"
    exit 1
fi
echo "check passed in ${elapsed}s"
