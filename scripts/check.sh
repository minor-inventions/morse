#!/usr/bin/env bash
# check.sh [--unsigned] [--verbose] [--no-script-tests] [static] [tests] [build]: the checks a
# change must pass.
# With no stage named it runs all three, as `just check` does. CI splits static into portable checks on
# Linux and mac-static checks on the app build runner (.github/workflows/checks.yml).
#
#   static  formatting, no audio in git, README links and setup, the network guard, the ADRs, the guards,
#           MorseKit's layers, Package.resolved, the Blood core's tests, and the scripts' own tests: the layer
#           check's, the git hook's, the CI scripts' and the beta's (`--no-script-tests` skips
#           those, as CI does on a pull request that changes nothing they test:
#           scripts/checks-scope.sh)
#   tests   MorseKit's unit tests
#   build   the app, signed with the Apple Development identity (`--unsigned`: not signed),
#           and its bundled fonts each with their licence
#
# Each check prints one line when it passes. A failing one prints what failed and where its
# full output is (`--verbose` prints everything as it runs), and the run ends with one
# summary line. Compiler warnings in our own code fail too. It checks the working tree as it
# is, uncommitted changes included.
set -uo pipefail

verbose=0
script_tests=1
build_recipe=build
stages=()
for arg in "$@"; do
    case "$arg" in
        -v | --verbose) verbose=1 ;;
        --unsigned) build_recipe=_build-unsigned-check ;;
        --no-script-tests) script_tests=0 ;;
        static | portable | mac-static | tests | build) stages+=("$arg") ;;
        *) echo "check: unknown option $arg (options: --unsigned, --verbose, --no-script-tests, static, portable, mac-static, tests, build)" >&2; exit 2 ;;
    esac
