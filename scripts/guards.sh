#!/usr/bin/env bash
# Rules that can be checked by reading the code. Part of `just check` (its static stage).
#
# 1. App/ imports no vendor SDK. Allowed: Apple's SDK, our own Morse* modules, and the
#    named exceptions below. Apple's own engines (Speech, CoreML, FoundationModels) count
#    as vendor SDKs here too: engines go behind SpeechToText or Cleanup in MorseKit.
# 2. Only MorseSpeech imports a speech runtime: FluidAudio, or MLX and the packages that
#    come with mlx-audio-swift.
# 3. Network APIs appear only in MorseModels, MorseModelCore and MorseChatGPT.
# 4. Every `@unchecked Sendable` has a `// @unchecked: <why it's safe>` comment on the
#    line above, the same line or the line below.
# 5. Views take their look from `Look`.
#    Design literals in App/ (fixed font sizes, raw colors and SwiftUI named hues, numeric
#    corner radii, paddings and spacings off the 2/4/6/8/12/16/20/24/32 scale) are counted
#    per file. scripts/design-literals.txt lists the files that still have some; a count may
#    only go down, and never above origin/main's copy. `--update-design` lowers the list to
#    today's counts. Look.swift, LookParts.swift, LookCard.swift, Snapshots.swift and PillFilm.swift
#    are exempt.
# 6. No workflow runs on a self-hosted runner. The repository is public, and a
#    fork's pull request can add a workflow that asks for any label, so every job runs on a
#    GitHub-hosted machine that is thrown away after it. A `runs-on:` must be one plain
#    hosted label on its own line (xcode-27, ubuntu-latest): not `self-hosted`, not a list,
#    a group or an expression, which could name a runner nobody reviewed. This catches
#    mistakes; GitHub refusing self-hosted runners is what stops someone set on it.
# 7. MorseKit's tests wait on order, not on the clock. A slow or busy Mac (GitHub's
#    3-core runner, a check at background priority) stretches every sleep, so a test that
#    sleeps and then expects something to have happened fails falsely. App timers take a
#    `Sleeper` that tests move by hand (`ManualClock`). Every sleep left in
#    Packages/MorseKit/Tests says why it can't fail that way, in a `// timing-ok: <why>` on
#    its line or in a comment line just above (a capped poll, an absence check, a fake's
#    pacing).
# 8. No Swift file is over 400 lines. Big files are where parallel sessions collide
#    (App/AppModel.swift was 821 lines and 25 of 44 PRs touched it). Split a file by
#    concern, or move its logic into MorseKit, where it can be tested.
# 9. Agent instructions stay small and true. AGENTS.md is at most 3,000 bytes: a
#    rule a check can enforce goes in a check, not there. Every skill in .agents/skills is
#    started by a person by name (`disable-model-invocation: true`), so none loads into an
#    agent's context on its own. Every repository path written in backticks in AGENTS.md or
#    a skill exists, and every doc under docs/ is in docs/README.md's map.
# 10. No commit on the branch carries a `Co-Authored-By` trailer.
# 11. Every target of ours is named Morse* or morse-*, so CI can rebuild our own code by name.
#
# Tests and Tools/ are skipped, except by rules 7 and 8. Comment lines don't count. A line that must break a rule
# on purpose can end in `// guard-ok: <why>`; the reason is there for review.
set -uo pipefail

update_design=0
[[ ${1:-} == --update-design ]] && update_design=1

cd "$(git rev-parse --show-toplevel)"

# Third-party modules the app may import, and why.
app_allowed_vendors=(
    Sparkle           # the updater (ADR 0084). Does its own fetching.
    KeyboardShortcuts # the shortcut recorder in Settings; no network, no engine
)
apple_engines=(Speech CoreML FoundationModels)

sdk=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)
failures=0
fail() { # rule, fix, findings
    echo "guards: $1"
    printf '%s\n' "$3" | sed 's/^/    /'
    echo "  fix: $2"
    failures=$((failures + 1))
}

