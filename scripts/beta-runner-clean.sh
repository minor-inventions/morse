#!/usr/bin/env bash
# Removes what a beta job could leave on a self-hosted runner Mac (ADR 0067). beta.yml runs
# it first, for a job that was killed before its own cleanup, and last, whatever happened.
#
# release.sh --beta-sign already deletes its temporary keychain and key files from an EXIT
# trap. This is the net for when that trap can't run (a kill, a crash, a reboot):
#   - a beta keychain (…/morse-release.XXXXXX/beta.keychain-db) still in the user's keychain
#     search list or on disk is deleted, and a search-list entry whose file is gone is dropped.
#     Savi's release keychain (~/Library/Keychains/morse-release.keychain-db) never matches;
#   - release.sh temp folders in the runner's per-job temp folder ($RUNNER_TEMP; beta.yml
#     points TMPDIR there) are deleted. Only there: never the user's own temp folder, where
#     a local `just release` may be running;
#   - the build products in the checkout (.build, the generated Morse.xcodeproj) are deleted.
#     The checkout itself is what the runner keeps between jobs.
set -uo pipefail

is_beta_keychain() { [[ $1 == */morse-release.*/beta.keychain-db ]]; }

keep=()
dropped=0
while IFS= read -r line; do
    kc=$(sed -E 's/^[[:space:]]*"(.*)"[[:space:]]*$/\1/' <<<"$line")
    [[ -z $kc ]] && continue
    if is_beta_keychain "$kc"; then
        security delete-keychain "$kc" 2>/dev/null
        dropped=1
        echo "beta-runner-clean: removed a leftover beta keychain"
    else
        keep+=("$kc")
    fi
done < <(security list-keychains -d user)
# delete-keychain also takes it out of the search list. If its file was already gone, it
# can't, so write the list back without it.
if ((dropped && ${#keep[@]})) && security list-keychains -d user | grep -q 'morse-release\.[^/]*/beta\.keychain-db'; then
    security list-keychains -d user -s "${keep[@]}"
fi

tmp=${RUNNER_TEMP:-}
if [[ -n $tmp && -d $tmp ]]; then
    for d in "${tmp%/}"/morse-release.*; do
        [[ -d $d ]] || continue
        [[ -f $d/beta.keychain-db ]] && security delete-keychain "$d/beta.keychain-db" 2>/dev/null
        rm -rf "$d"
        echo "beta-runner-clean: removed a leftover release temp folder"
    done
fi

workspace=${GITHUB_WORKSPACE:-}
if [[ -n $workspace && -d $workspace/.git ]]; then
    rm -rf "$workspace/.build" "$workspace/Morse.xcodeproj"
fi
exit 0
