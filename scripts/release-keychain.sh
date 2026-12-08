#!/usr/bin/env bash
# The release keychain: a keychain of its own for the Developer ID identity and Sparkle's
# update key, locked except while `just release` runs (docs/adr/0015-release-keychain.md).
#
#   scripts/release-keychain.sh create   make it (macOS asks you for its new password), lock
#                                         it after 5 minutes idle and on sleep, add it to the
#                                         keychain search list
#   scripts/release-keychain.sh status   where the release keys are, keychain by keychain
#   scripts/release-keychain.sh verify   fails unless signing a release needs this keychain
#   scripts/release-keychain.sh state    prints missing, locked or unlocked (release.sh)
#
# Only Savi runs `create`, and it refuses without a terminal. status, verify and state read
# names and attributes only, never a key or password, and never read a locked keychain:
# that would put macOS's password prompt on screen. Agents never unlock, export or read
# this keychain (AGENTS.md).
set -euo pipefail

KEYCHAIN="$HOME/Library/Keychains/morse-release.keychain-db"
LOGIN="$HOME/Library/Keychains/login.keychain-db"
LOCK_AFTER=300   # seconds idle; release.sh stretches it for one run and puts it back
TEAM_ID="7V37E9XS66"
SPARKLE_SERVICE="https://sparkle-project.org"   # where Sparkle 2's generate_keys keeps it
SPARKLE_ACCOUNT="ed25519"

ok() { printf '  ✓ %s\n' "$*"; }
bad() { printf '  ✗ %s\n' "$*"; failed=true; }
note() { printf '    %s\n' "$*"; }
failed=false

# The user search list, one path per line.
search_list() { security list-keychains -d user | sed -e 's/^ *"//' -e 's/" *$//'; }
in_search_list() { search_list | grep -qxF "$1"; }

# missing, locked or unlocked, asked through the Security framework with prompts turned
# off. `security show-keychain-info` would put up the password dialog on a locked keychain.
state() {  # $1: keychain path
    [ -e "$1" ] || { echo missing; return; }
    /usr/bin/python3 -I - "$1" <<'PY'
import ctypes, sys
sec = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/Security.framework/Security")
sec.SecKeychainSetUserInteractionAllowed(False)
kc, status = ctypes.c_void_p(), ctypes.c_uint32()
if sec.SecKeychainOpen(sys.argv[1].encode(), ctypes.byref(kc)) or \
        sec.SecKeychainGetStatus(kc, ctypes.byref(status)):
    print("missing")
else:
    print("unlocked" if status.value & 1 else "locked")  # kSecUnlockStateStatus
PY
}

# Names only: `find-identity` prints a hash and a certificate name, and
# `find-generic-password` without -g or -w prints attributes, not the secret.
developer_ids() { security find-identity -p codesigning "$1" 2>/dev/null | sed -n "s/.*\"\(Developer ID Application: .*\)\"/\1/p" | sort -u; }
has_sparkle_key() { security find-generic-password -s "$SPARKLE_SERVICE" -a "$SPARKLE_ACCOUNT" "$1" >/dev/null 2>&1; }

# Every keychain worth looking in: the search list, plus the release keychain if it's not on it.
keychains() { { search_list; [ -e "$KEYCHAIN" ] && echo "$KEYCHAIN"; } | awk '!seen[$0]++'; }

cmd_create() {
    if [ -e "$KEYCHAIN" ]; then
        echo "The release keychain already exists: $KEYCHAIN"
    else
        [ -t 0 ] || { echo "✗ Run this yourself in Terminal: it asks you for the new keychain's password." >&2; exit 1; }
        echo "Pick a new password for the release keychain, different from your Mac's login password."
        echo "Keep it in your password manager. You'll type it once per release."
        security create-keychain "$KEYCHAIN"   # asks twice, in this terminal; never echoed
        security set-keychain-settings -l -u -t "$LOCK_AFTER" "$KEYCHAIN"
        echo "Created $KEYCHAIN: locks after $((LOCK_AFTER / 60)) minutes idle and when the Mac sleeps."
    fi
    if in_search_list "$KEYCHAIN"; then
        echo "It's in the keychain search list."
    else
        local current=()
        while IFS= read -r k; do current+=("$k"); done < <(search_list)
        security list-keychains -d user -s ${current[@]+"${current[@]}"} "$KEYCHAIN"
        echo "Added it to the keychain search list, after: ${current[*]:-nothing}"
    fi
    [ "$(state "$KEYCHAIN")" = unlocked ] && security lock-keychain "$KEYCHAIN"
    echo "Next: the moves in docs/RELEASING.md, \"Moving the keys\"."
}