done
((${#stages[@]})) || stages=(static tests build)
wants() { [[ " ${stages[*]} " == *" $1 "* ]]; }

root=$(git rev-parse --show-toplevel)
cd "$root"
logs="$root/.build/check"
mkdir -p "$logs"
rm -f "$logs/tests.log" "$logs/build.log"
started=$SECONDS
# On GitHub's virtual Macs.
ci=false
[[ ${GITHUB_ACTIONS:-} == true || ${CI:-} == true ]] && ci=true
failed=()

strip() { sed -E $'s/\x1b\\[[0-9;]*m//g; s/\x1b\\]8;;[^\x1b]*\x1b\\\\//g'; }

# Our own warnings, one line each: path:line:col: warning: text.
# Packages' .build/ holds third-party checkouts (MLX and others): their warnings aren't ours.
warnings_in() { strip <"$1" | grep -E "^$root/(App|Packages)/[^:]+:[0-9]+:[0-9]+: warning:" | grep -v "/\.build/" | sed "s|^$root/||" | sort -u; }

# What to show from a failing check's log, capped so it can't flood the screen.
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
adr_summary() { strip <"$1"; }

no_audio() {
    local tracked
    tracked=$(git ls-files | grep -iE '\.(wav|m4a|caf|aiff?|aifc|mp3|aac|flac|ogg|oga|opus|amr)$' || true)
    [[ -z "$tracked" ]] && return 0
    echo "Audio files are tracked by git. Recordings never go in the repo; remove them with git rm --cached:"
    echo "$tracked"
    return 1
}

# Only CI's static job overlaps independent checks. A subshell has its own
# failed array, so return its result explicitly and collect it before the summary.
static_pids=()
static_names=()
independent() {
    if [[ $ci != true ]]; then
        run "$@"
        return
    fi
    (failed=(); run "$@"; ((${#failed[@]} == 0))) &
    static_pids+=("$!")
    static_names+=("$1")
}

if wants static || wants portable; then
    run no-audio ok "" no_audio
    run readme ok "" python3 scripts/check_readme.py
    run network-guard ok "" scripts/network-guard.sh
    run adrs adr_summary "" scripts/adr-check.sh
    run package-resolved ok "" scripts/resolved-guard.sh
    run core ok "" scripts/core.sh test
    run shared-rules ok "" scripts/shared-rules.py
    run shared-rules-test ok "" scripts/shared-rules.py test
    run command ok "" scripts/build-command.sh test
    run omarchy-release ok "" python3 scripts/test-omarchy-release.py
    run public-eval-tests ok "" python3 scripts/test_public_eval.py
    run window-eval-tests ok "" python3 scripts/test_window_eval.py
    [[ $(uname -sm) != "Linux x86_64" ]] || run omarchy ok "" Omarchy/build.sh test
fi
if wants static || wants mac-static; then
    independent lint ok 'warning|error' \
        swift format lint --strict --recursive App Packages/MorseKit/Sources Packages/MorseKit/Tests Packages/MorseShared/Sources
    if ((script_tests)); then
        independent boundaries-tests ok "" python3 scripts/test-boundaries.py
    fi
    run guards ok "" scripts/guards.sh
    run boundaries ok "" scripts/boundaries.py
    if ((script_tests)); then
        run readme-tests ok "" python3 scripts/test_check_readme.py
        run diagnostics-tests ok "" python3 scripts/test_diagnostics.py
        run quality-tests ok "" python3 scripts/test_quality.py
        run derby-tests ok "" python3 scripts/test_derby.py
        run hunt-tests ok "" python3 scripts/test_hunt.py
        run guardrails ok "" scripts/test-guardrails.sh
        run checks-scope ok "" scripts/test-checks-scope.sh
        run ci-mtimes ok "" scripts/test-ci-mtimes.sh
        run ci-rebuild ok "" scripts/test-ci-rebuild.sh
        run ci-trim-packages ok "" scripts/test-ci-trim-packages.sh
        run seed-packages ok "" scripts/test-seed-packages.sh
        run dev-launch ok "" scripts/test-dev-launch.sh
        run beta ok "" scripts/test-beta.sh
        run beta-symbols ok "" scripts/test-beta-symbols.sh
    else
        echo "script tests skipped: boundaries-tests, readme-tests, diagnostics-tests, quality-tests, hunt-tests, guardrails, checks-scope, ci-mtimes, ci-rebuild, ci-trim-packages, seed-packages, dev-launch, beta, beta-symbols"
    fi
    for ((i = 0; i < ${#static_pids[@]}; i++)); do
        wait "${static_pids[i]}" || failed+=("${static_names[i]}")
    done
fi
# A fresh worktree borrows the package downloads another checkout already has (no network).
if wants tests; then
    scripts/seed-packages.sh tests >/dev/null
    scripts/core.sh build
    # CI builds from a cache and never reads the index, so it writes none.
    index=""
    [[ $ci == true ]] && index=--disable-index-store
    # Require actual results from every quality suite in the existing test pass.
    rm -f "$logs/quality.xml" "$logs/quality-swift-testing.xml"
    run tests tests_summary '^✘|: error:|^error:|fatal error|Fatal error' \
        bash -c 'cd Packages/MorseKit && swift test --force-resolved-versions --xunit-output "$1" $2' _ "$logs/quality.xml" "$index"
    run quality-coverage ok "" python3 scripts/quality.py --ci-results "$logs/quality.xml"
fi
if wants build; then
    run build ok 'error:|warning:|BUILD FAILED' just "$build_recipe"
    # A bundled font ships with its licence beside it, in the app that was just built.
    app=".build/xcode/Build/Products/Debug/Morse Dev.app"
    [[ $build_recipe == build ]] || app=".build/xcode-check-unsigned/Build/Products/Debug/Morse Dev.app"
    if [[ -d $app/Contents/Resources ]]; then
        unlicensed=$(find "$app/Contents/Resources" \( -name '*.otf' -o -name '*.ttf' \) -exec dirname {} \; | sort -u |
            while IFS= read -r d; do [[ -f $d/OFL.txt ]] || compgen -G "$d/LICENSE*" >/dev/null || echo "${d#"$app"/}"; done)
        if [[ -n $unlicensed ]]; then
            failed+=("fonts")
            echo "fonts FAILED: the app ships fonts without their licence (OFL.txt or LICENSE) in $unlicensed"
        fi
        # The `morse` inside the app, on a made-up library.
        made=$(mktemp -d)
        meeting="$made/Library/Application Support/Morse Dev/Meetings/6F9619FF-8B86-D011-B42D-00C04FC964FF"
        mkdir -p "$meeting"
        echo '{"title":"Pricing","started":787692800,"seconds":60,"transcript":[{"start":62,"speaker":"Priya","text":"Absorb the Stripe fee."}]}' >"$meeting/meeting.json"
        said=$(env -u MORSE_MEETINGS HOME="$made" "$app/Contents/Helpers/morse" search stripe) || said=""
        rm -rf "$made"
        if [[ $said != *"01:02  Priya: Absorb the Stripe fee."* ]]; then
            failed+=("morse-command")
            echo "morse-command FAILED: the app's morse search didn't find the made-up meeting"
        fi
    fi
fi

# On CI (GitHub's virtual Macs) some tests skip because they need a real Mac
# (`.needsRealMac`). Say which, so a skip never goes unnoticed.
if wants tests && [[ $ci == true ]]; then
    skipped=$(strip <"$logs/tests.log" | grep -E 'skipped: "needs a real Mac' | sed -E 's/^.*Test "([^"]*)" skipped: "needs a real Mac: ([^"]*)".*$/    \1 (\2)/' | sort -u)
    if [[ -n "$skipped" ]]; then
        echo "skipped here, need a real Mac: $(printf '%s\n' "$skipped" | wc -l | tr -d ' ')"
        printf '%s\n' "$skipped"
    fi
fi

# Warnings only show when a file recompiles, so a warm build may not repeat one.
if wants tests || wants build; then
    warnings=$(cat "$logs/tests.log" "$logs/build.log" 2>/dev/null | warnings_in /dev/stdin)
    if [[ -n "$warnings" ]]; then
        count=$(printf '%s\n' "$warnings" | wc -l | tr -d ' ')
        failed+=("warnings")
        echo "warnings FAILED: $count in our code (fix them; warnings fail the check)"
        printf '%s\n' "$warnings" | head -20 | sed 's/^/    /'
    else
        echo "warnings: none"
    fi
fi

elapsed=$((SECONDS - started))
if ((${#failed[@]})); then
    echo "check FAILED in ${elapsed}s: ${failed[*]}"
    exit 1
fi
echo "check passed in ${elapsed}s"
