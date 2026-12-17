#!/usr/bin/env bash
# Report what survived the build. A cache hit alone can't tell us whether Xcode reused it.
set -euo pipefail
stage=$1 built=$2 start=$3 matched=$4 pins=$5

if [[ ! -d $built ]]; then
    echo "$stage rebuild: no build directory produced" >> "$GITHUB_STEP_SUMMARY"
    exit 0
fi

# Both SwiftPM and Xcode put object files under <target>.build. Only our own targets
# start with Morse (scripts/guards.sh). Ignore prebuilt files in package downloads.
level=$(find "$built" \( -name checkouts -o -name repositories -o -name artifacts \) -prune -o \
    -type f -name '*.o' ! -newer "$start" -print | awk -F/ '
    {
        for (i = NF - 1; i > 0; i--) {
            if ($i !~ /.+\.build$/) continue
            if (tolower($i) ~ /^morse/) ours = 1
            else packages = 1
            break
        }
    }
    END { print (!packages ? "everything" : ours ? "warm" : "our code only") }')

echo "$stage rebuild: **$level**" | tee -a "$GITHUB_STEP_SUMMARY"
if [[ $level == everything ]]; then
    if [[ -z $matched ]]; then
        echo "::warning::$stage rebuilt everything. No cache restored for this Xcode. Check the Warm caches workflow."
    elif [[ $matched == "$pins"* ]]; then
        echo "::warning::$stage rebuilt everything despite restoring a build of the same packages. Check the restored build and file timestamps."
    elif git diff --quiet --no-renames HEAD^ HEAD -- Packages/MorseKit/Package.{resolved,swift} project.yml; then
        echo "::warning::$stage rebuilt everything. The cached packages differ but this change didn't touch package inputs. Check the Warm caches workflow."
    fi
fi