cmd_status() {
    echo "Release keychain: $KEYCHAIN"
    case "$(state "$KEYCHAIN")" in
        missing) echo "  doesn't exist yet (scripts/release-keychain.sh create)" ;;
        locked) echo "  locked" ;;
        unlocked) echo "  unlocked (a release is running, or it was opened in the last few minutes)" ;;
    esac
    if [ -e "$KEYCHAIN" ]; then
        in_search_list "$KEYCHAIN" && echo "  in the search list" || echo "  NOT in the search list"
    fi
    echo
    echo "Where the release keys are:"
    while IFS= read -r k; do
        printf '%s\n' "$k"
        if [ "$(state "$k")" != unlocked ]; then
            note "$(state "$k"): contents not read (that would ask for its password)"
            continue
        fi
        local ids
        ids=$(developer_ids "$k")
        if [ -n "$ids" ]; then
            while IFS= read -r id; do note "Developer ID identity: $id"; done <<<"$ids"
        fi
        if has_sparkle_key "$k"; then
            note "Sparkle update key ($SPARKLE_SERVICE, $SPARKLE_ACCOUNT)"
        elif [ -z "$ids" ]; then
            note "neither"
        fi
    done < <(keychains)
    echo
    echo "The notary profile stays where notarytool keeps it, on purpose (docs/RELEASING.md)."
}

cmd_verify() {
    echo "Checking that signing a release needs the release keychain:"
    local st
    st=$(state "$KEYCHAIN")
    if [ "$st" = missing ]; then
        bad "$KEYCHAIN doesn't exist (scripts/release-keychain.sh create)"
    else
        ok "the release keychain exists"
        in_search_list "$KEYCHAIN" && ok "it's in the search list" ||
            bad "it's not in the keychain search list (scripts/release-keychain.sh create adds it)"
    fi
    # Nothing to sign a release with anywhere else. A locked keychain other than this one
    # can't be checked without a prompt, so it's named, not passed.
    while IFS= read -r k; do
        [ "$k" = "$KEYCHAIN" ] && continue
        if [ "$(state "$k")" != unlocked ]; then
            note "skipped $(basename "$k"): $(state "$k")"
            continue
        fi
        local ids
        ids=$(developer_ids "$k")
        [ -z "$ids" ] && ok "no Developer ID identity in $(basename "$k")" ||
            bad "$(basename "$k") still has: $ids (docs/RELEASING.md, \"Moving the keys\")"
        has_sparkle_key "$k" && bad "$(basename "$k") still has the Sparkle update key (docs/RELEASING.md, \"Moving the keys\")" ||
            ok "no Sparkle update key in $(basename "$k")"
    done < <(search_list)
    case "$st" in
        locked) ok "the release keychain is locked: nothing can sign until you type its password" ;;
        unlocked)
            # Unlocked, so these read without a prompt.
            [ -n "$(developer_ids "$KEYCHAIN" | grep "($TEAM_ID)")" ] && ok "the Developer ID identity for $TEAM_ID is in it" ||
                bad "no Developer ID identity for $TEAM_ID in it"
            has_sparkle_key "$KEYCHAIN" && ok "the Sparkle update key is in it" || bad "the Sparkle update key isn't in it"
            local info
            info=$(security show-keychain-info "$KEYCHAIN" 2>&1)
            grep -q "lock-on-sleep" <<<"$info" && ok "it locks on sleep" || bad "it doesn't lock on sleep: $info"
            grep -q "timeout=${LOCK_AFTER}s" <<<"$info" && ok "it locks after $((LOCK_AFTER / 60)) minutes idle" ||
                note "lock timer: ${info#*\" } (release.sh stretches it while a release runs, and puts back ${LOCK_AFTER}s)"
            ;;
    esac
    if $failed; then
        echo "✗ Not done yet."
        exit 1
    fi
    [ "$st" = locked ] && note "What's inside is checked only while it's unlocked: right after the moves, or during a release."
    echo "✓ Release signing needs the release keychain."
}

case "${1:-}" in
    create) cmd_create ;;
    status) cmd_status ;;
    verify) cmd_verify ;;
    state) state "$KEYCHAIN" ;;
    *) echo "Usage: scripts/release-keychain.sh create|status|verify|state" >&2; exit 2 ;;
esac
