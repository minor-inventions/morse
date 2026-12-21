#!/usr/bin/env bash
# Publication already succeeded. A notification failure must never prompt a rebuild.
set -euo pipefail

if [[ -z "${GH_TOKEN:-}" ]]; then
    echo "::warning::HOMEBREW_DISPATCH_TOKEN is unset. The daily Homebrew sync will pick up this release."
elif ! gh workflow run update-morse.yml --repo minor-inventions/homebrew-tap --ref main; then
    echo "::warning::Homebrew notification failed. Run Update Morse casks manually or wait for the daily sync."
fi
