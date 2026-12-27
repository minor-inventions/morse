#!/usr/bin/env bash
# ci-setup.sh [--no-metal] [tool...]: get a GitHub-hosted `xcode-27` runner ready to build Morse.
# Used by .github/workflows/beta.yml and checks.yml and .github/actions/check-stage, never on
# your own Mac.
#
# 1. Selects the newest release Xcode 27.x installed on the image, by path. The image's
#    default is often an older minor version. The policy is "27.x, at least 27.1": the
#    newest the image has, never a beta or RC, never below 27.1 (the first that built a
#    signed beta). It prints the one it picked.
# 2. Installs the tools named (`xcodegen`, `just`) from Homebrew.
# 3. Downloads the Metal toolchain if that Xcode doesn't have it (MLX needs it), unless
#    `--no-metal`: jobs that don't build MLX (the static checks, signing) skip its ~840 MB.
set -euo pipefail

metal=true
if [[ ${1:-} == --no-metal ]]; then metal=false; shift; fi

[[ ${GITHUB_ACTIONS:-} == true ]] || { echo "ci-setup: only for GitHub-hosted runners" >&2; exit 2; }

minimum_minor=1
newest=
newest_minor=-1
newest_patch=-1
for app in /Applications/Xcode_27.*.app; do
    name=$(basename "$app" .app)
    # Release versions only: Xcode_27.2.app, Xcode_27.1.1.app. Not Xcode_27.3_beta.app.
    [[ $name =~ ^Xcode_27\.([0-9]+)(\.([0-9]+))?$ ]] || continue
    minor=${BASH_REMATCH[1]}
    patch=${BASH_REMATCH[3]:-0}
    if ((minor > newest_minor || (minor == newest_minor && patch > newest_patch))); then
        newest=$app newest_minor=$minor newest_patch=$patch
    fi
done
if [[ -z $newest ]] || ((newest_minor < minimum_minor)); then
    echo "ci-setup: no release Xcode 27.$minimum_minor or later on this image. Installed:" >&2
    ls -d /Applications/Xcode*.app >&2 || true
    exit 1
fi
sudo xcode-select -s "$newest/Contents/Developer"
# Every later step, whatever calls xcodebuild or xcrun, uses the same Xcode.
[[ -n ${GITHUB_ENV:-} ]] && echo "DEVELOPER_DIR=$newest/Contents/Developer" >>"$GITHUB_ENV"
export DEVELOPER_DIR="$newest/Contents/Developer"
echo "Xcode: $newest"
xcodebuild -version

export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
if (($#)); then brew install "$@"; fi

if [[ $metal == true ]] && ! xcrun -sdk macosx metal --version >/dev/null 2>&1; then
    # A transient download failure can otherwise force a whole merge group to run again.
    if ! xcodebuild -downloadComponent MetalToolchain; then
        echo "::warning::Metal download failed. Retrying once in 10 seconds."
        sleep 10
        xcrun -sdk macosx metal --version || xcodebuild -downloadComponent MetalToolchain
    fi
fi
