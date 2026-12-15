#!/usr/bin/env bash
# scripts/beta-runner-setup.sh against stand-ins for sudo, sysadminctl, dscl, gh, curl and the
# rest: the order it does things in, that a second run changes nothing, that the registration
# token never shows up in its output or on disk, that it refuses a runner user who's an
# administrator, and that a download with the wrong checksum installs nothing. No network,
# no sudo, no users made. Run by scripts/test-beta.sh.
# The stand-ins are written in single quotes on purpose, and checks read as `a && b || fail`.
# shellcheck disable=SC2016,SC2015
set -euo pipefail
cd "$(dirname "$0")/.."
setup=$PWD/scripts/beta-runner-setup.sh
token=SECRET-registration-token-8f3a

fake=$(mktemp -d)
trap 'rm -rf "$fake"' EXIT
bin=$fake/bin
mkdir -p "$bin" "$fake/state" "$fake/Xcode.app/Contents/Developer"

stub() { # name body: a stand-in that logs its arguments to $fake/log, then runs body
    printf '#!/usr/bin/env bash\nF=%q\necho "%s $*" >>"$F/log"\n%s\n' "$fake" "$1" "$2" >"$bin/$1"
    chmod +x "$bin/$1"
}
# sudo: no password, runs the command as this user, with the stand-ins first on its PATH.
stub sudo '[[ $1 == -v ]] && exit 0
[[ $1 == -u ]] && shift 2
args=(); for a in "$@"; do [[ $a == PATH=* ]] && a="PATH=$F/bin:${a#PATH=}"; args+=("$a"); done
exec "${args[@]}"'
stub sysadminctl '[[ $1 == -addUser ]] && echo standard >"$F/state/user-$2"'
stub dscl 'u=${3#/Users/}; [[ -f $F/state/user-$u ]] || exit 56
[[ $4 == NFSHomeDirectory ]] && echo "NFSHomeDirectory: $F/home/$u"; exit 0'
stub dseditgroup 'u=$4
[[ $u != fakebeta ]] && exit 0
[[ $(cat "$F/state/user-$u" 2>/dev/null) == admin ]]'
stub createhomedir 'mkdir -p "$F/home/$3"; chmod 755 "$F/home/$3"'
stub defaults 'exit 1'
stub xcode-select 'echo "$F/Xcode.app/Contents/Developer"'
stub xcodebuild '[[ $1 == -version ]] && printf "Xcode 27.3\nBuild version 27C47\n"; exit 0'
stub xcrun 'exit 0'
stub stat '[[ $3 == "$F/Xcode.app" && -f $F/state/xcode-root ]] && { echo root; exit 0; }; exec /usr/bin/stat "$@"'
stub chown '[[ $3 == "$F/Xcode.app" ]] && touch "$F/state/xcode-root"'
stub pmset '[[ $1 == -g ]] && printf "Battery Power:\n sleep 1\nAC Power:\n sleep %s\n" "$(cat "$F/state/sleep" 2>/dev/null || echo 10)"
[[ $1 == -c ]] && echo 0 >"$F/state/sleep"; exit 0'
stub pgrep '[[ -f $F/state/running ]]'
stub gh '[[ -f $F/state/gh-fails ]] && { echo "HTTP 403: Resource not accessible" >&2; exit 1; }
echo '"$token"
# Downloads hold their URL; the checksum stand-in answers the pinned SHA unless tampered with.
stub curl 'while (($#)); do [[ $1 == -o ]] && out=$2; url=$1; shift; done
[[ -f $F/state/tamper ]] && echo tampered >"$out" || echo "$url" >"$out"'
stub shasum 'grep -q tampered "$3" && { echo "0000  $3"; exit 0; }
case $(cat "$3") in
  *xcodegen.zip) v=xcodegen_sha ;; *gh_*) v=gh_sha ;; *actions-runner*) v=runner_sha ;; esac
echo "$(sed -n "s/^$v=//p" '"$setup"')  $3"'
stub unzip 'd=${@: -1}
case $3 in *xcodegen.zip) p=xcodegen/bin/xcodegen v="Version: 2.46.0" ;; *) p=gh_2.103.3_macOS_arm64/bin/gh v="gh version 2.103.3" ;; esac
mkdir -p "$d/$(dirname "$p")"; printf "#!/bin/sh\necho \"%s\"\n" "$v" >"$d/$p"; chmod 755 "$d/$p"'
# The runner's own scripts: config.sh says whether it got the token, without logging it.
stub tar 'd=${@: -1}
printf "#!/usr/bin/env bash\n[[ \$ACTIONS_RUNNER_INPUT_TOKEN == %q ]] && t=token-ok || t=token-missing\necho \"config.sh \$t \$*\" >>%q/log\n: >.runner\n" '"$token"' "$F" >"$d/config.sh"
printf "#!/usr/bin/env bash\necho \"svc.sh \$*\" >>%q/log\n: >.service\n" "$F" >"$d/svc.sh"
chmod +x "$d/config.sh" "$d/svc.sh"'

