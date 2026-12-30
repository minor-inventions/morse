# The pinned Blood compiler, for the scripts that build with it. Source it, then call find_blood.
# Blood is pre-alpha and changes daily, so this is one version, and these bytes. It's downloaded
# once per machine (140 MB) unless Blood's own installer already put it in ~/.blood.
#
# The script that sources this removes everything in the `scratch` array when it exits.

version=0.0.26
case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) platform=macos-arm64 sum=d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028 ;;
    Linux-x86_64) platform=linux-x86_64 sum=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 ;;
    Linux-aarch64) platform=linux-arm64 sum=5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870 ;;
    *) echo "blood: $version doesn't run on $(uname -sm)" >&2; exit 1 ;;
esac
if [[ $(uname -s) == Darwin ]]; then cache="$HOME/Library/Caches/morse"; else cache="${XDG_CACHE_HOME:-$HOME/.cache}/morse"; fi
sha() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

# Sets `blood` to the pinned compiler, downloading it if this machine doesn't have it.
find_blood() {
    local installed="$HOME/.blood/toolchains/v$version" own="$cache/blood-$version-$platform" temp
    # The installer writes the checksum of the archive it unpacked.
    if [[ -x $installed/blood && $(cat "$installed/.archive-sha256" 2>/dev/null) == "$sum" ]]; then
        blood=$installed/blood
        return
    fi
    if [[ ! -x $own/blood ]]; then
        mkdir -p "$cache"
        temp=$(mktemp -d "$cache/.blood.XXXXXXXX")
        scratch+=("$temp")
        echo "blood: downloading Blood $version"
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 -o "$temp/blood.tar.gz" \
            "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$platform.tar.gz"
        [[ $(sha "$temp/blood.tar.gz" | cut -d' ' -f1) == "$sum" ]] || { echo "blood: Blood's download has an unexpected checksum" >&2; exit 1; }
        mkdir "$temp/blood"
        tar -xzf "$temp/blood.tar.gz" -C "$temp/blood"
        # Another worktree may have finished first; either copy will do.
        mv "$temp/blood" "$own" 2>/dev/null || [[ -x $own/blood ]] || { echo "blood: couldn't install Blood at $own" >&2; exit 1; }
    fi
    blood=$own/blood
}

export BLOOD_TOOLCHAIN=local BLOOD_OFFLINE=1
# Blood compiles through clang. Swift ships one, for a Linux machine without its own.
if [[ -z ${BLOOD_CC:-} ]] && ! command -v clang >/dev/null && command -v swift >/dev/null; then
    BLOOD_CC="$(dirname "$(readlink -f "$(command -v swift)")")/clang"
    export BLOOD_CC
fi
