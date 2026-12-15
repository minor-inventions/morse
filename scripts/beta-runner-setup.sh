#!/usr/bin/env bash
# Makes this Mac a beta runner (ADR 0067, docs/beta-runner.md) in one go: the `morsebeta`
# user, its own XcodeGen and gh, GitHub's runner registered and installed as its launchd
# agent. Run it as yourself (an administrator, such as savi); it asks for your Mac password
# through sudo and for the new user's password through sysadminctl, and never sees either.
# Every step skips when it's already done, so running it again is safe.
#
#   scripts/beta-runner-setup.sh             set up what's missing
#   scripts/beta-runner-setup.sh --check     say what's done and what isn't; changes nothing
#                                            (asks for sudo, to look inside morsebeta's home)
#   scripts/beta-runner-setup.sh --dry-run   print what it would run; no sudo, no downloads
#   --name <runner name>                     default savis-macbook (another Mac: its own)
#   --replace                                take over a runner of that name already on GitHub
#
# The registration token goes from your gh (or a hidden paste) straight to config.sh on its
# standard input: never printed, never on a command line, never on disk.
set -euo pipefail

repo=minor-inventions/morse
user=${MORSE_RUNNER_USER:-morsebeta} # the tests use another name; real runners don't
full_name="Morse Beta"
runner_name=savis-macbook
label=morse-beta

# Pinned downloads. To move to a new version, change the version and its SHA-256 (GitHub's
# release page lists each asset's digest) and run this again.
xcodegen_version=2.46.0
xcodegen_sha=4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806
gh_version=2.103.3
gh_sha=d700207eae9ae98fe2b89535c2c087c07823d4628c56364695a5a07ef311c062
runner_version=2.339.0 # the runner updates itself after this
runner_sha=663c02b9a236af59c56083952e19e0e8a92db6118f6dd6bb57f65bb40085d1a0

mode=setup
replace=
while (($#)); do
    case $1 in
        --check) mode=check ;;
        --dry-run) mode=dry-run ;;
        --name) runner_name=${2:?--name needs a runner name}; shift ;;
        --replace) replace=--replace ;;
        -h | --help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "beta-runner-setup: unknown option $1 (try --help)" >&2; exit 2 ;;
    esac
    shift
done

root=$(cd "$(dirname "$0")/.." && pwd)
want_xcode=$(sed -n 's/^ *MORSE_XCODE: *//p' "$root/.github/workflows/beta.yml")
[[ -n $want_xcode ]] || { echo "beta-runner-setup: no MORSE_XCODE in beta.yml" >&2; exit 1; }
cd / # commands run as $user can't enter your folders

left=()
die() { printf '\nbeta-runner-setup: %s\n' "$*" >&2; exit 1; }
step() { printf '\n%s\n' "$*"; }
ok() { printf '  ✓ %s\n' "$*"; }
todo() { printf '  ✗ %s\n' "$1"; left+=("$2"); }
did() { [[ $mode == dry-run ]] || ok "$@"; }
ask() { # question → 0 on y; --check never asks, --dry-run shows what a yes runs
    [[ $mode == check ]] && return 1
    [[ $mode == dry-run ]] && return 0
    local reply
    printf '  %s [y/N] ' "$1"
    IFS= read -r reply || reply=
    [[ -t 0 ]] || echo
    [[ $reply == [yY]* ]]
}
# Runs a command that changes something; --dry-run prints it instead.
run() {
    if [[ $mode == dry-run ]]; then
        local who=
        [[ $1 == as_runner ]] && { who=" as $user"; shift; }
        printf '    would run%s:' "$who"; printf ' %q' "$@"; printf '\n'
    else
        "$@"
    fi
}
# A command as $user, with a clean environment: none of your PATH (Homebrew, which you own)
# reaches the runner, and config.sh snapshots the PATH it sees into the runner's .path.
as_runner() {
    sudo -u "$user" /usr/bin/env -i HOME="$home" USER="$user" LOGNAME="$user" SHELL=/bin/zsh \
        LANG=en_US.UTF-8 PATH="$home/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$@"
}
# A read-only look inside $user's home (which only $user can read). --dry-run doesn't use
# sudo, so it can't look: it says what it would do.
peek() { [[ $mode != dry-run ]] && as_runner "$@" >/dev/null 2>&1; }
is_admin() { dseditgroup -o checkmember -m "$1" admin >/dev/null 2>&1; }
user_exists() { dscl . -read "/Users/$user" UniqueID >/dev/null 2>&1; }

