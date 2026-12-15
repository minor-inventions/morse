#!/usr/bin/env bash
# The beta job's first real step (ADR 0067): stops, saying what to fix, unless this Mac and
# this user may build and sign a beta. Installs and changes nothing.
#
# The runner runs as its own standard macOS user (`morsebeta`), never as the user agents run
# as, so nothing those agents run can read the signing keys while a beta signs. That only
# holds if every tool the job runs belongs to root or to the runner user: a tool the agents'
# user can write (Homebrew's, a hand-copied Xcode) could be swapped for one that copies the
# keys. So the tools come from /usr/bin, the runner user's own ~/bin, and an Xcode owned by
# root. Steps: docs/beta-runner.md.
set -uo pipefail

problems=()
miss() { problems+=("$1"); }

me=$(id -un)
[[ ${RUNNER_ENVIRONMENT:-} == self-hosted ]] ||
    miss "Betas build on a registered runner Mac, not GitHub's (docs/beta-runner.md)."
if [[ $me == savi ]] || id -Gn | tr ' ' '\n' | grep -qx admin; then
    miss "The runner is running as '$me', which is savi or an administrator. It must run as its own standard user, such as morsebeta, that agents never use (just beta-runner-setup --check; docs/beta-runner.md)."
fi
brew_owner=$(stat -f %Su /opt/homebrew 2>/dev/null || true)
[[ -n $brew_owner && $me == "$brew_owner" ]] &&
    miss "The runner is running as '$me', who owns Homebrew and so is the user agents run as. Use the runner's own user (docs/beta-runner.md)."
(((8#$(stat -f %Lp "$HOME")) & 8#077)) &&
    miss "$me's home folder can be read by other users: chmod 700 ~ (just beta-runner-setup --check; docs/beta-runner.md)."
[[ "$(launchctl managername 2>/dev/null)" == Aqua ]] ||
    miss "The runner isn't running in a login session, so codesign can't sign. Log in as $me (fast user switching) and start it with svc.sh (docs/beta-runner.md)."

# Owned by root or this user, and writable by nobody else.
safe() { # path
    local real owner mode
    real=$(realpath "$1" 2>/dev/null) || return 1
    owner=$(stat -f %Su "$real") mode=$(stat -f %Lp "$real")
    [[ $owner == root || $owner == "$me" ]] && ((((8#$mode) & 8#022) == 0))
}

xcode=$(xcodebuild -version 2>/dev/null | paste -sd' ' -)
[[ $xcode == "${MORSE_XCODE:?}" ]] ||
    miss "This Mac has '${xcode:-no Xcode}'; betas need '$MORSE_XCODE'. Install it, or change MORSE_XCODE in beta.yml on purpose."
developer=$(xcode-select -p 2>/dev/null)
app=${developer%%.app/*}.app
[[ -n $developer ]] && safe "$app" ||
    miss "Xcode ($app) must belong to root: sudo chown -R root:wheel '$app' (just beta-runner-setup --check; docs/beta-runner.md)."
for tool in xcodegen gh git python3; do
    path=$(command -v "$tool") || { miss "$tool is missing for $me (just beta-runner-setup --check; docs/beta-runner.md)."; continue; }
    safe "$path" && safe "$(dirname "$(realpath "$path")")" ||
        miss "$tool comes from $path, which another user can change. Install it in $me's own ~/bin (just beta-runner-setup --check; docs/beta-runner.md)."
done
xcrun -sdk macosx metal --version >/dev/null 2>&1 ||
    miss "The Metal toolchain is missing: xcodebuild -downloadComponent MetalToolchain (just beta-runner-setup --check; docs/beta-runner.md)."

if ((${#problems[@]})); then
    for p in "${problems[@]}"; do echo "::error::$p"; done
    exit 1
fi
echo "beta runner: $me on $(hostname -s), $xcode"
