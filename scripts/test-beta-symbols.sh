#!/usr/bin/env bash
# Use the selected Xcode's real binaries and dSYMs, without signing anything.
set -euo pipefail
check="$(cd "$(dirname "$0")" && pwd)/beta-symbols.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

reject() {
    local reason
    if reason=$("$check" "$2" "$3" 2>&1) || [[ $reason != *"$1"* ]]; then
        echo "Expected $1 for $2 and $3, got '$reason'" >&2
        exit 1
    fi
}
echo 'static int value(void) { return 1; } int main(void) { return value(); }' > app.c
xcrun clang -g -arch arm64 -arch x86_64 app.c -o app
xcrun strip -o stripped app
symbols=app.dSYM/Contents/Resources/DWARF/app
"$check" stripped "$symbols"
reject "not stripped" app "$symbols"
xcrun lipo "$symbols" -thin arm64 -output thin
reject "UUID" stripped thin
echo 'int main(void) { return 2; }' > other.c
xcrun clang -g -arch arm64 -arch x86_64 other.c -o other
reject "UUID" stripped other.dSYM/Contents/Resources/DWARF/other
reject "missing" stripped absent
echo "beta-symbols: 5 cases pass"
