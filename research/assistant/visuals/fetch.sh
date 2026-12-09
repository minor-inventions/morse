#!/usr/bin/env bash
# Mermaid 12.4.1 (MIT) from npm, checked against its hash. Research only: never committed,
# and the app would bundle its own copy, never fetch it.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
curl -fsSL https://registry.npmjs.org/mermaid/-/mermaid-12.4.1.tgz -o "$tmp/m.tgz"
echo "451500a73f3f24f6c973ba489dd12cdefa393511d14c3425037b5ba022a34dd6  $tmp/m.tgz" | shasum -a 256 -c -
tar -xzf "$tmp/m.tgz" -C "$tmp" package/dist/mermaid.min.js
cp "$tmp/package/dist/mermaid.min.js" web/
rm -rf "$tmp"
