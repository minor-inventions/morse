#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
here=$root/Cleaner
mkdir -p "$1/lib"
dest=$(cd "$1" && pwd)
scratch=()
trap 'rm -rf ${scratch[@]+"${scratch[@]}"}' EXIT
# shellcheck source=scripts/blood.sh
. "$root/scripts/blood.sh"
# shellcheck source=scripts/llama.sh
. "$root/scripts/llama.sh"
cd "$MORSE_LLAMA_LIB"
if [[ $platform == macos-arm64 ]]; then
    cp -L lib{llama,ggml,ggml-base,ggml-cpu,ggml-blas,ggml-metal,ggml-rpc}.1.dylib "$dest/lib/"
else
    cp -L lib{llama,ggml,ggml-base}.so.1 libggml-cpu-*.so "$dest/lib/"
fi
cp LICENSE "$dest/llama-LICENSE"
install -m755 "$work/polish" "$dest/morse-cleaner"
if [[ ${2:-} == --meeting-search ]]; then
    "$root/Omarchy/meaning/build.sh" "$dest" "$work/vendor"
fi
