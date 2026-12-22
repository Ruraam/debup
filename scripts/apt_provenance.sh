#!/usr/bin/env bash
#
# Provenance manifest for artifacts imported into the Debup APT repository.
#
# Only .deb files that were downloaded from a release of this repository and
# whose SHA-256 was checked against the published asset digest are recorded.
# The importer verifies the manifest again before reprepro signs anything, and
# refuses any unlisted .deb found under the download root.
#
# Usage:
#   apt_provenance.sh record <tag> <deb> <sha256> <manifest>
#   apt_provenance.sh verify <manifest> <debs-root>
#

set -Eeuo pipefail
IFS=$'\n\t'

fail() {
    printf '%s: %s\n' "$1" "$2" >&2
    exit 1
}

command="${1:-}"
case "$command" in
    record)
        tag="${2:-}"
        deb="${3:-}"
        sha="${4:-}"
        manifest="${5:-}"
        [[ -n "$tag" && -f "$deb" && -n "$manifest" ]] ||
            fail "apt_provenance_invalid" "record needs a tag, an existing .deb and a manifest"
        [[ "$sha" =~ ^[0-9a-f]{64}$ ]] ||
            fail "apt_provenance_invalid" "record needs a lowercase SHA-256"
        actual="$(sha256sum "$deb" | awk '{print $1}')"
        [[ "$actual" == "$sha" ]] ||
            fail "apt_provenance_mismatch" "$(basename "$deb") has $actual, expected $sha"
        printf '%s\t%s\t%s\n' "$tag" "$(basename "$deb")" "$sha" >> "$manifest"
        ;;
    verify)
        manifest="${2:-}"
        root="${3:-}"
        [[ -r "$manifest" ]] ||
            fail "apt_provenance_missing" "provenance manifest $manifest is missing"
        [[ -d "$root" ]] ||
            fail "apt_provenance_missing" "download root $root is missing"

        sorted_manifest="$(mktemp)"
        trap 'rm -f -- "$sorted_manifest"' EXIT
        LC_ALL=C sort -u "$manifest" > "$sorted_manifest"
        while IFS=$'\t' read -r tag asset sha; do
            [[ -n "$tag$asset$sha" ]] || continue
            [[ "$tag" =~ ^[A-Za-z0-9._+-]+$ ]] ||
                fail "apt_provenance_invalid" "manifest has an invalid release tag '$tag'"
            [[ "$asset" =~ ^[A-Za-z0-9][A-Za-z0-9+_.-]*\.deb$ && "$asset" != *".."* ]] ||
                fail "apt_provenance_invalid" "manifest has an invalid asset name '$asset'"
            [[ "$sha" =~ ^[0-9a-f]{64}$ ]] ||
                fail "apt_provenance_invalid" "manifest has an invalid digest for $asset"
            file="${root}/${tag}/${asset}"
            [[ -f "$file" ]] ||
                fail "apt_provenance_missing" "listed artifact $tag/$asset is missing"
            actual="$(sha256sum "$file" | awk '{print $1}')"
            [[ "$actual" == "$sha" ]] ||
                fail "apt_provenance_mismatch" "$tag/$asset has $actual, expected $sha"
            printf '%s\n' "$file"
        done < "$sorted_manifest"

        while IFS= read -r file; do
            relative="${file#"$root"/}"
            tag="${relative%%/*}"
            asset="${relative#*/}"
            if ! awk -F'\t' -v t="$tag" -v a="$asset" '$1 == t && $2 == a { found = 1 } END { exit !found }' "$sorted_manifest"; then
                fail "apt_provenance_unlisted" "$relative is not backed by a verified release asset"
            fi
        done < <(find "$root" -type f -name '*.deb' -print | LC_ALL=C sort)
        ;;
    *)
        fail "apt_provenance_invalid" "usage: apt_provenance.sh record|verify ..."
        ;;
esac
