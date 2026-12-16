#!/usr/bin/env bash
# adr-check.sh [--fix] [--base <ref>]: keeps docs/adr/ honest. Part of `just check`.
#
# Fails when:
#   - an ADR's file name isn't NNNN-slug.md, or its heading isn't "# N. Title" with the
#     same number, or two ADRs share a number
#   - its number is a different ADR on origin/main (two branches picked the same one;
#     `scripts/adr-new.sh --renumber <n>` moves yours)
#   - its frontmatter has anything but `code: [paths]`, or a path there doesn't exist
#   - a relative link in an ADR doesn't resolve
#   - anything in the repo cites an ADR that doesn't exist ("ADR 0012", "ADRs 0012 and
#     0013", "decision record 12", or a docs/adr/ file). Research notes (research/, docs/research/) are a record
#     of their time and are skipped, as are links pinned to a commit (/blob/<sha>/).
#   - the index in docs/adr/README.md isn't what this script would write (`--fix`
#     rewrites it)
#
# Prints, without failing, which ADRs cover the paths this branch changes, so you read
# them first. Rules: docs/adr/README.md. Bash 3.2 and BSD awk, like the Mac ships.
set -uo pipefail

fix=0
base_ref="origin/main"
while (($#)); do
    case "$1" in
        --fix) fix=1 ;;
        --base) base_ref="$2"; shift ;;
        *) echo "adr-check: unknown option $1 (try --fix or --base <ref>)" >&2; exit 2 ;;
    esac
    shift
done

cd "$(git rev-parse --show-toplevel)"
dir="docs/adr"
readme="$dir/README.md"
errors=()
err() { errors+=("$1"); }

shopt -s nullglob
files=("$dir"/[0-9][0-9][0-9][0-9]-*.md)
shopt -u nullglob

