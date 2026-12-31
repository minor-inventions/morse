#!/usr/bin/env bash
# ./run.sh test | ./run.sh spokenly|openwhispr|openwhispr-small|gemma [one-transcript-per-line.txt]
# Results are raw model candidates, in milliseconds and text. No paste or history.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT
# shellcheck source=scripts/blood.sh
. "$here/../../scripts/blood.sh"
case ${1:-} in
    spokenly) repo=spokenly/cleanup-1-gguf; file=cleanup-1-q8_0.gguf; hash=66509e0fe1578d2ac4b0773c79a6c83e8d6f218618dfe11e4532beacd999b6e8 ;;
    openwhispr) repo=OpenWhispr/openwhispr-text-edit-2b-GGUF; file=openwhispr-text-edit-2b-v1-Q4_K_M.gguf; hash=2e5df29a27a68d005b2fc32cc65c879f36b0f3cedf1d38f2e82bc838b6723f98 ;;
    openwhispr-small) repo=OpenWhispr/openwhispr-text-edit-0.8b-GGUF; file=openwhispr-text-edit-0.8b-v1-Q4_K_M.gguf; hash=ff8c0e370a6be9cc4e0cc7937fe2cc14a3257a657d73e72c688e6de5248733a2 ;;
    gemma) repo=ggml-org/gemma-4-E2B-it-GGUF; file=gemma-4-E2B-it-Q4_0.gguf; hash=8e30dff3ac4c8434c49a7036fa15564bdbb6044e42bf04550bf1a096ad7e6a52 ;;
    test) ;;
    *) echo "usage: $0 test | spokenly|openwhispr|openwhispr-small|gemma [input.txt]" >&2; exit 2 ;;
esac
input=${2:-"$here/examples.txt"}
[[ $input == /* ]] || input="$PWD/$input"
root=$(cd "$here/../.." && pwd)
# shellcheck source=scripts/llama.sh
. "$root/scripts/llama.sh"
fetch "$dir/$1.gguf" "https://huggingface.co/$repo/resolve/main/$file" "$hash"
export LD_LIBRARY_PATH="$MORSE_LLAMA_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export DYLD_LIBRARY_PATH="$MORSE_LLAMA_LIB${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
"$work/polish" "$1" "$dir/$1.gguf" "$input"
