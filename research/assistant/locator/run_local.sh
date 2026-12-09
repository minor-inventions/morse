#!/bin/bash
# Every local contender, one model at a time (memory). Writes results/*.jsonl.
# Needs: python3 -m venv .venv && .venv/bin/pip install mlx-vlm; data from fetch_screenspot.py
# and the mocks; the runner built (swift build -c release --product morse-locate).
set -e
cd "$(dirname "$0")"
L=../../../Packages/MorseKit/.build/release/morse-locate
PY=".venv/bin/python -I"
QWEN=mlx-community/Qwen3-VL-4B-Instruct-4bit
GROUND=${GROUNDER:-mlx-community/Holo2-4B-4bit}
$L --numbered data/mocks.json data/numbered
for set in mocks screenspot; do
  pre=$([ $set = screenspot ] && echo ssp- || true)
  $L data/$set.json results/${pre}locator.jsonl
  $L data/$set.json results/${pre}locator-elements.jsonl --only elements
  $L data/$set.json results/${pre}locator-text.jsonl --only text
  $PY bench_models.py pixels $QWEN data/$set.json results/${pre}pixels-qwen.jsonl
  $PY bench_models.py describe $QWEN data/$set.json results/${pre}describe-qwen.jsonl
  $L results/${pre}describe-qwen.jsonl.refs.json results/${pre}describe-qwen-locator.jsonl --name "qwen describes, locator finds"
  [ $set = mocks ] && $PY bench_models.py numbered $QWEN data/$set.json results/numbered-qwen.jsonl
  $PY bench_models.py grounder $GROUND data/$set.json results/${pre}grounder.jsonl
  python3 -I combine.py results/${pre}locator.jsonl results/${pre}grounder.jsonl results/${pre}locator-then-grounder.jsonl
done
python3 -I native.py results/pixels-qwen.jsonl data/mocks.json results/pixels-qwen-native.jsonl
python3 -I native.py results/ssp-pixels-qwen.jsonl data/screenspot.json results/ssp-pixels-qwen-native.jsonl
python3 -I score.py --json results/summary.json > results/summary.md
