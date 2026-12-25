#!/usr/bin/env bash
# `just check-host-setup <host>`: checks another Mac of yours can build and run the app for
# this one (`just run`, `install`, `snapshots`, `live-test`), then saves it as this Mac's check host (~/.config/morse/check.env). For anything
# missing it prints what to do on that Mac. It never handles keys or passwords: SSH signs
# in with your key, and a keychain that needs a password is left to you.
# `just check-host-setup off` stops using a check host. Guide: docs/check-host.md
set -uo pipefail

host=${1:?usage: just check-host-setup <host>, e.g. Your-MacBook.local (or off)}
config_dir="$HOME/.config/morse"
config="$config_dir/check.env"

if [[ $host == off ]]; then
    rm -f "$config"
    echo "No check host: just run, install, snapshots and live-test run on this Mac."
    exit 0
fi

root=$(git rev-parse --show-toplevel)
cd "$root"
problems=0
pass() { echo "  ok    $1"; }
miss() {
    echo "  MISSING  $1"
    shift
    local line
    for line in "$@"; do echo "           $line"; done
    problems=$((problems + 1))
}
ssh_opts=(-o BatchMode=yes -o ConnectTimeout=5)
on_host() { ssh "${ssh_opts[@]}" "$host" "export PATH=/opt/homebrew/bin:/usr/local/bin:\$PATH; $1"; }

echo "Checking $host:"

if ! ssh "${ssh_opts[@]}" "$host" true 2>/dev/null; then
    if ! nc -z -G 5 "$host" 22 2>/dev/null; then
        miss "SSH on $host" \
            "On $host: System Settings → General → Sharing → Remote Login on, for your user only." \
            "If it's on, $host may be asleep or the name may be wrong (dns-sd -B _ssh._tcp)."
    else
        key=$(ls "$HOME"/.ssh/id_ed25519.pub "$HOME"/.ssh/id_rsa.pub 2>/dev/null | head -1)
        steps=()
        [[ -z $key ]] && steps+=("On this Mac: ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519") && key="$HOME/.ssh/id_ed25519.pub"
        steps+=("On this Mac: ssh-copy-id -i $key $host   (asks for your password on $host once)")
        miss "signing in to $host without a password" "${steps[@]}"
    fi
    echo "Fix that and run this again."
    exit 1
fi
pass "SSH sign-in without a password"

if on_host 'xcode-select -p >/dev/null 2>&1 && git --version' >/dev/null 2>&1; then
    pass "git"
else
    miss "git" "On $host: xcode-select --install"
fi

