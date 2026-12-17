#!/usr/bin/env bash
# Prints a hash of the third-party packages a build holds: MorseKit's pins (Package.resolved,
# which the app's packages resolve from too), the packages and package products Package.swift
# and project.yml name (also as a bare string in a target's dependencies), so dropping one
# builds everything again. The rest of both changes only
# how our own code builds. Keys the beta's package cache (beta.yml) and the checks'
# (check-stage).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
# For the rebuild warning, compare a commit using exactly the same fingerprint.
if (( $# )); then
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    git archive "$1" Packages/MorseKit/Package.{resolved,swift} project.yml | tar -x -C "$tmp"
    cd "$tmp"
fi
{
    cat Packages/MorseKit/Package.resolved
    tr -d '\n' <Packages/MorseKit/Package.swift | grep -oE '\.(package|product)\([^)]*\)' || true
    tr -d '\n' <Packages/MorseKit/Package.swift | grep -oE 'dependencies: *\[[^]]*\]' |
        grep -oE '"[^"]+"' | grep -vE '^"(Morse|morse-)' || true
    sed -n '/^packages:/,/^[^ #]/p' project.yml
    grep -E '^ +(- )?(package|product):' project.yml
} | shasum -a 256 | cut -c1-64