numbers=" "
index=""
for f in "${files[@]}"; do
    name=$(basename "$f")
    [[ "$name" =~ ^([0-9]{4})-[a-z0-9]+(-[a-z0-9]+)*\.md$ ]] || { err "$name: name it NNNN-lowercase-slug.md"; continue; }
    num=${BASH_REMATCH[1]}
    n=$((10#$num))
    [[ "$numbers" == *" $num "* ]] && err "$name: another ADR already has number $num"
    numbers+="$num "

    # Frontmatter: optional, and only `code: [...]`.
    code=""
    if [[ "$(head -1 "$f")" == "---" ]]; then
        front=$(awk 'NR > 1 && $0 == "---" { exit } NR > 1 { print }' "$f")
        while IFS= read -r line; do
            [[ -z "$line" ]] && continue
            if [[ "$line" =~ ^code:\ *\[(.*)\]$ ]]; then
                code=$(tr ',' '\n' <<<"${BASH_REMATCH[1]}" | sed 's/^ *//; s/ *$//' | grep -v '^$' || true)
            else
                err "$name: frontmatter has only code: [paths], not: $line"
            fi
        done <<<"$front"
        body=$(awk 'NR == 1 { next } !done && $0 == "---" { done = 1; next } done { print }' "$f")
    else
        body=$(cat "$f")
    fi
    while IFS= read -r path; do
        [[ -z "$path" ]] && continue
        [[ -e "$path" ]] || err "$name: code path $path doesn't exist"
    done <<<"$code"

    heading=$(grep -m1 '^# ' <<<"$body" || true)
    if [[ "$heading" =~ ^#\ ([0-9]+)\.\ (.+)$ ]] && ((10#${BASH_REMATCH[1]} == n)); then
        title=${BASH_REMATCH[2]}
    else
        err "$name: its first heading should be \"# $n. <the decision>\""
        title=$name
    fi

    # Relative links inside the ADR.
    while IFS= read -r link; do
        target=${link%%#*}
        [[ -z "$target" || "$target" == *://* || "$target" == mailto:* ]] && continue
        [[ -e "$dir/$target" ]] || err "$name: link $link doesn't resolve"
    done < <(grep -oE '\]\([^)]+\)' <<<"$body" | sed -E 's/^\]\(//; s/\)$//')

    # Another ADR with this number on the base branch.
    if git rev-parse -q --verify "$base_ref" >/dev/null; then
        other=$(git ls-tree --name-only "$base_ref" "$dir/" 2>/dev/null | grep -E "^$dir/$num-" | grep -vxF "$f" | head -1 || true)
        [[ -n "$other" ]] && err "$name: number $num is already $base_ref's $(basename "$other"). Run scripts/adr-new.sh --renumber $num"
    fi

    paths=$(tr '\n' ' ' <<<"$code" | sed 's/ *$//; s/ /, /g')
    index+="| [$num]($name) | $title | ${paths:-—} |"$'\n'
done

# Citations of ADRs that don't exist, anywhere but research notes and this script.
while IFS= read -r hit; do
    where=${hit%%:*}
    rest=${hit#*:}
    lineno=${rest%%:*}
    text=${rest#*:}
    for num in $(grep -oE '\b(ADRs?|[Dd]ecision records?) [0-9]{1,4}((, | and | or |–|-|/)[0-9]{1,4})*' <<<"$text" |
        grep -oE '[0-9]{1,4}'); do
        padded=$(printf '%04d' "$((10#$num))")
        [[ "$numbers" == *" $padded "* ]] || err "$where:$lineno cites ADR $num, which doesn't exist"
    done
    for file in $(grep -oE '[^ (`"/]*adr/[0-9]{4}-[a-z0-9-]+\.md' <<<"$text" | grep -v '/blob/\|/tree/'); do
        [[ -e "$dir/$(basename "$file")" ]] || err "$where:$lineno links $(basename "$file"), which doesn't exist"
    done
done < <(git grep -nIE '\b(ADRs?|[Dd]ecision records?) [0-9]{1,4}|adr/[0-9]{4}-' -- . ':!research' ':!docs/research' \
    ':!scripts/adr-check.sh' 2>/dev/null |
    grep -vE 'github\.com/[^ )]*/(blob|tree)/[0-9a-f]{7,}/' || true)

# The index.
start='<!-- adr-index:start (scripts/adr-check.sh --fix writes this table) -->'
end='<!-- adr-index:end -->'
table="| ADR | Decision | Covers |"$'\n'"|---|---|---|"$'\n'"$index"
current=$(awk -v s="$start" -v e="$end" '$0 == s { on = 1; next } $0 == e { on = 0 } on' "$readme")
if [[ "$current" != "${table%$'\n'}" ]]; then
    if ((fix)); then
        tmp=$(mktemp "${TMPDIR:-/tmp}/adr-index.XXXXXX")
        awk -v s="$start" -v e="$end" -v t="$table" '
            $0 == s { print; printf "%s", t; skip = 1; next }
            $0 == e { skip = 0 }
            !skip' "$readme" >"$tmp" && mv "$tmp" "$readme"
        echo "adr-check: rewrote the index in $readme"
    else
        err "README.md: the index is out of date. Run scripts/adr-check.sh --fix"
    fi
fi

# Which ADRs cover what this branch changes.
if git rev-parse -q --verify "$base_ref" >/dev/null; then
    changed=$( { git diff --name-only "$(git merge-base "$base_ref" HEAD)"; git ls-files --others --exclude-standard; } | sort -u)
    for f in "${files[@]}"; do
        hits=""
        while IFS= read -r path; do
            [[ -z "$path" ]] && continue
            match=$(grep -E "^${path%/}(/|$)" <<<"$changed" | head -3 | tr '\n' ' ')
            [[ -n "$match" ]] && hits+="$match"
        done < <(sed -n 's/^code: *\[\(.*\)\]$/\1/p' "$f" | tr ',' '\n' | sed 's/^ *//; s/ *$//')
        [[ -n "$hits" ]] && echo "  note: read $(basename "$f") before changing ${hits% }"
    done
fi

if ((${#errors[@]})); then
    echo "adrs: ${#errors[@]} problem(s)"
    printf '  %s\n' "${errors[@]}"
    exit 1
fi
echo "adrs: ${#files[@]} ok"