go() { # mode args… → output in $fake/out, log in $fake/log, status in $status
    : >"$fake/log"
    status=0
    PATH="$bin:$PATH" MORSE_RUNNER_USER=fakebeta "$setup" "$@" >"$fake/out" 2>&1 <"$fake/in" || status=$?
}
fail() { echo "beta runner setup: $*"; echo "--- output"; cat "$fake/out"; echo "--- log"; cat "$fake/log"; exit 1; }
logged() { grep -q "$1" "$fake/log"; }
line() { grep -n "$1" "$fake/log" | head -1 | cut -d: -f1 || true; }
no_token() {
    # The stand-in config.sh holds the token to compare against; nothing else may.
    ! grep -rqF --exclude=config.sh "$token" "$fake/out" "$fake/log" "$fake/home" || fail "the token leaked ($1)"
}

# --dry-run: no sudo, nothing made.
: >"$fake/in"
go --dry-run
((status == 0)) || fail "dry run exited $status"
! logged '^sudo' && ! logged '^sysadminctl' && ! logged '^curl' && [[ ! -e $fake/home ]] ||
    fail "dry run changed something"
grep -q 'would run: sudo sysadminctl -addUser fakebeta' "$fake/out" || fail "dry run didn't show the user it makes"

# --check on a fresh Mac: reports, changes nothing, fails.
go --check
((status == 1)) && grep -q 'no fakebeta user' "$fake/out" && ! logged '^sysadminctl' || fail "check on a fresh Mac"

# First run: a yes to giving Xcode to root, gh makes the token.
echo y >"$fake/in"
go
((status == 0)) || fail "first run exited $status"
order=(sysadminctl createhomedir 'chmod 700' 'chown -R root:wheel' 'curl.*xcodegen.zip' 'curl.*gh_2.103.3'
    'curl.*actions-runner' '^gh api -X POST' '^config.sh token-ok --unattended' '^svc.sh install' 'pmset -c sleep 0')
last=0
for step in "${order[@]}"; do
    n=$(line "$step")
    [[ -n $n ]] && ((n > last)) || fail "'$step' missing or out of order"
    last=$n
done
logged 'config.sh token-ok .*--name savis-macbook --labels morse-beta' || fail "config.sh got the wrong arguments"
! logged '^config.sh.*--replace' || fail "took over an existing runner without --replace"
[[ $(/usr/bin/stat -f %Lp "$fake/home/fakebeta") == 700 ]] || fail "home folder not private"
[[ -x $fake/home/fakebeta/bin/xcodegen && -x $fake/home/fakebeta/bin/gh ]] || fail "tools not linked"
grep -q "two things, by hand" "$fake/out" && grep -q 'Morse Beta' "$fake/out" || fail "didn't say what's left"
no_token "first run"

# Second run: everything is done, so it changes nothing.
go
((status == 0)) || fail "second run exited $status"
for change in '^sysadminctl' '^createhomedir' 'sudo chmod' '^chown' '^curl' '^unzip' '^tar' '^gh ' '^config.sh' '^svc.sh' '^pmset -c'; do
    ! logged "$change" || fail "second run ran '$change' again"
done
touch "$fake/state/running"
go --check
((status == 0)) && grep -q 'running as fakebeta' "$fake/out" || fail "check after setup"

# gh without admin: falls back to a hidden paste, which reaches config.sh and nowhere else.
rm "$fake/home/fakebeta/actions-runner-morse/.runner" "$fake/state/running"
touch "$fake/state/gh-fails"
echo "$token" >"$fake/in"
go
((status == 0)) && logged '^config.sh token-ok' && grep -q 'Paste the token' "$fake/out" || fail "pasted token"
no_token "pasted token"
rm "$fake/state/gh-fails"

# A runner user who's an administrator: refused before anything is installed.
rm -rf "${fake:?}/home" "$fake/state/sleep"
echo admin >"$fake/state/user-fakebeta"
go
((status == 1)) && grep -q 'fakebeta is an administrator' "$fake/out" || fail "admin user not refused"
! logged '^curl' && ! logged '^config.sh' || fail "admin user: went on installing"

# A download that doesn't match its checksum: deleted, nothing linked, stops.
echo standard >"$fake/state/user-fakebeta"
touch "$fake/state/tamper"
go
((status == 1)) && grep -q "doesn't match its pinned checksum" "$fake/out" || fail "bad checksum not caught"
[[ ! -e $fake/home/fakebeta/bin/xcodegen && ! -e $fake/home/fakebeta/tools/xcodegen-2.46.0/xcodegen.zip ]] ||
    fail "bad checksum: something was kept"
! logged '^config.sh' || fail "bad checksum: went on to register"
echo "beta runner setup: ok"
