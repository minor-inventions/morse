#!/usr/bin/env bash
# Report what survived the build. A cache hit alone can't tell us whether Xcode reused it.
set -euo pipefail
stage=$1 built=$2 start=$3 matched=$4 pins=$5 outcome=$6

if [[ $outcome != success || ! -d $built ]]; then
    echo "$stage rebuild: **incomplete**" >> "$GITHUB_STEP_SUMMARY"
    exit 0
fi

# Both SwiftPM and Xcode put object files under <target>.build. Only our own targets
# start with Morse (scripts/guards.sh). Ignore prebuilt files in package downloads.
level=$(find "$built" \( -name checkouts -o -name repositories -o -name artifacts \) -prune -o \
    -type f -name '*.o' ! -newer "$start" -print |
    sed -nE 's#.*/([^/]+\.build)/.*#\1#p' | awk '
    { if (tolower($0) ~ /^morse/) ours = 1; else packages = 1 }
    END { print (!packages ? "everything" : ours ? "warm" : "our code only") }')

echo "$stage rebuild: **$level**" | tee -a "$GITHUB_STEP_SUMMARY"
if [[ $level == everything ]]; then
    if [[ -z $matched ]]; then
        echo "::warning::$stage rebuilt everything. No cache restored for this Xcode. After an Xcode update the first build is cold. Check Warm caches if this persists."
    elif [[ $matched == "$pins"* ]]; then
        echo "::warning::$stage rebuilt everything despite restoring a build of the same packages. Check the restored build and file timestamps."
    else
        # A target edit can change the manifest without changing the package key.
        if ! previous=$("$(dirname "$0")/package-pins.sh" HEAD^ | cut -c1-16); then
            echo "::warning::$stage rebuilt everything. Could not check the previous package pins."
        elif [[ $pins == *-"$previous"- ]]; then
            echo "::warning::$stage rebuilt everything. This change kept the same pins, but the cache has different packages. Check Warm caches if a new build isn't already in progress."
        fi
    fi
fi