me=$(id -un)
[[ $me != root ]] || die "Run this as yourself, not with sudo: it asks for sudo itself."
[[ $me != "$user" ]] || die "Run this as your own administrator account, not as $user."
is_admin "$me" || die "$me isn't an administrator of this Mac; run it from one that is."
[[ $(uname -m) == arm64 ]] || die "Betas build on Apple silicon; this Mac is $(uname -m)."
echo "Beta runner setup for $repo on $(hostname -s), as $user ($mode)."
if [[ $mode != dry-run ]]; then
    echo "sudo asks for $me's Mac password."
    sudo -v || die "sudo didn't work."
fi

step "1. The $user user"
if user_exists; then
    is_admin "$user" && die "$user is an administrator. The runner's user must be Standard, so it \
can't change the tools or reach your keys. Make it Standard in System Settings → Users & Groups \
(or delete it there), then run this again."
    ok "$user exists, Standard"
elif [[ $mode == check ]]; then
    todo "no $user user" "Make the $user user (just beta-runner-setup)."
else
    echo "  macOS now asks for a password for the new user, Morse Beta. Make it long and save it"
    echo "  in your password manager: you type it after every restart. This script never sees it."
    run sudo sysadminctl -addUser "$user" -fullName "$full_name" -password -
    if [[ $mode == setup ]]; then
        user_exists || die "sysadminctl didn't make $user. Make it in System Settings → Users & \
Groups instead (Add User: Standard, full name $full_name, account name $user), then run this again."
        is_admin "$user" && die "$user came out an administrator; make it Standard in Users & Groups."
        ok "made $user, Standard"
    fi
fi
home=$(dscl . -read "/Users/$user" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true)
home=${home:-/Users/$user}
if [[ ! -d $home ]]; then
    if [[ $mode == check ]]; then
        todo "no home folder for $user" "Make $user's home folder (just beta-runner-setup)."
    else
        run sudo createhomedir -c -u "$user"
    fi
