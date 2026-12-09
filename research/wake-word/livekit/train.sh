#!/usr/bin/env bash
# Trains the "hey Morse" wake word with LiveKit WakeWord (ADR 0018), for Savi to run:
#
#     research/wake-word/livekit/train.sh
#
# What it does, about 50 minutes on an M4 Pro:
#   1. Gets the LiveKit Cloud project's keys with `lk app env -w` into a private temp
#      folder, loads them into this script's own environment, and deletes the file at once.
#      The keys are never printed, logged or written anywhere else.
#   2. `livekit-wakeword setup --eval`: makes about 2,800 short clips of speech through
#      LiveKit Inference TTS (the phrase in many voices, the hard negatives in
#      hey_morse.yaml, everyday sentences, and a held-out test set). This is the only part
#      that uses the LiveKit account. ~10 min.
#   3. `livekit-wakeword train`: trains on this Mac's GPU, no LiveKit. ~36 min.
#   4. `livekit-wakeword eval`: scores the model on the held-out test set. ~3 min.
#
# Writes research/wake-word/livekit/out/: hey_morse.onnx, eval.json and train.log
# (progress only). Everything else it downloads is cached under ~/.cache/livekit-wakeword
# and research/wake-word/livekit/work/ (both outside git). Run it again and it reuses what's
# done. Needs: `brew install livekit-cli` and `lk cloud auth` (both done).
set -euo pipefail
set +x # never trace: a traced line could show a key

here=$(cd "$(dirname "$0")" && pwd)
project=${MORSE_LIVEKIT_PROJECT:-savi-preview}
venv="$here/.venv"
out="$here/out"
work="$here/work"
log="$out/train.log"
mkdir -p "$out" "$work"

say_step() { printf '\n== %s\n' "$1" | tee -a "$log"; }
# Progress only: drops the HTTP chatter of the downloads.
# Also blanks the keys and any auth header, should a tool ever print one on an error.
progress() {
    grep --line-buffered -v -i -e "HTTP Request" -e "authorization" -e "bearer" |
        awk 'function blank(t) { while (t != "" && (i = index($0, t)) > 0)
                $0 = substr($0, 1, i - 1) "[redacted]" substr($0, i + length(t)) }
            { blank(ENVIRON["LIVEKIT_API_KEY"]); blank(ENVIRON["LIVEKIT_API_SECRET"]); print; fflush() }' || true
}

if [[ ! -x "$venv/bin/livekit-wakeword" ]]; then
    say_step "Setting up Python (once)"
    python3.12 -m venv "$venv"
    "$venv/bin/pip" install -q --upgrade pip
    "$venv/bin/pip" install -q -r "$here/requirements.txt"
fi

say_step "Downloading noise, rooms and encoders (cached after the first run)"
"$venv/bin/python" -I "$here/prefetch.py" 2>&1 | progress | tee -a "$log"

say_step "Getting the LiveKit project's keys for $project (in a private temporary folder, deleted at once)"
secrets=$(mktemp -d)
trap 'rm -rf "$secrets"' EXIT INT TERM
chmod 700 "$secrets"
printf 'LIVEKIT_URL=\nLIVEKIT_API_KEY=\nLIVEKIT_API_SECRET=\n' >"$secrets/.env.example"
if ! lk app env --project "$project" -w -o -y -q -e "$secrets/.env.example" -d "$secrets/env" "$secrets" \
    >/dev/null 2>&1; then
    echo "Couldn't get the keys for LiveKit project \"$project\". Run \`lk cloud auth\`, then this again." >&2
    echo "(Another project: MORSE_LIVEKIT_PROJECT=<name> $0)" >&2
    exit 1
fi
for key in LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET; do
    if ! grep -q "^$key=..*" "$secrets/env"; then
        echo "The LiveKit project's settings came back without $key. Run \`lk cloud auth\`, then this again." >&2
        exit 1
    fi
done
set -a
# shellcheck disable=SC1091
source "$secrets/env"
set +a
rm -rf "$secrets"
echo "keys loaded" | tee -a "$log"
if [[ ${MORSE_TRAIN_DRY:-} == 1 ]]; then
    echo "dry run: stopping before anything is sent to LiveKit"
    exit 0
fi

cd "$work"
config="$here/hey_morse.yaml"
lkw() { "$venv/bin/livekit-wakeword" "$@"; }

say_step "Making speech with LiveKit TTS (~2,800 clips, ~10 min)"
lkw setup --config "$config" --eval 2>&1 | progress | tee -a "$log"

# The keys aren't needed past this point.
unset LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET

say_step "Training on this Mac's GPU (~36 min)"
lkw train --config "$config" 2>&1 | progress | tee -a "$log"

say_step "Scoring on the held-out test set (~3 min)"
lkw eval --config "$config" --json 2>>"$log" >"$out/eval.json"
"$venv/bin/python" -I - "$out/eval.json" <<'EOF' | tee -a "$log"
import json, sys
summary = json.load(open(sys.argv[1]))
print("bench score:", summary.get("score"))
for key, value in summary.items():
    if key != "score" and not isinstance(value, (dict, list)):
        print(f"{key}: {value}")
EOF

say_step "Done"
ls -lh "$out/hey_morse.onnx" | tee -a "$log"
echo "Tell the coordinator session it's done: the model is in research/wake-word/livekit/out/."
