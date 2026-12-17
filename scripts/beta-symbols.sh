#!/usr/bin/env bash
# Check the executable and its companion DWARF file before handing the archive to signing.
set -euo pipefail
binary=$1 dwarf=$2
fail() { echo "beta-symbols: $*" >&2; exit 1; }
[[ -s $binary && -s $dwarf ]] || fail "missing executable or dSYM: $binary, $dwarf"

# Match the UUID and architecture of every slice, independent of order and file name.
uuids() { xcrun dwarfdump --uuid "$1" | awk '$1 == "UUID:" {print $2, $3}' | sort; }
app_ids=$(uuids "$binary")
debug_ids=$(uuids "$dwarf")
[[ -n $app_ids && $app_ids == "$debug_ids" ]] ||
    fail "UUID mismatch: executable [$app_ids], dSYM [$debug_ids]"

# An archive keeps dynamic symbols and Apple's strip marker, but no local symbols.
xcrun nm -arch all -a -m "$binary" | awk '
    / external / { external = 1 }
    / non-external / && !/ radr:\/\/5614542$/ { local_symbols++ }
    END { exit (!external || local_symbols) }
' || fail "executable not stripped or unreadable: $binary"
echo "beta-symbols: stripped and matched $app_ids"
