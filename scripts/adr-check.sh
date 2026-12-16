#!/usr/bin/env bash
# adr-check.sh [--base <ref>]: keeps docs/adr/ honest. Part of `just check`.
#
# Fails when:
#   - an ADR's file name isn't NNNN-slug.md, or its heading isn't "# N. Title" with the
#     same number, or two ADRs share a number
#   - its number is a different ADR on origin/main (two branches picked the same one:
#     rename yours to `scripts/adr-new.sh --next`)
#   - its frontmatter has anything but `code: [paths]`, or a path there doesn't exist
#   - a relative link in an ADR doesn't resolve
#   - anything in the repo cites an ADR that doesn't exist ("ADR 0012", "ADRs 0012 and
#     0013", "decision record 12", or a docs/adr/ file), even across a line break.
#     Research notes (research/, docs/research/) are a record of their time and are
#     skipped, as are links pinned to a commit (/blob/<sha>/).
#
# Prints, without failing, which ADRs cover the paths this branch changes, so you read
# them first. Rules: docs/adr/README.md. Bash 3.2 and BSD awk, like the Mac ships.
set -uo pipefail

base_ref="origin/main"
while (($#)); do
    case "$1" in
        --base) base_ref="$2"; shift ;;
        *) echo "adr-check: unknown option $1 (try --base <ref>)" >&2; exit 2 ;;
    esac
    shift
done

cd "$(git rev-parse --show-toplevel)"
dir="docs/adr"
errors=()
err() { errors+=("$1"); }

shopt -s nullglob
files=("$dir"/[0-9][0-9][0-9][0-9]-*.md)
shopt -u nullglob

numbers=" "
codes=()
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
        [[ -n "$other" ]] && err "$name: number $num is already $base_ref's $(basename "$other"). Rename yours to scripts/adr-new.sh --next"
    fi
    codes+=("$name"$'\n'"$code")
done

# Citations of ADRs that don't exist, in every text file but research notes and this script.
# Each file is read whole, so a citation wrapped onto the next line still counts. Prints
# "file:line:number" or "file:line:file name"; links pinned to a commit are left out.
while IFS= read -r hit; do
    where=${hit%%:*}
    rest=${hit#*:}
    lineno=${rest%%:*}
    cited=${rest#*:}
    if [[ "$cited" == *.md ]]; then
        [[ -e "$dir/$cited" ]] || err "$where:$lineno links $cited, which doesn't exist"
    else
        [[ "$numbers" == *" $(printf '%04d' "$((10#$cited))") "* ]] || err "$where:$lineno cites ADR $cited, which doesn't exist"
    fi
done < <(skip=(-- . ':!research' ':!docs/research' ':!scripts/adr-check.sh')
    { git ls-files -z "${skip[@]}"; git ls-files -z --others --exclude-standard "${skip[@]}"; } |
    xargs -0 perl -0777 -ne '
        next if /\0/;  # binary
        s{github\.com/\S*?/(?:blob|tree)/[0-9a-f]{7,}/\S*}{ " " x length($&) }ge;
        my $text = $_;
        while ($text =~ /\b(?:ADRs?|[Dd]ecision\s+records?)\s+([0-9]{1,4}(?:(?:,\s+|\s+and\s+|\s+or\s+|\x{2013}|\xe2\x80\x93|-|\/)[0-9]{1,4})*)/g) {
            my ($list, $at) = ($1, $-[0]);
            my $line = 1 + (substr($text, 0, $at) =~ tr/\n//);
            print "$ARGV:$line:$_\n" for $list =~ /([0-9]{1,4})/g;
        }
        while ($text =~ m{adr/([0-9]{4}-[a-z0-9-]+\.md)}g) {
            my $line = 1 + (substr($text, 0, $-[0]) =~ tr/\n//);
            print "$ARGV:$line:$1\n";
        }' 2>/dev/null || true)

# Which ADRs cover what this branch changes.
if git rev-parse -q --verify "$base_ref" >/dev/null; then
    changed=$( { git diff --name-only "$(git merge-base "$base_ref" HEAD)"; git ls-files --others --exclude-standard; } | sort -u)
    for entry in ${codes[@]+"${codes[@]}"}; do
        hits=""
        while IFS= read -r path; do
            [[ -z "$path" ]] && continue
            match=$(grep -E "^${path%/}(/|$)" <<<"$changed" | head -3 | tr '\n' ' ')
            [[ -n "$match" ]] && hits+="$match"
        done < <(tail -n +2 <<<"$entry")
        [[ -n "$hits" ]] && echo "  note: read ${entry%%$'\n'*} before changing ${hits% }"
    done
fi

if ((${#errors[@]})); then
    echo "adrs: ${#errors[@]} problem(s)"
    printf '  %s\n' "${errors[@]}"
    exit 1
fi
echo "adrs: ${#files[@]} ok"
