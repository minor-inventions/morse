# Sourced by release.sh. Prereleases are numbered by its commit count on main. A stable
# release is a beta published again unchanged (scripts/promote.sh), so it keeps the beta's build.
version_fields() {
    [[ "$1" =~ ^([0-9]+\.[0-9]+\.[0-9]+)-(beta|development)\.([1-9][0-9]*)$ ]] || return 1
    short_version="${BASH_REMATCH[1]}"
    channel="${BASH_REMATCH[2]}"
    beta_number="${BASH_REMATCH[3]}"
    build="$2.1"
    if [[ "$channel" == development ]]; then build="$2.2"; fi
}
