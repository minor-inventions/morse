# Sourced by release.sh. Every build is a beta, numbered by its commit count on main. A stable
# release is a beta published again unchanged (scripts/promote.sh), so it keeps the beta's build.
version_fields() {
    [[ "$1" =~ ^([0-9]+\.[0-9]+\.[0-9]+)-beta\.([1-9][0-9]*)$ ]] || return 1
    short_version="${BASH_REMATCH[1]}"
    beta_number="${BASH_REMATCH[2]}"
    build="$2.1"
}