fi
if [[ $mode == dry-run && ! -d $home ]] || { [[ -d $home ]] && (((8#$(stat -f %Lp "$home")) & 8#077)); }; then
    if [[ $mode == check ]]; then
        todo "$home can be read by other users" "Make $home private (just beta-runner-setup)."
    else
        run sudo chmod 700 "$home"
        did "home folder $home, private"
    fi
elif [[ -d $home ]]; then
    ok "home folder $home, private"
fi
if [[ $(defaults read /Library/Preferences/.GlobalPreferences MultipleSessionEnabled 2>/dev/null) == 0 ]]; then
    if [[ $mode == check ]]; then
        todo "fast user switching is off" "Turn on fast user switching (just beta-runner-setup)."
    else
        run sudo defaults write /Library/Preferences/.GlobalPreferences MultipleSessionEnabled -bool true
    fi
else
    ok "fast user switching on"
fi

step "2. Xcode and Metal, shared by every user"
developer=$(xcode-select -p 2>/dev/null || true)
app=${developer%%.app/*}.app
have_xcode=$(xcodebuild -version 2>/dev/null | paste -sd' ' - || true)
if [[ $have_xcode == "$want_xcode" ]]; then
    ok "$have_xcode at $app"
else
    todo "this Mac has '${have_xcode:-no Xcode}'; betas need '$want_xcode'" \
        "Install $want_xcode in /Applications, open it once, and pick it: sudo xcode-select -s /Applications/Xcode.app"
fi
if [[ -n $developer && -d $app ]]; then
    owner=$(stat -f %Su "$app")
    if [[ $owner == root ]]; then
        ok "Xcode belongs to root"
    elif ask "$app belongs to $owner, so $owner could change the tools a beta signs with. Make it root's (sudo chown -R root:wheel)?"; then
        run sudo chown -R root:wheel "$app"
        did "Xcode now belongs to root"
    else
        todo "$app belongs to $owner, not root" "sudo chown -R root:wheel '$app'"
    fi
fi
if xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    ok "Xcode's first launch is done"
elif ask "Xcode's first-launch setup hasn't run. Run it (sudo xcodebuild -runFirstLaunch)?"; then
    run sudo xcodebuild -runFirstLaunch
else
    todo "Xcode's first-launch setup hasn't run" "sudo xcodebuild -runFirstLaunch"
fi
if xcrun -sdk macosx metal --version >/dev/null 2>&1; then
    ok "Metal toolchain"
else
    todo "no Metal toolchain" "xcodebuild -downloadComponent MetalToolchain (a large download, so this script leaves it to you)"
fi

# Downloads as $user into its own folder, checks the SHA-256, or deletes the file and stops.
fetch() { # url sha file
    run as_runner curl -fsSL --proto =https -o "$3" "$1"
    [[ $mode == setup ]] || return 0
    local got
    got=$(as_runner shasum -a 256 "$3" | awk '{print $1}')
    if [[ $got != "$2" ]]; then
        as_runner rm -f "$3"
        die "$1 doesn't match its pinned checksum (got $got, want $2). Deleted it; nothing installed."
    fi
}
tool() { # name version url sha path-inside-the-zip
    local name=$1 version=$2 dir="$home/tools/$1-$2"
    if peek sh -c '"$1" --version | grep -qwF "$2"' _ "$home/bin/$name" "$version"; then
        ok "$name $version in $home/bin"
    elif [[ $mode == check ]]; then
        todo "no $name $version for $user" "Install $name for $user (just beta-runner-setup)."
    else
        run as_runner mkdir -p "$home/bin" "$dir"
        fetch "$3" "$4" "$dir/$name.zip"
        run as_runner unzip -q -o "$dir/$name.zip" -d "$dir"
        run as_runner rm -f "$dir/$name.zip"
        run as_runner ln -sfn "$dir/$5" "$home/bin/$name"
        did "installed $name $version"
    fi
}

step "3. $user's own tools (never Homebrew's, which $me owns)"
tool xcodegen "$xcodegen_version" \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$xcodegen_version/xcodegen.zip" \
    "$xcodegen_sha" xcodegen/bin/xcodegen
tool gh "$gh_version" \
    "https://github.com/cli/cli/releases/download/v$gh_version/gh_${gh_version}_macOS_arm64.zip" \
    "$gh_sha" "gh_${gh_version}_macOS_arm64/bin/gh"

step "4. GitHub's runner"
runner="$home/actions-runner-morse"
if peek test -x "$runner/config.sh"; then
    ok "in $runner"
elif [[ $mode == check ]]; then
    todo "runner not downloaded" "Download the runner (just beta-runner-setup)."
else
    tarball="$runner/actions-runner-osx-arm64-$runner_version.tar.gz"
    run as_runner mkdir -p "$runner"
    fetch "https://github.com/actions/runner/releases/download/v$runner_version/actions-runner-osx-arm64-$runner_version.tar.gz" \
        "$runner_sha" "$tarball"
    run as_runner tar -xzf "$tarball" -C "$runner"
    run as_runner rm -f "$tarball"
    did "runner $runner_version in $runner"
fi

step "5. Registered with $repo"
if peek test -f "$runner/.runner"; then
    ok "registered"
elif [[ $mode == check ]]; then
    todo "runner not registered" "Register the runner (just beta-runner-setup)."
elif [[ $mode == dry-run ]]; then
    echo "    would run: gh api -X POST repos/$repo/actions/runners/registration-token (the token stays in this script)"
    echo "    would run: config.sh --unattended --url https://github.com/$repo --name $runner_name --labels $label, as $user, token on its stdin"
else
    token=
    if command -v gh >/dev/null && token=$(gh api -X POST "repos/$repo/actions/runners/registration-token" --jq .token) &&
        [[ -n $token ]]; then
        ok "registration token from your gh"
    else
        token=
        echo "  Your gh couldn't make a registration token. That needs gh signed in (gh auth status)"
        echo "  as an admin of $repo."
        echo "  Get one instead: github.com/$repo → Settings → Actions → Runners → New self-hosted"
        echo "  runner. Copy the token from its Configure step (it lasts an hour)."
        printf '  Paste the token (it stays hidden): '
        IFS= read -rs token || true
        echo
    fi
    [[ -n $token ]] || die "No registration token, so the runner isn't registered. Run this again."
    # The token reaches config.sh on stdin and into its environment (ACTIONS_RUNNER_INPUT_TOKEN,
    # which the runner reads for --token), never onto a command line other users could see.
    if ! printf '%s\n' "$token" | as_runner bash -c \
        'IFS= read -r ACTIONS_RUNNER_INPUT_TOKEN && export ACTIONS_RUNNER_INPUT_TOKEN && cd "$1" &&
         exec ./config.sh --unattended $5 --url "$2" --name "$3" --labels "$4" --work _work' \
        _ "$runner" "https://github.com/$repo" "$runner_name" "$label" "$replace"; then
        unset token
        die "config.sh couldn't register the runner. If a runner named $runner_name is already on \
GitHub and it's this Mac's old one, run this again with --replace; if it's another Mac's, use \
--name. If GitHub says repository runners aren't allowed: minor-inventions → Settings → \
Actions → Runners, allow them for morse, then run this again."
    fi
    unset token
    ok "registered as $runner_name with the label $label"
fi

step "6. Starts when $user logs in"
if peek test -f "$runner/.service"; then
    ok "launchd agent installed"
elif [[ $mode == check ]]; then
    todo "launchd agent not installed" "Install the runner's agent (just beta-runner-setup)."
else
    run as_runner mkdir -p "$home/Library/LaunchAgents"
    # Only writes the agent; it loads when $user logs in (RunAtLoad). Starting it from here
    # would put it outside $user's login session, where codesign can't sign.
    run as_runner bash -c 'cd "$1" && ./svc.sh install >/dev/null' _ "$runner"
    did "launchd agent installed"
fi
ac_sleep=$(pmset -g custom 2>/dev/null | awk '/^AC Power:/{ac=1; next} /^[^ ]/{ac=0} ac && $1=="sleep"{print $2}')
if [[ $ac_sleep == 0 ]]; then
    ok "doesn't sleep on power (displays can)"
elif [[ $mode == check ]]; then
    todo "sleeps on power (${ac_sleep:-setting unreadable})" "sudo pmset -c sleep 0"
else
    run sudo pmset -c sleep 0
    did "no longer sleeps on power; the display still does, and a closed lid still sleeps"
fi

step "7. Running"
running=false
if pgrep -u "$user" -f Runner.Listener >/dev/null 2>&1; then
    running=true
    ok "the runner is running as $user"
fi

if ((${#left[@]})); then
    step "Still to do:"
    printf '  - %s\n' "${left[@]}"
fi
[[ $mode == dry-run ]] && { step "Dry run: nothing changed."; exit 0; }
if $running; then
    ((${#left[@]})) && exit 1
    step "Done. Betas build here: just beta. Check one published: docs/beta-runner.md."
    exit 0
fi
step "Then two things, by hand:"
echo "  1. Menu bar → Fast User Switching (your name, at the top right) → Morse Beta. Enter its"
echo "     password and skip the Apple Account, Siri and the rest. The runner starts by itself."
echo "     No such menu? System Settings → Control Center → Fast User Switching → Show in Menu Bar."
echo "  2. Menu bar → Fast User Switching → $(id -F 2>/dev/null || echo "$me"), to switch back."
echo "     Don't log out of Morse Beta: that stops the runner."
[[ $mode == check ]] || ((${#left[@]})) && exit 1
exit 0
