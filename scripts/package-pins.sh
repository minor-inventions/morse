#!/usr/bin/env bash
# Prints a hash of the third-party packages a build holds: MorseKit's pins (Package.resolved,
# which the app's packages resolve from too), the packages project.yml names, and the package
# products its targets use. The rest of project.yml and Package.swift change only how our own
# code builds. Keys the beta's package cache (beta.yml) and the checks' (check-stage).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
{
    cat Packages/MorseKit/Package.resolved
    sed -n '/^packages:/,/^[^ #]/p' project.yml
    grep -E '^ +(- )?(package|product):' project.yml
} | shasum -a 256 | cut -c1-64
