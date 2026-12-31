#!/usr/bin/env bash
set -euo pipefail
contents="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
stage="$TARGET_TEMP_DIR/cleaner"
"$SRCROOT/scripts/build-cleaner.sh" "$stage"
mkdir -p "$contents/Helpers/lib" "$contents/Resources"
cp "$stage/llama-LICENSE" "$contents/Resources/"
cp "$stage"/lib/*.dylib "$contents/Helpers/lib/"
cp "$stage/morse-cleaner" "$contents/Helpers/"
if [[ ${CODE_SIGNING_ALLOWED:-YES} != NO ]]; then
    flags=(--force --options runtime --timestamp=none --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}")
    for lib in "$contents"/Helpers/lib/*.dylib; do
        codesign "${flags[@]}" "$lib"
    done
    codesign "${flags[@]}" --identifier "$PRODUCT_BUNDLE_IDENTIFIER.morse-cleaner" "$contents/Helpers/morse-cleaner"
fi
