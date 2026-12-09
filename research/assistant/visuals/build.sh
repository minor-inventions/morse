#!/usr/bin/env bash
# Builds the spike into .build/visuals (absolute paths, so it finds questions.json and web/).
set -euo pipefail
cd "$(dirname "$0")"
[ -f web/mermaid.min.js ] || ./fetch.sh
mkdir -p .build
xcrun swiftc -O -swift-version 5 "$PWD"/*.swift -o .build/visuals
