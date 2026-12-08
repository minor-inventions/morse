#!/usr/bin/env bash
# adr-check.sh [--fix] [--base <ref>]: keeps docs/adr/ honest. Part of `just check`.
#
# Fails when:
#   - an ADR's frontmatter is missing, has an unknown key, or a bad status, date or list
#   - its heading's number doesn't match its file name, or two ADRs share a number
#   - a number on this branch is already used on origin/main by a different ADR
#     (two branches picked the same one; `scripts/adr-new.sh --renumber <n>` moves yours)
#   - an ADR it names (supersedes, superseded-by, extends, related) doesn't exist
#   - a superseded ADR and its replacement don't point at each other, or the status is
#     "superseded" without a superseded-by (or the other way round)
#   - a path under `code:` or a relative link in an ADR doesn't exist
#   - the index in docs/adr/README.md isn't what this script would write
#     (`--fix` rewrites it)
#
# Prints, without failing:
#   - which ADRs cover the paths this branch changes, so you read them first
#   - an accepted ADR whose body this branch changed (allowed only for the cases in
#     docs/adr/README.md, "Lifecycle")
#   - gaps in the numbers (fine while the missing one is still on an open branch)
#
# Format and rules: docs/adr/README.md. Bash 3.2 and BSD awk, like the Mac ships.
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
notes=()
err() { errors+=("$1"); }