# The same Xcode as here: another Swift version can compile or format code differently, so
# a check that passes there might not pass here.
here_xcode=$(xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')
there_xcode=$(on_host 'xcodebuild -version 2>/dev/null | tr "\n" " " | sed "s/ *$//"')
here_version=$(xcodebuild -version 2>/dev/null | sed -n 's/^Xcode //p')
# Each Xcode on the host, as "<path> <version>"; the one matching this Mac's, if any.
apps=$(on_host 'for a in /Applications/Xcode*.app; do [ -d "$a" ] && echo "$a $(defaults read "$a/Contents/Info" CFBundleShortVersionString 2>/dev/null)"; done')
match=$(printf '%s\n' "$apps" | awk -v v="$here_version" '$2 == v {print $1; exit}')
if [[ $there_xcode != Xcode* ]]; then
    if [[ -n $match ]]; then
        miss "Xcode selected (the command line tools are selected instead)" \
            "On $host: sudo xcode-select -s $match && sudo xcodebuild -license accept" \
            "then open it once so it installs its components."
    else
        miss "Xcode $here_version, as on this Mac (${host} has: $(printf '%s' "$apps" | tr '\n' ',' | sed 's/,$//; s/,/, /g'))" \
            "On $host: install Xcode $here_version (App Store or developer.apple.com/download), open it once, then:" \
            "sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept"
    fi
elif [[ $there_xcode != "$here_xcode" ]]; then
    miss "the same Xcode as this Mac ($here_xcode; $host has $there_xcode)" \
        "On $host: install $here_xcode (App Store or developer.apple.com/download), then" \
        "sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept"
else
    pass "$there_xcode"
    # Cohere Nano's GPU code (MLX) needs Apple's Metal compiler, a separate download.
    if on_host 'xcodebuild -showComponent MetalToolchain 2>/dev/null | grep -q "Status: installed"'; then
        pass "Metal toolchain"
    else
        miss "Metal toolchain" "On $host: xcodebuild -downloadComponent MetalToolchain   (~840 MB)"
    fi
fi

for tool in just xcodegen; do
    if on_host "command -v $tool" >/dev/null 2>&1; then pass "$tool"; else miss "$tool" "On $host: brew install $tool"; fi
done

# The Debug build signs with an Apple Development identity of the host's own team
# (its ~/.config/morse/signing.xcconfig), else of project.yml's.
team=$(on_host 'cat ~/.config/morse/signing.xcconfig 2>/dev/null' | sed -nE 's/^ *DEVELOPMENT_TEAM *= *([A-Z0-9]+).*/\1/p' | tail -1)
team=${team:-7V37E9XS66}
# The first Apple Development identity whose certificate is the team's.
identity=""
team_ok=0
while read -r hash name; do
    subject=$(on_host "security find-certificate -a -Z -p -c \"$name\" | awk '/SHA-1 hash: $hash/{p=1;next} /SHA-1 hash:/{p=0} p' | openssl x509 -noout -subject" 2>/dev/null)
    if [[ $subject == *"OU=$team"* || $subject == *"OU = $team"* ]]; then
        identity="$hash $name"
        team_ok=1
        break
    fi
    [[ -z $identity ]] && identity="$hash $name"
done < <(on_host "security find-identity -v -p codesigning" 2>/dev/null |
    sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) "\(Apple Development: .*\)"$/\1 \2/p')
if [[ -z $identity || $team_ok == 0 ]]; then
    miss "an Apple Development signing identity for team $team" \
        "On $host: open Xcode → Settings → Accounts, sign in with the team's Apple ID," \
        "pick team $team → Manage Certificates → + → Apple Development."
else
    pass "signing identity: ${identity#* }"
    # SSH sessions can't use the login keychain (codesign fails with errSecInternalComponent),
    # so the check runs as a launchd job in your login session there. Sign a copy of `true`
    # the same way. The first time, macOS may ask on the host whether codesign may use the
    # key: "Always Allow" answers it for good.
    out=$(on_host 'set -u
        uid=$(id -u)
        launchctl print gui/$uid >/dev/null 2>&1 || { echo "nobody is logged in"; exit 1; }
        d=$(mktemp -d "$HOME/morse-check/sign-test.XXXXXX") || exit 1
        cp /usr/bin/true "$d/true"
        label=fyi.savi.morse.check.sign-test
        plutil -create xml1 "$d/job.plist" &&
            plutil -insert Label -string $label "$d/job.plist" &&
            plutil -insert ProgramArguments -array "$d/job.plist" &&
            plutil -insert ProgramArguments -string /bin/sh -append "$d/job.plist" &&
            plutil -insert ProgramArguments -string -c -append "$d/job.plist" &&
            plutil -insert ProgramArguments -string "codesign --force -s '"${identity%% *}"' \"$d/true\" >\"$d/out\" 2>&1; echo \$? >\"$d/status\"" -append "$d/job.plist" &&
            plutil -insert RunAtLoad -bool true "$d/job.plist"
        launchctl bootout gui/$uid/$label 2>/dev/null
        launchctl bootstrap gui/$uid "$d/job.plist"
        for _ in $(seq 60); do [ -s "$d/status" ] && break; sleep 1; done
        launchctl bootout gui/$uid/$label 2>/dev/null
        if [ ! -s "$d/status" ]; then echo "no answer in 60 s: is macOS asking about the key on this Mac?"; rm -rf "$d"; exit 1; fi
        s=$(cat "$d/status"); tail -1 "$d/out"; rm -rf "$d"; exit $s' 2>&1)
    if [[ $? == 0 ]]; then
        pass "codesign works in your login session there (the check runs there, not in SSH)"
    else
        miss "codesign in your login session on $host ($(printf '%s' "$out" | tail -1))" \
            "See docs/check-host.md, \"Signing\"."
    fi
fi

# The check's working copies live in ~/morse-check on the host; this Mac pushes commits there.
if on_host 'mkdir -p morse-check && { test -d morse-check/repo.git || git init --bare -q morse-check/repo.git; }' &&
    git push -q --no-verify "$host:morse-check/repo.git" "+$(git rev-parse origin/main):refs/remotes/origin/main" 2>/dev/null; then
    pass "a repository in ~/morse-check that this Mac can push to"
else
    miss "a repository in ~/morse-check" "Check that your user on $host can write to its home folder."
fi

# Swift packages come from GitHub the first time.
if on_host 'GIT_TERMINAL_PROMPT=0 git ls-remote -q https://github.com/ml-explore/mlx-swift HEAD' >/dev/null 2>&1; then
    pass "GitHub reachable (packages download on the first check, ~1 GB)"
else
    miss "GitHub from $host" "On $host: check the network; the first check downloads the Swift packages."
fi

free_gb=$(on_host "df -g ~ | awk 'NR==2 {print \$4}'")
if [[ $free_gb =~ ^[0-9]+$ ]] && ((free_gb >= 30)); then
    pass "${free_gb} GB free"
else
    miss "disk space (${free_gb:-?} GB free)" "A check needs ~25 GB the first time (packages and builds). Free some on $host."
fi

if ((problems)); then
    echo "$problems to fix on $host. Run this again after; $host isn't the check host yet."
    exit 1
fi

# The first check would otherwise clone the Swift packages (MLX and its submodules) from
# GitHub, which can take hours. Copy this checkout's downloads into the host's check worktree
# once; the check there still resolves to the pinned versions (scripts/seed-packages.sh).
spm=Packages/MorseKit/.build
if on_host "test -d morse-check/worktree/$spm/checkouts && test -d morse-check/worktree/.build/xcode/SourcePackages/checkouts"; then
    pass "packages already on $host"
elif [[ -d $spm/checkouts && -d .build/xcode/SourcePackages/checkouts ]]; then
    echo "  …     copying this Mac's package downloads to $host ($(du -sch $spm/repositories $spm/checkouts $spm/artifacts .build/xcode/SourcePackages 2>/dev/null | tail -1 | cut -f1), once)"
    if on_host "cd morse-check && { test -e worktree/.git || git -C repo.git worktree add -q --detach ../worktree refs/remotes/origin/main; } &&
            mkdir -p worktree/$spm worktree/.build/xcode" &&
        rsync -a -e "ssh ${ssh_opts[*]}" $spm/repositories $spm/checkouts $spm/artifacts $spm/workspace-state.json "$host:morse-check/worktree/$spm/" &&
        rsync -a -e "ssh ${ssh_opts[*]}" .build/xcode/SourcePackages "$host:morse-check/worktree/.build/xcode/"; then
        pass "packages copied"
    else
        echo "  note  couldn't copy the packages; the first check on $host downloads them instead"
    fi
else
    echo "  note  no package downloads in this checkout to copy (run just build once); the first check on $host downloads them"
fi

mkdir -p "$config_dir"
printf '# This Mac runs the app on this host when it answers (just check-host-setup).\nMORSE_CHECK_HOST=%s\n' "$host" >"$config"
echo "Saved: just run, install, snapshots and live-test now use $host when it answers ($config)."
echo "The first check there downloads packages and builds from scratch; later ones are incremental."
