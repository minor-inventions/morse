#!/usr/bin/env bash
# rich-canvas.sh: ADR 0039's before and after, in one command, run by you with your keys.
#
#   research/assistant/visuals/rich-canvas.sh
#
# 1. Sends the 30 questions in questions.json to GPT-6 Luna, GPT-6.1 Terra, Claude Haiku 5.5
#    and Claude Sonnet 5.5, twice each: with the canvas prompt from before ADR 0039 (main at
#    e938bc5) and with this checkout's. Prints the cost first (about $3) and asks y/n; nothing
#    is sent before a yes. Keys come from the environment (ANTHROPIC_API_KEY, OPENAI_API_KEY)
#    or else from the ones saved in Morse's Settings: macOS may ask you once to allow
#    `security` to read them. They're never printed or written anywhere.
# 2. Draws every answer as the picture it ends on (`morse-marks --stills`): the before answers
#    with the sandbox and shell from before (a throwaway checkout of e938bc5 in .build/), the
#    after answers with this checkout's. One contact sheet per model and run.
#
# Everything lands in research/assistant/visuals/results/cloud-rich/:
#   before/<model>.jsonl, after/<model>.jsonl   the answers, with when each piece arrived
#   before/summary.md, after/summary.md         how often each model drew, and how fast
#   before/<model>/sheet.png, after/<model>/sheet.png   the contact sheets
# A run cut short picks up where it stopped (answers already saved aren't sent again).
set -euo pipefail

before=e938bc5
here="$(cd "$(dirname "$0")" && pwd)"
root="$(git -C "$here" rev-parse --show-toplevel)"
out="${RICH_CANVAS_OUT:-$here/results/cloud-rich}"
cd "$here"

if [[ ! -x .venv/bin/python ]]; then
    python3 -m venv .venv
    .venv/bin/pip install -q anthropic openai
fi

# RICH_CANVAS_DRAW_ONLY=1 skips the bench and only draws what's in $out (a rehearsal sends nothing).
[[ -n "${RICH_CANVAS_DRAW_ONLY:-}" ]] || .venv/bin/python -I bench_cloud.py --keychain --approach canvas \
    --claude claude-haiku-5-5 claude-sonnet-5-5 --openai gpt-6-luna gpt-6.1-terra \
    --compare "$before" --out "$out"

echo "rich-canvas: drawing the after pages"
(cd "$root/Packages/MorseKit" && swift build --force-resolved-versions --product morse-marks >/dev/null)
for answers in "$out"/after/*.jsonl; do
    model=$(basename "$answers" .jsonl)
    "$root/Packages/MorseKit/.build/debug/morse-marks" "$out/after/$model" --stills "$answers" --approach canvas
done

echo "rich-canvas: drawing the before pages, in a checkout of $before"
old="$root/.build/rich-canvas-before"
git -C "$root" worktree remove --force "$old" 2>/dev/null || true
git -C "$root" worktree add --detach --quiet "$old" "$before"
trap 'git -C "$root" worktree remove --force "$old" 2>/dev/null || true' EXIT
# The stills tool is new, so it comes from this checkout; the shell and sandbox it draws with are the old ones.
cp "$root/Packages/MorseKit/Sources/morse-marks/Stills.swift" "$root/Packages/MorseKit/Sources/morse-marks/main.swift" \
    "$old/Packages/MorseKit/Sources/morse-marks/"
(cd "$old" && scripts/seed-packages.sh >/dev/null 2>&1 || true)
(cd "$old/Packages/MorseKit" && swift build --force-resolved-versions --product morse-marks >/dev/null)
for answers in "$out"/before/*.jsonl; do
    model=$(basename "$answers" .jsonl)
    "$old/Packages/MorseKit/.build/debug/morse-marks" "$out/before/$model" --stills "$answers" --approach canvas
done

echo "rich-canvas: done. Contact sheets: $out/{before,after}/<model>/sheet.png"
