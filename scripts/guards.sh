#!/usr/bin/env bash
# `just guards`: the AGENTS.md rules that can be checked by reading the code. Part of
# `just check`, which runs origin/main's copy of this script so a branch can't loosen
# the rules it's checked by (scripts/from-main.sh). Run `scripts/guards.sh` to try
# changes to it.
#
# 1. App/ imports no vendor SDK. Allowed: Apple's SDK, our own Morse* modules, and the
#    named exceptions below. Apple's own engines (Speech, CoreML, FoundationModels) count
#    as vendor SDKs here too: engines go behind SpeechToText or Cleanup in MorseKit.
# 2. Only MorseSpeech imports a speech runtime: FluidAudio, or MLX and the packages that
#    come with mlx-audio-swift (docs/adr/0030-cohere-nano-runs-on-mlx-in-morsespeech-as-a-spee.md).
# 3. Network APIs appear only in MorseModels (App/ and the other MorseKit targets).
# 4. Every `@unchecked Sendable` has a `// @unchecked: <why it's safe>` comment on the
#    line above, the same line or the line below.
#
# Tests and Tools/ are skipped. Comment lines don't count. A line that must break a rule
# on purpose can end in `// guard-ok: <why>`; the reason is there for review.
set -uo pipefail

cd "$(git rev-parse --show-toplevel)"

# Third-party modules the app may import, and why.
app_allowed_vendors=(
    Sparkle           # the updater; ADR 0010. Does its own fetching.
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
[[ -n "$bad" ]] && fail "App/ imports a vendor SDK. AGENTS.md: \"New engines go behind the protocol; the app never imports a vendor SDK directly.\"" \
    "use it from a MorseKit target behind SpeechToText or Cleanup, and call that from the app. A new non-engine dependency the app truly needs goes in app_allowed_vendors in scripts/guards.sh, with why." \
    "${bad%$'\n'}"

# 2. Speech runtimes outside MorseSpeech
others=()
while IFS= read -r f; do [[ $f == Packages/MorseKit/Sources/MorseSpeech/* ]] || others+=("$f"); done < <(swift_files App Packages/MorseKit/Sources)
runtimes='FluidAudio|MLX[A-Za-z]*|Cmlx|HuggingFace|Hub|Transformers|Tokenizers'
bad=$(code_matches "^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+([a-z]+[[:space:]]+)?($runtimes)\\b" ${others[@]+"${others[@]}"})
[[ -n "$bad" ]] && fail "a speech runtime (FluidAudio, MLX) is imported outside MorseSpeech. AGENTS.md: speech engines live in MorseSpeech, behind SpeechToText." \
    "move the code into Packages/MorseKit/Sources/MorseSpeech and expose what you need through SpeechToText or a MorseSpeech type." \
    "$bad"

# 3. Network APIs outside MorseModels
others=()
while IFS= read -r f; do [[ $f == Packages/MorseKit/Sources/MorseModels/* ]] || others+=("$f"); done < <(swift_files App Packages/MorseKit/Sources)
network='\bURLSession\b|\bURLRequest\b|\bNWConnection\b|\bNWListener\b|\bNWBrowser\b|\bNWPathMonitor\b|^[[:space:]]*import[[:space:]]+Network\b|\bNSURLConnection\b|\bCFSocket|\bCFStream(Create|Pair)|\bgetaddrinfo\(|\bWKWebView\b|\bURLSessionWebSocketTask\b|\bNSURLDownload\b'
bad=$(code_matches "$network" ${others[@]+"${others[@]}"})
[[ -n "$bad" ]] && fail "a network API outside MorseModels. AGENTS.md (Privacy): no network calls except model downloads and the providers the user chose, and those live in MorseModels." \
    "do the request in MorseModels (through its HTTP protocol) and call that. A new kind of call also needs an ADR (just network-guard)." \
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
[[ -n "$bad" ]] && fail "@unchecked Sendable without a reason. AGENTS.md: \"No @unchecked Sendable without a comment saying why it's safe.\"" \
    "add \`// @unchecked: <why it's safe>\` (which lock or queue guards what) right below the declaration, or make the type Sendable for real." \
    "${bad%$'\n'}"

((failures)) && exit 1
exit 0
