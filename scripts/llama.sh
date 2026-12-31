# shellcheck shell=bash
# shellcheck disable=SC2154 # sourced after scripts/blood.sh, in the caller’s build directory
# Shared build for the cleanup worker and the offline benchmark.
case "$platform" in
    linux-x86_64) target=ubuntu-x64; ext=so; digest=c6d9e1fc078b2e0de8321f014c93356b2495ccc4522482e255e5f45b161c4fe5 ;;
    macos-arm64) target=macos-arm64; ext=dylib; digest=00d8e5e170b6a7a8eee03b3ba10d630a93c9a533906bff896550b654cf65c1e8 ;;
    *) echo "Requires x86-64 Linux or Apple silicon" >&2; exit 2 ;;
esac
find_blood >&2
if [[ $platform == linux-* && -z ${BLOOD_CC:-} ]] && ! clang --version >/dev/null 2>&1 && command -v mise >/dev/null; then
    BLOOD_CC="$(mise where swift)/usr/bin/clang"
    export BLOOD_CC
fi
tmpdir=$(mktemp -d)
work="$tmpdir/src"
scratch+=("$tmpdir")
mkdir -p "$work/vendor/lib" "$work/vendor/include"
cp "$here"/*.blood "$root/Cleaner/llama.c" "$work/"
if [[ $here != "$root/Cleaner" ]]; then cp "$root/Cleaner/engine.blood" "$root/Cleaner/prompt.blood" "$work/"; else cp "$here/input.c" "$work/"; fi
cd "$work" || exit 1
"$blood" test --engine vm >&2
[[ $1 != test ]] || exit 0

dir="$cache/cleanup"
mkdir -p "$dir"
fetch() {
    local dest=$1 url=$2 expected=$3 tmp
    if [[ ! -f $dest ]]; then
        tmp=$(mktemp "$dir/download.XXXXXXXX")
        scratch+=("$tmp")
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "$url" -o "$tmp"
        [[ $(sha "$tmp" | cut -d' ' -f1) == "$expected" ]] || { echo "Bad checksum: $url" >&2; exit 1; }
        mv "$tmp" "$dest"
    fi
    [[ $(sha "$dest" | cut -d' ' -f1) == "$expected" ]] || { echo "Bad checksum: $dest" >&2; exit 1; }
}
rev=b13876
archive="llama-$rev-bin-$target.tar.gz"
fetch "$dir/$archive" "https://github.com/ggml-org/llama.cpp/releases/download/$rev/$archive" "$digest"
tar xzf "$dir/$archive" -C "$tmpdir"
export MORSE_LLAMA_LIB="$tmpdir/llama-$rev"
if [[ $platform == linux-* ]]; then export LD_LIBRARY_PATH="$MORSE_LLAMA_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"; fi
cp -L "$MORSE_LLAMA_LIB/libllama.$ext" "$MORSE_LLAMA_LIB/libggml.$ext" vendor/lib/
headers=(include/llama.h ggml/include/{ggml,ggml-cpu,ggml-alloc,ggml-backend,ggml-opt,gguf}.h)
for h in "${headers[@]}"; do
    name=${h##*/}
    if [[ ! -f $dir/$rev-$name ]]; then
        curl -fsSL --retry 2 "https://raw.githubusercontent.com/ggml-org/llama.cpp/$rev/$h" -o "vendor/include/$name"
    else
        cp "$dir/$rev-$name" "vendor/include/$name"
    fi
    cat "vendor/include/$name" >>headers
done
[[ $(sha headers | cut -d' ' -f1) == 85efc426c70c9ebd858f13ce2ab79d3862e226ba3b921290c2143e61b25bb025 ]] || { echo "Bad llama.cpp headers" >&2; exit 1; }
for h in vendor/include/*.h; do cp "$h" "$dir/$rev-${h##*/}"; done
"$blood" build polish.main -o "$work/polish" >&2
