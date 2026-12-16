#!/usr/bin/env bash
# All 18 runs: 3 waves (replicates), each 3 conditions x 2 tasks at once. Needs ABLATION_WORK.
set -u
here=$(cd "$(dirname "$0")" && pwd)
failed=0
for rep in 1 2 3; do
  pids=()
  for c in A B C; do for t in t1 t2; do "$here/run-one.sh" "$c" "$t" "$rep" & pids+=($!); done; done
  for p in "${pids[@]}"; do wait "$p" || failed=1; done
  ((failed)) && { echo "a run failed to start; stopping" >&2; exit 1; }
done
echo ALL DONE >>"$ABLATION_WORK/runs/done.txt"
