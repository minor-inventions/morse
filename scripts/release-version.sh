# Sourced by release.sh. A beta is numbered by its commit count on main. Sparkle compares the build
# number, so stable wins even if both releases were made from the same commit.
version_fields() {
    [[ "$1" =~ ^([0-9]+\.[0-9]+\.[0-9]+)(-beta\.([1-9][0-9]*))?$ ]] || return 1
    short_version="${BASH_REMATCH[1]}"
    beta_number="${BASH_REMATCH[3]:-}"
    build="$2.99"
    if [[ -n "$beta_number" ]]; then build="$2.1"; fi
}
