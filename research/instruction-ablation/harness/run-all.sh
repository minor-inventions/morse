#!/usr/bin/env bash
# All 18 runs: 3 waves (replicates), each 3 conditions x 2 tasks at once. Needs ABLATION_WORK.
here=$(cd "$(dirname "$0")" && pwd)
for rep in 1 2 3; do
  for c in A B C; do for t in t1 t2; do "$here/run-one.sh" "$c" "$t" "$rep" & done; done
  wait
done
echo ALL DONE >>"$ABLATION_WORK/runs/done.txt"