# Tracked and new Swift files under the given paths, minus tests.
swift_files() {
    { git ls-files -- "$@"; git ls-files --others --exclude-standard -- "$@"; } |
        grep -E '\.swift$' | grep -vE '(^|/)(Tests|Fixtures)/' | sort -u
}

# Lines matching a regex, as file:line: text, outside comments and without guard-ok.
code_matches() { # regex, files...
    local regex=$1
    shift
    (($# == 0)) && return 0
    grep -nE -- "$regex" "$@" /dev/null 2>/dev/null |
        grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|\*|/\*)' |
        grep -v '// guard-ok:' || true
}

is_apple() {
    [[ -n "$sdk" ]] || return 1
    [[ -d "$sdk/System/Library/Frameworks/$1.framework" || -e "$sdk/usr/lib/swift/$1.swiftmodule" ]]
}

# 1. Vendor SDKs in App/
app_files=()
while IFS= read -r f; do app_files+=("$f"); done < <(swift_files App)
bad=""
while IFS= read -r hit; do
    [[ -z "$hit" ]] && continue
    module=$(sed -E 's/^[^:]+:[0-9]+:[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+(class |struct |enum |protocol |func |var |let |typealias )?([A-Za-z0-9_]+).*/\3/' <<<"$hit")
    [[ $module == Morse* ]] && continue
    allowed=0
    for v in "${app_allowed_vendors[@]}"; do [[ $module == "$v" ]] && allowed=1; done
    for e in "${apple_engines[@]}"; do [[ $module == "$e" ]] && allowed=-1; done
    ((allowed == 0)) && is_apple "$module" && allowed=1
    ((allowed == 1)) || bad+="$hit"$'\n'
done < <(code_matches '^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]' ${app_files[@]+"${app_files[@]}"})
[[ -n "$bad" ]] && fail "App/ imports a vendor SDK. Engines go behind a protocol in MorseKit; the app never imports a vendor SDK directly." \
    "use it from a MorseKit target behind SpeechToText or Cleanup, and call that from the app. A new non-engine dependency the app truly needs goes in app_allowed_vendors in scripts/guards.sh, with why." \
    "${bad%$'\n'}"

# 2. Speech runtimes outside MorseSpeech
others=()
while IFS= read -r f; do [[ $f == Packages/MorseKit/Sources/MorseSpeech/* ]] || others+=("$f"); done < <(swift_files App Packages/MorseKit/Sources Packages/MorseShared/Sources iPhone/Sources iPhone/Shared iPhone/Activity)
runtimes='FluidAudio|MLX[A-Za-z]*|Cmlx|HuggingFace|Hub|Transformers|Tokenizers'
bad=$(code_matches "^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+([a-z]+[[:space:]]+)?($runtimes)\\b" ${others[@]+"${others[@]}"})
[[ -n "$bad" ]] && fail "a speech runtime (FluidAudio, MLX) is imported outside MorseSpeech. Speech engines live in MorseSpeech, behind SpeechToText." \
    "move the code into Packages/MorseKit/Sources/MorseSpeech and expose what you need through SpeechToText or a MorseSpeech type." \
    "$bad"

# 3. Network APIs outside the provider targets
others=()
while IFS= read -r f; do
    case "$f" in
        Packages/MorseKit/Sources/MorseModels/*|Packages/MorseShared/Sources/MorseModelCore/*|Packages/MorseShared/Sources/MorseChatGPT/*) ;;
        *) others+=("$f") ;;
    esac
done < <(swift_files App Packages/MorseKit/Sources Packages/MorseShared/Sources iPhone/Sources iPhone/Shared iPhone/Activity)
network='\bURLSession\b|\bURLRequest\b|\bNWConnection\b|\bNWListener\b|\bNWBrowser\b|\bNWPathMonitor\b|^[[:space:]]*import[[:space:]]+Network\b|\bNSURLConnection\b|\bCFSocket|\bCFStream(Create|Pair)|\bgetaddrinfo\(|\bWKWebView\b|\bURLSessionWebSocketTask\b|\bNSURLDownload\b'
bad=$(code_matches "$network" ${others[@]+"${others[@]}"})
[[ -n "$bad" ]] && fail "a network API outside MorseModels, MorseModelCore or MorseChatGPT. Only model downloads and the providers the user chose go online." \
    "do the request in MorseModels, MorseModelCore or MorseChatGPT (through HTTP) and call that. A new kind of call also goes in the privacy list in docs/guide.md (scripts/network-guard.sh)." \
    "$bad"

# 4. @unchecked Sendable without a reason
files=()
while IFS= read -r f; do files+=("$f"); done < <({ git ls-files -- App Packages; git ls-files --others --exclude-standard -- App Packages; } | grep -E '\.swift$' | sort -u)
bad=""
if ((${#files[@]})); then
    bad=$(awk '
        function flush(   i, j, ok, t) {
            for (i = 1; i <= n; i++) {
                if (line[i] !~ /@unchecked[ \t]+Sendable/) continue
                if (line[i] ~ /^[ \t]*(\/\/|\*)/) continue
                ok = 0
                for (j = i - 1; j <= i + 1; j++)
                    if (j >= 1 && j <= n && (line[j] ~ /\/\/[ \t]*@unchecked:/ || line[j] ~ /\/\/ guard-ok:/)) ok = 1
                if (!ok) { t = line[i]; sub(/^[ \t]+/, "", t); printf "%s:%d: %s\n", name, i, t }
            }
            delete line
            n = 0
        }
        FNR == 1 && NR > 1 { flush() }
        { line[FNR] = $0; n = FNR; name = FILENAME }
        END { flush() }' "${files[@]}")
fi
[[ -n "$bad" ]] && fail "@unchecked Sendable without a reason. Every one says why it's safe." \
    "add \`// @unchecked: <why it's safe>\` (which lock or queue guards what) right below the declaration, or make the type Sendable for real." \
    "${bad%$'\n'}"


# 5. Design literals in App/ views, ratcheted
design_list=scripts/design-literals.txt
off='(1|3|5|7|9|10|11|13|14|15|17|18|19|21|22|23|25|26|27|28|29|30|31|33|34|35|36|40|44|48)(\.[0-9]+)?'
design='\.system\(size:|Color\((red|white|hue|\.sRGB)|NSColor\((srgbRed|red|white|calibrated|deviceRed)|0x[0-9A-Fa-f]{6}|(Color)?\.(red|orange|green|blue|yellow|purple|pink|mint|teal|cyan|indigo|brown)\b[^(]|cornerRadius: *[0-9]|\.padding\((\.[a-zA-Z]+, *|\[[^]]*\], *)?'"$off"'\)|spacing: *'"$off"'\b'
counts=$(mktemp)
allowed=$(mktemp)
base=$(mktemp)
trap 'rm -f "$counts" "$allowed" "$base"' EXIT
while IFS= read -r f; do
    [[ $f =~ ^App/(Look|LookParts|LookCard|Snapshots|PillFilm)\.swift$ ]] && continue
    [[ -f $f ]] || continue
    n=$(code_matches "$design" "$f" | grep -c . || true)
    ((n > 0)) && echo "$n $f"
done < <(swift_files App) | sort -k2 >"$counts"
if ((update_design)); then
    # Lower, never raise: keep each file's smaller number. With no list yet, start one.
    if [[ -f $design_list ]]; then
        grep -E '^[0-9]+ ' "$design_list" >"$allowed" || : >"$allowed"
        awk 'NR == FNR { old[$2] = $1; next }
            ($2 in old) { print ($1 < old[$2] ? $1 : old[$2]), $2 }' "$allowed" "$counts" >"$design_list.tmp"
    else
        cp "$counts" "$design_list.tmp"
    fi
    { echo "# Design literals each App/ file may still have. Counts only go down:"
      echo "# scripts/guards.sh --update-design lowers them after a migration."
      cat "$design_list.tmp"; } >"$design_list"
    rm -f "$design_list.tmp"
    echo "guards: lowered $design_list"
fi
[[ -f $design_list ]] && grep -E '^[0-9]+ ' "$design_list" >"$allowed" || : >"$allowed"
git show "origin/main:$design_list" 2>/dev/null | grep -E '^[0-9]+ ' >"$base" || cp "$allowed" "$base"
bad=$(awk '
    FILENAME == ARGV[1] { allow[$2] = $1; next }
    FILENAME == ARGV[2] { if (!($2 in main)) main[$2] = $1; seen_main = 1; next }
    {
        limit = ($2 in allow) ? allow[$2] : 0
        if (($2 in main) && main[$2] < limit) limit = main[$2]
        else if (!($2 in main) && seen_main) limit = 0
        if ($1 > limit) printf "%s %d %d\n", $2, $1, limit
    }' "$allowed" "$base" "$counts")
if [[ -n "$bad" ]]; then
    report=""
    while read -r f n limit; do
        report+="$f: $n design literals, $limit allowed"$'\n'
        report+=$(code_matches "$design" "$f" | sed -E 's/^([^:]+:[0-9]+):[[:space:]]*/  \1: /')$'\n'
    done <<<"$bad"
    bad=${report%$'\n'}
fi
[[ -n "$bad" ]] && fail "a view uses design literals instead of Look's tokens (docs/design/system.md)." \
    "use Look's colors and text styles, Look.Space, Look.Radius and Look.Row. A literal that must stay ends in \`// guard-ok: <why>\`. After removing some, scripts/guards.sh --update-design lowers the list." \
    "$bad"

# 6. No self-hosted runners in any workflow
bad=$({ git ls-files -- .github/workflows; git ls-files --others --exclude-standard -- .github/workflows; } |
    sort -u | while IFS= read -r f; do
        [[ -f $f ]] || continue
        grep -nE '^[^#]*(self-hosted|runs-on:[[:space:]]*($|[#[{]|.*\$\{\{))' "$f" /dev/null | grep -v 'guard-ok:'
    done)
[[ -n "$bad" ]] && fail "a workflow could run on a self-hosted runner. The repository is public, so every job runs on a GitHub-hosted machine." \
    "use one GitHub-hosted label on the runs-on line, such as xcode-27." \
    "$bad"

# 7. Every sleep in MorseKit's tests (Task.sleep, Thread.sleep, usleep) says why time can't fail it
bad=$({ git ls-files -- 'Packages/MorseKit/Tests/*.swift'
    git ls-files --others --exclude-standard -- 'Packages/MorseKit/Tests/*.swift'; } |
    sort -u | while IFS= read -r f; do
        [[ -f $f ]] || continue
        awk '/(Task\.sleep|Thread\.sleep|usleep\()/ && $0 !~ /^[[:space:]]*(\/\/|\/\*|\*)/ &&
            $0 !~ /\/\/ timing-ok: [^[:space:]]/ && prev !~ /^[[:space:]]*\/\/ timing-ok: [^[:space:]]/ {
            print FILENAME ":" FNR ": " $0 } { prev = $0 }' "$f"
    done)
[[ -n "$bad" ]] && fail "a test sleeps without saying why the clock can't fail it." \
    "wait for a condition, or give the app timer a Sleeper and move a ManualClock by hand. If a sleep can't fail falsely (a capped poll, an absence check, a fake's pacing), say so: \`// timing-ok: <why>\` on its line or the line above." \
    "$bad"

# 8. Swift files over 400 lines
bad=$({ git ls-files -- '*.swift'; git ls-files --others --exclude-standard -- '*.swift'; } | sort -u |
    while IFS= read -r f; do
        [[ -f $f ]] || continue
        n=$(wc -l <"$f" | tr -d ' ')
        ((n > 400)) && echo "$f: $n lines"
    done)
[[ -n "$bad" ]] && fail "a Swift file is over 400 lines." \
    "split it by concern, or move the logic into MorseKit, where it can be tested." \
    "$bad"

# 9. Agent instructions: size, human-only skills, paths that exist, the docs map
bad=""
size=$(wc -c <AGENTS.md | tr -d ' ')
((size > 3000)) && bad+="AGENTS.md: $size bytes, over 3000"$'\n'
for f in .agents/skills/*/SKILL.md; do
    [[ -f $f ]] || continue
    awk 'NR == 1 && $0 != "---" { exit 1 } NR > 1 && $0 == "---" { exit 1 } $0 == "disable-model-invocation: true" { found = 1; exit 0 } END { exit !found }' "$f" ||
        bad+="$f: no disable-model-invocation: true in its frontmatter"$'\n'
done
while IFS= read -r hit; do
    file=${hit%%:*} path=${hit#*:}
    [[ -e $path || -e ${path%%[*?<]*} && $path == *[*?\<]* ]] || bad+="$file: \`$path\` doesn't exist"$'\n'
done < <(grep -oE '`[.A-Za-z0-9_-]+/[^` ]*`' AGENTS.md .agents/skills/*/SKILL.md .agents/skills/*/references/*.md 2>/dev/null |
    sed -E 's/`//g' | grep -E ':(App|Packages|scripts|docs|evals|research|Tools|\.agents|\.claude|\.github)/' | sed -E 's/[.,:;)]+$//')
while IFS= read -r f; do
    grep -qF "(${f#docs/})" docs/README.md || bad+="docs/README.md: no line for $f"$'\n'
done < <(git ls-files 'docs/*.md' | grep -vE '^docs/(README|adr/template)\.md$|^docs/adr/[0-9]{4}-')
[[ -n "$bad" ]] && fail "agent instructions grew, or point at something that isn't there." \
    "put a rule that can be checked in a check, not in AGENTS.md; give a skill disable-model-invocation: true; fix or drop the stale path; add new docs to docs/README.md." \
    "${bad%$'\n'}"

# 10. Co-Authored-By trailers on the branch's commits. In the merge queue the commits past main
# are GitHub's own squashes, whose message carries its Co-authored-by line; the pull request's
# commits were checked on the pull request, and a push to it takes it out of the queue.
if [[ ${GITHUB_EVENT_NAME:-} == merge_group ]]; then
    echo "guards: commit trailers are checked on the pull request, not on the merge queue's squashes"
elif base=$(git merge-base origin/main HEAD 2>/dev/null); then
    bad=$(git log --format='%h %s%n%b' "$base..HEAD" | grep -i '^co-authored-by:' || true)
    [[ -n "$bad" ]] && fail "a commit carries a Co-Authored-By trailer." \
        "reword the commit without it (git commit --amend, or git rebase for older ones)." "$bad"
else
    echo "guards: no origin/main to compare with, so commit trailers weren't checked (git fetch origin)"
fi

# 11. Every target of ours is named Morse* or morse-*: CI rebuilds our own code by that name
# (.github/actions/check-stage), so a removed target can't leave a module an import still finds.
bad=$( {
    for manifest in Packages/{MorseKit,MorseShared}/Package.swift; do
        tr -d '\n' <"$manifest" |
            grep -oE '\.(target|executableTarget|testTarget|macro|plugin|systemLibrary|binaryTarget)\( *name: *"[^"]+"' |
            sed -E "s|.*\"([^\"]+)\"|$manifest: \\1|"
    done
    sed -n '/^targets:/,/^[^ #]/p' project.yml | grep -E '^  [A-Za-z0-9_-]+:' | sed -E 's/^  ([^:]+):.*/project.yml: \1/'
} | grep -vE ': (Morse|morse-)' || true)
[[ -n "$bad" ]] && fail "a target isn't named Morse* or morse-*." \
    "name it Morse<Something> (a module) or morse-<something> (a tool)." "$bad"

((failures)) && exit 1
exit 0