shopt -s nullglob
files=("$dir"/[0-9][0-9][0-9][0-9]-*.md)
shopt -u nullglob
if ((${#files[@]} == 0)); then
    echo "adr-check: no ADRs in $dir"
    exit 1
fi

# One record per ADR, fields split by \037 (empty fields survive `read`, unlike tabs):
#   file num heading title status date deciders area supersedes superseded-by extends
#   related code note problems
# List fields are space-separated; problems are "; "-separated.
records=$(awk '
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function list(v,    out, n, parts, i, x) {
    v = trim(v)
    if (v !~ /^\[.*\]$/) { bad = bad "; " key " must be a [list]"; return "" }
    v = substr(v, 2, length(v) - 2)
    n = split(v, parts, ",")
    out = ""
    for (i = 1; i <= n; i++) { x = trim(parts[i]); if (x != "") out = out (out == "" ? "" : " ") x }
    return out
}
function emit() {
    if (file == "") return
    if (fm_state != 2) bad = bad "; no frontmatter (--- block at the top)"
    for (k in need) if (!(k in seen)) bad = bad "; missing " k
    if (heading == "") bad = bad "; no \"# N. Title\" heading"
    if (bad != "") bad = substr(bad, 3)
    printf "%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n", file, num, heading, title, \
        val["status"], val["date"], val["deciders"], val["area"], val["supersedes"], \
        val["superseded-by"], val["extends"], val["related"], val["code"], val["note"], bad
}
BEGIN {
    split("status date deciders area", r, " "); for (i in r) need[r[i]] = 1
    split("status date deciders area supersedes superseded-by extends related code note", a, " ")
    for (i in a) known[a[i]] = 1
    split("deciders area supersedes superseded-by extends related code", l, " ")
    for (i in l) islist[l[i]] = 1
}
FNR == 1 {
    emit()
    file = FILENAME; num = file; sub(/^.*\//, "", num); num = substr(num, 1, 4)
    fm_state = ($0 == "---") ? 1 : 0
    heading = ""; title = ""; bad = ""
    delete val; delete seen
    next
}
fm_state == 1 && $0 == "---" { fm_state = 2; next }
fm_state == 1 {
    if ($0 ~ /^[ \t]*$/ || $0 ~ /^#/) next
    i = index($0, ":")
    if (i == 0) { bad = bad "; frontmatter line without a key: " $0; next }
    key = trim(substr($0, 1, i - 1)); v = trim(substr($0, i + 1))
    if (!(key in known)) { bad = bad "; unknown key " key; next }
    if (key in seen) bad = bad "; " key " given twice"
    seen[key] = 1
    val[key] = (key in islist) ? list(v) : v
    next
}
heading == "" && /^# / {
    h = substr($0, 3)
    if (match(h, /^[0-9]+\. /)) { heading = substr(h, 1, RLENGTH - 2); title = substr(h, RLENGTH + 1) }
    else { heading = "?"; title = h }
}
END { emit() }
' "${files[@]}")

# Per-ADR checks.
statuses=" proposed accepted rejected deprecated superseded "
areas=" platform license dependencies network privacy storage permissions speech cleanup text pipeline performance ui brand release process "
nums=" "
while IFS=$'\037' read -r file num heading title status date deciders area sup supby ext rel code note problems; do
    name=${file#"$dir/"}
    [[ -n "$problems" ]] && err "$name: $problems"
    [[ "$heading" == "?" ]] && err "$name: heading must start \"# $((10#$num)). \""
    [[ "$heading" != "?" && -n "$heading" && "$((10#$heading))" != "$((10#$num))" ]] &&
        err "$name: heading says $heading, file name says $num"
    [[ -n "$status" && "$statuses" != *" $status "* ]] &&
        err "$name: status \"$status\" isn't one of:$statuses"
    [[ -n "$date" && ! "$date" =~ ^20[0-9]{2}-[01][0-9]-[0-3][0-9]$ ]] && err "$name: date \"$date\" isn't YYYY-MM-DD"
    for a in $area; do
        [[ "$areas" != *" $a "* ]] && err "$name: area \"$a\" isn't one of:$areas(add it to docs/adr/README.md and this script)"
    done
    for p in $code; do
        [[ -e "$p" ]] || err "$name: code path $p doesn't exist"
    done
    [[ "$nums" == *" $num "* ]] && err "$name: number $num is used twice"
    nums+="$num "
    if [[ "$status" == "superseded" && -z "$supby" ]]; then err "$name: status superseded needs superseded-by"; fi
    if [[ -n "$supby" && "$status" != "superseded" ]]; then err "$name: has superseded-by, so status must be superseded"; fi
done <<<"$records"

# Links between ADRs, and back-links for supersedes.
field() { # num, column
    awk -F'\037' -v n="$1" -v c="$2" '$2 == n { print $c }' <<<"$records"
}
while IFS=$'\037' read -r file num _ _ _ _ _ _ sup supby ext rel _; do
    name=${file#"$dir/"}
    for n in $sup $supby $ext $rel; do
        if [[ ! "$n" =~ ^[0-9]{4}$ ]]; then err "$name: \"$n\" should be a four-digit ADR number"; continue; fi
        [[ "$nums" == *" $n "* ]] || err "$name: points at ADR $n, which doesn't exist"
        [[ "$n" == "$num" ]] && err "$name: points at itself"
    done
    for n in $sup; do
        [[ " $(field "$n" 10) " == *" $num "* ]] || err "$name supersedes $n, but $n's superseded-by doesn't list $num"
    done
    for n in $supby; do
        [[ " $(field "$n" 9) " == *" $num "* ]] || err "$name: superseded-by $n, but $n's supersedes doesn't list $num"
    done
done <<<"$records"

# Same number, different ADR on main: two branches picked one number.
if git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    main_files=$(git ls-tree --name-only "$base_ref" "$dir/" 2>/dev/null | grep -E '/[0-9]{4}-' || true)
    for f in "${files[@]}"; do
        n=$(basename "$f" | cut -c1-4)
        other=$(grep -E "/$n-" <<<"$main_files" | grep -vxF "$f" | head -1 || true)
        # If main's file is here too, the duplicate check above already said so.
        if [[ -n "$other" && ! -e "$other" ]]; then
            err "$(basename "$f"): number $n is already ${base_ref}'s $(basename "$other"). Run scripts/adr-new.sh --renumber $n"
        fi
    done
fi

# The index.
index() {
    awk -F'\037' '
    function cap(s) { return toupper(substr(s, 1, 1)) substr(s, 2) }
    function links(list, word,    n, p, i, out) {
        n = split(list, p, " "); out = ""
        for (i = 1; i <= n; i++) out = out (i > 1 ? ", " : "") p[i]
        return out == "" ? "" : word " " out
    }
    { rows[NR] = $0; num[NR] = $2; ext[NR] = $11 }
    END {
        print "| ADR | Decision | Status | Date | Area |"
        print "|---|---|---|---|---|"
        for (r = 1; r <= NR; r++) {
            split(rows[r], f, "\037")
            by = ""
            for (o = 1; o <= NR; o++) if ((" " ext[o] " ") ~ (" " num[r] " ")) by = by (by == "" ? "" : ", ") num[o]
            s = cap(f[5])
            if (f[10] != "") s = "Superseded by " f[10]
            extra = links(f[9], "replaces")
            if (f[11] != "") extra = extra (extra == "" ? "" : "; ") links(f[11], "extends")
            if (by != "") extra = extra (extra == "" ? "" : "; ") "extended by " by
            if (f[14] != "") extra = extra (extra == "" ? "" : "; ") f[14]
            if (extra != "") s = s "; " extra
            area = f[8]; gsub(/ /, ", ", area)
            file = f[1]; sub(/^.*\//, "", file)
            printf "| [%s](%s) | %s | %s | %s | %s |\n", f[2], file, f[4], s, f[6], area
        }
    }' <<<"$records"
}
start='<!-- adr-index:start (scripts/adr-check.sh --fix writes this table) -->'
end='<!-- adr-index:end -->'
if [[ ! -f "$readme" ]] || ! grep -qF "$start" "$readme" || ! grep -qF "$end" "$readme"; then
    err "README.md: needs the index markers ($start … $end)"
else
    want=$(index)
    have=$(awk -v s="$start" -v e="$end" '$0 == e { on = 0 } on { print } $0 == s { on = 1 }' "$readme")
    if [[ "$want" != "$have" ]]; then
        if ((fix)); then
            tmp=$(mktemp -t adr-index)
            printf '%s\n' "$want" >"$tmp"
            awk -v s="$start" -v e="$end" -v t="$tmp" '
                $0 == s { print; while ((getline l < t) > 0) print l; skip = 1; next }
                $0 == e { skip = 0 }
                !skip { print }' "$readme" >"$readme.new" && mv "$readme.new" "$readme"
            rm -f "$tmp"
            echo "adr-check: rewrote the index in $readme"
        else
            err "README.md: the index is out of date. Run scripts/adr-check.sh --fix"
        fi
    fi
fi

# Relative links in every ADR (and the README) resolve.
for f in "${files[@]}" "$readme"; do
    [[ -f "$f" ]] || continue
    while IFS= read -r target; do
        target=${target%%#*}
        [[ -z "$target" ]] && continue
        [[ -e "$dir/$target" ]] || err "${f#"$dir/"}: link to $target doesn't resolve"
    done < <(grep -oE '\]\([^)]+\)' "$f" | sed -E 's/^\]\(//; s/\)$//; s/ .*$//' | grep -vE '^(https?:|mailto:|#)')
done

# Hints (never fail): gaps, edited accepted ADRs, and which ADRs cover what you changed.
prev=0
for n in $nums; do
    n=$((10#$n))
    ((prev > 0 && n > prev + 1)) && notes+=("no ADR $(printf '%04d' $((prev + 1)))$( ((n > prev + 2)) && printf -- '–%04d' $((n - 1)))  (fine while it's on an open branch)")
    prev=$n
done
# An ADR's text below its frontmatter, from its heading on.
body() { awk 'NR == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { fm = 0; next } fm { next } !on && /^#/ { on = 1 } on { print }'; }
if git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    mb=$(git merge-base "$base_ref" HEAD 2>/dev/null || echo "$base_ref")
    changed=$({
        git diff --name-only "$mb"
        git ls-files --others --exclude-standard
    } | sort -u)
    while IFS=$'\037' read -r file num _ title status _ _ _ _ _ _ _ code _; do
        # An accepted ADR whose text below the frontmatter changed.
        if [[ "$status" == "accepted" ]] && git cat-file -e "$mb:$file" 2>/dev/null; then
            body_now=$(body <"$file")
            body_then=$(git show "$mb:$file" | body)
            [[ "$body_now" != "$body_then" ]] &&
                notes+=("$num is accepted and its text changed on this branch. OK for a typo, a link or a row in a list the ADR says grows; a changed decision is a new ADR (docs/adr/README.md, Lifecycle)")
        fi
        [[ "$status" == "superseded" || "$status" == "rejected" ]] && continue
        hits=""
        for p in $code; do
            while IFS= read -r c; do
                [[ -z "$c" ]] && continue
                if [[ "$c" == "$p" || "$c" == "${p%/}/"* ]]; then hits+="${hits:+, }$c"; fi
            done <<<"$changed"
        done
        [[ -n "$hits" ]] && notes+=("read ADR $num ($title) before changing $(cut -c1-120 <<<"$hits")")
    done <<<"$records"
fi

count=${#files[@]}
if ((${#errors[@]})); then
    echo "adrs: ${#errors[@]} problem(s) in $count ADRs"
    printf '  %s\n' "${errors[@]}"
    ((${#notes[@]})) && printf '  note: %s\n' "${notes[@]}"
    exit 1
fi
echo "adrs: $count ok"
((${#notes[@]})) && printf '  note: %s\n' "${notes[@]}"
exit 0
