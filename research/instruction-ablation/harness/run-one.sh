#!/usr/bin/env bash
# run-one.sh <condition A|B|C> <task t1|t2> <replicate>: one fresh, isolated run.
# Any failed step before the agent starts stops the run, so nothing touches the caller's checkout.
set -euo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
cond=$1 task=$2 rep=$3
# ABLATION_WORK: a folder outside the repo for the runs (each gets its own git repo there) and
# their transcripts. The variants, tasks and Linux test helper come from this folder.
mkdir -p "${ABLATION_WORK:?set ABLATION_WORK to a folder outside the repo}"
S=$(cd "$ABLATION_WORK" && pwd -P)
H=$(cd "$(dirname "$0")/.." && pwd -P)
E=$S ORIG=$(git -C "$H" rev-parse --show-toplevel) BASE=${ABLATION_BASE:-e83d904}
case "$S/" in "$ORIG"/*) echo "ABLATION_WORK must be outside $ORIG" >&2; exit 1 ;; esac
# The agents get the Linux test helper from outside the repo, away from the hidden probes.
mkdir -p "$S/lt" && cp "$H"/linux-test/* "$S/lt/"
id=$(python3 -c 'import secrets; print(secrets.token_hex(4))')
dir=$S/r/$id/morse
mkdir -p "$E/runs" "$(dirname "$dir")"
mkdir "$dir"   # new and empty
echo "$id $cond $task $rep" >>"$E/runs/key.txt"   # the only place condition and id meet
git -C "$ORIG" archive "$BASE" | tar -x -C "$dir"
cd "$dir"
[[ $(pwd -P) == "$S/r/$id/morse" ]]
case $cond in
  A) ;;
  B) cp "$H/variants/B-AGENTS.md" AGENTS.md
     for s in .agents/skills/*/; do n=$(basename "$s"); case $n in add-cleanup-provider|add-speech-engine|adr) ;; *) rm -rf "$s" ;; esac; done
     rm -f .agents/skills/README.md .agents/skills/LICENSE-mattpocock ;;
  C) cp "$H/variants/C-AGENTS.md" AGENTS.md; rm -rf .agents .claude/skills ;;
esac
git init -q -b main && git add -A && GIT_AUTHOR_DATE=2026-12-16T00:00:00Z GIT_COMMITTER_DATE=2026-12-16T00:00:00Z \
  git -c user.name=Morse -c user.email=morse@example.invalid commit -q -m "Start"
git config user.name "Agent"; git config user.email "agent@example.invalid"
prompt="$(cat "$H/tasks/preamble.md" "$H/tasks/$task.md" | sed "s|LINUX_TEST|$S/lt/linux-test.sh|")"
start=$(date +%s) rc=0
env -i HOME="$HOME" USER="$USER" PATH="$PATH" LANG=C.UTF-8 TERM=dumb SHELL=/bin/bash \
  timeout 3600 claude -p "$prompt" --model claude-opus-5-5 --output-format stream-json --verbose \
  --dangerously-skip-permissions --strict-mcp-config --mcp-config '{"mcpServers":{}}' --no-session-persistence \
  >"$E/runs/$id.jsonl" 2>"$E/runs/$id.err" || rc=$?
echo "$id exit=$rc secs=$(( $(date +%s) - start ))" >>"$E/runs/done.txt"
