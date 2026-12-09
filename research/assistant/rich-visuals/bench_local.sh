#!/bin/bash
# Times local image generation on this Mac with mflux (MLX). No network after the first
# model download, no keys. Writes results/local-<model>-<n>.png and results/local.tsv.
# Needs: python3 -m venv .venv && .venv/bin/pip install mflux   (or VENV=/path/to/venv)
# Usage: bench_local.sh [model] [steps] [width] [height]
set -e
cd "$(dirname "$0")"
VENV=${VENV:-.venv}
MODEL=${1:-flux2-klein-4b}
STEPS=${2:-4}
W=${3:-1024}
H=${4:-768}
mkdir -p results
PROMPTS=(
  "A clear educational infographic titled 'How a Refrigerator Works': an open fridge in cutaway, the compressor, condenser coils on the back, expansion valve and evaporator coils, arrows showing refrigerant flow and heat leaving into the room, each part labelled in clean sans-serif text, flat illustration on white"
  "A labelled cutaway side view of a petrol car showing battery, engine, transmission, driveshaft, differential and fuel tank, clean technical illustration with a few colours, white background"
  "How a four-stroke engine works: four small panels showing intake, compression, power and exhaust, each panel labelled, simple flat diagram style"
)
for i in "${!PROMPTS[@]}"; do
  out="results/local-$MODEL-$i.png"
  start=$(python3 -c 'import time; print(time.time())')
  "$VENV/bin/mflux-generate-flux2" --model "$MODEL" -q 4 --steps "$STEPS" \
    --width "$W" --height "$H" --seed 7 --prompt "${PROMPTS[$i]}" --output "$out" > "results/local-$MODEL-$i.log" 2>&1
  end=$(python3 -c 'import time; print(time.time())')
  secs=$(python3 -c "print(round($end-$start,1))")
  echo -e "$MODEL\t$STEPS\t${W}x$H\t$i\t$secs" | tee -a results/local.tsv
done
