#!/usr/bin/env bash
# Fails when a change adds a network call without a decision record.
#
# A new kind of network call needs an ADR in docs/adr/ (docs/adr/README.md). This makes
# that checkable. It looks at lines added in App/ and Packages/ since this branch
# left origin/main (committed, staged, unstaged and new files) and flags URL
# literals and network APIs. If any are found and nothing in docs/adr/ changed,
# it fails and lists them.
#
# Not flagged: comment lines (they can't call anything), Tests/ and fixture
# folders, and any line ending in `// network-ok: <why>`, for a URL that is
# never fetched (a link shown to the user, an example in a doc comment's code).
#
# `--base <ref>` compares with another ref. With no origin/main (a fresh clone
# that never fetched), it says so and passes.
set -euo pipefail

base_ref="origin/main"
if [[ "${1:-}" == "--base" ]]; then base_ref="$2"; fi

cd "$(git rev-parse --show-toplevel)"

if ! git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    echo "network guard: no $base_ref to compare with, skipped (git fetch origin to check)."
    exit 0
fi
base=$(git merge-base "$base_ref" HEAD)

# URL literals, and the APIs that open a connection.
pattern='(https?|wss?|ftp)://|\bURLSession\b|\bURLRequest\b|\bNWConnection\b|\bNWListener\b|\bNWBrowser\b|\bNWPathMonitor\b|^\s*import\s+Network\b|\bNSURLConnection\b|\bCFSocket|\bCFStream(Create|Pair)|\bsocket\(|\bconnect\(|\bgetaddrinfo\(|\bWKWebView\b|\bURLSessionWebSocketTask\b|\bNSURLDownload\b|\bData\(contentsOf:\s*URL\(string:|\bString\(contentsOf:\s*URL\(string:'

skip_path() {
    [[ "$1" == */Tests/* || "$1" == */tests/* || "$1" == */Fixtures/* || "$1" == */fixtures/* ]]
}

findings=""
flag() { # file, line text
    local text="$2"
    local trimmed="${text#"${text%%[![:space:]]*}"}"
    [[ "$trimmed" == //* || "$trimmed" == \** || "$trimmed" == "/*"* || "$trimmed" == \#* ]] && return 0
    [[ "$text" == *"// network-ok:"* ]] && return 0
    # XML namespaces and DTDs (plists, SVGs) are names, never fetched.
    [[ "$text" == *"www.apple.com/DTDs/"* || "$text" == *"www.w3.org/"* ]] && return 0
    if grep -Eq -- "$pattern" <<<"$text"; then
        findings+="  $1: ${trimmed}"$'\n'
    fi
}

# Added lines in tracked files, against the merge base (working tree included).
file=""
while IFS= read -r line; do
    case "$line" in
        "+++ b/"*) file="${line#+++ b/}" ;;
        "+++ "*) file="" ;;
        "+"*)
            [[ -n "$file" ]] && ! skip_path "$file" && flag "$file" "${line#+}"
            ;;
    esac
done < <(git diff --unified=0 --no-color "$base" -- App Packages)

# New files git doesn't track yet count as all added.
while IFS= read -r new; do
    skip_path "$new" && continue
    while IFS= read -r line; do flag "$new" "$line"; done <"$new"
done < <(git ls-files --others --exclude-standard -- App Packages)

[[ -z "$findings" ]] && exit 0

adr_changed=$(
    {
        git diff --name-only "$base" -- docs/adr
        git ls-files --others --exclude-standard -- docs/adr
    } | head -1
)
if [[ -n "$adr_changed" ]]; then
    echo "network guard: new network code, with a change in docs/adr/ ($adr_changed). Make sure that ADR covers:"
    printf '%s' "$findings"
    exit 0
fi

echo "network guard: this change adds what looks like a network call, and no decision record."
echo "A new kind of network call needs an ADR in docs/adr/ (docs/adr/README.md). Found:"
printf '%s' "$findings"
echo "Add or update an ADR, or end a line that never fetches anything with '// network-ok: <why>'."
exit 1
