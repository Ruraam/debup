#!/usr/bin/env bash
#
# Strict validation helpers for downloaded Debian packages.
#

DEB_VALIDATED_PACKAGE=""
DEB_VALIDATED_VERSION=""
DEB_VALIDATED_ARCHITECTURE=""
DEB_VALIDATION_ERROR=""
DEB_VALIDATION_ERROR_CODE=""
DEB_IDENTITY_OBSERVED=""
DEB_VERSION_FLOOR_ERROR=""

deb_validation_fail() {
    DEB_VALIDATION_ERROR_CODE="$1"
    DEB_VALIDATION_ERROR="$2"
    printf '%s\n' "$2" >&2
    return 1
}

validate_release_asset_selection() {
    local release_json="$1"
    local expected_release_id="$2"
    local expected_asset="$3"

    [[ "$expected_release_id" =~ ^[1-9][0-9]*$ ]] || return 1
    [[ "$expected_asset" =~ ^[A-Za-z0-9][A-Za-z0-9+_.-]*\.deb$ && "$expected_asset" != *".."* ]] || return 1

    jq -e --arg expected_id "$expected_release_id" --arg asset_name "$expected_asset" '
        type == "object" and
        ((.id | tostring) == $expected_id) and
        (.tag_name | type == "string" and length > 0 and (test("[[:cntrl:]]") | not)) and
        (.assets | type == "array") and
        ([.assets[] | select(.name == $asset_name)] | length == 1) and
        ([
            .assets[]
            | select(.name == $asset_name)
            | .browser_download_url
            | select(type == "string" and test("^https://github\\.com/[^[:space:]]+$"))
        ] | length == 1)
    ' >/dev/null 2>&1 <<< "$release_json"
}

select_compatible_deb_asset() {
    local assets="$1"
    local distro_pref="${2,,}"
    local asset first_asset=""

    while IFS= read -r asset; do
        [[ -n "$asset" ]] || continue
        [[ "$asset" =~ ^[A-Za-z0-9][A-Za-z0-9+_.-]*\.deb$ && "$asset" != *".."* ]] || continue

        [[ -n "$first_asset" ]] || first_asset="$asset"
        if [[ -n "$distro_pref" && "${asset,,}" == *"$distro_pref"* ]]; then
            printf '%s\n' "$asset"
            return 0
        fi
    done <<< "$assets"

    [[ -n "$first_asset" ]] || return 1
    printf '%s\n' "$first_asset"
}

deb_version_is_not_newer() {
    local candidate_version="$1"
    local installed_version="$2"
    dpkg --compare-versions "$candidate_version" le "$installed_version"
}

deb_version_is_valid() {
    [[ -n "${1:-}" ]] && dpkg --validate-version "$1" >/dev/null 2>&1
}

deb_version_matches_release_floor() {
    local package_version="$1"
    local release_version="$2"

    DEB_VERSION_FLOOR_ERROR=""
    if ! deb_version_is_valid "$release_version"; then
        DEB_VERSION_FLOOR_ERROR="release version '$release_version' is not a valid dpkg version"
        return 1
    fi
    if ! deb_version_is_valid "$package_version"; then
        DEB_VERSION_FLOOR_ERROR="package version '$package_version' is not a valid dpkg version"
        return 1
    fi
    dpkg --compare-versions "$package_version" ge "$release_version"
}

apt_plan_has_removals() {
    local plan="$1"
    awk '$1 == "Remv" || $1 == "Purg" { found = 1 } END { exit !found }' <<< "$plan"
}

download_file_atomic() {
    local url="$1"
    local destination="$2"
    local timeout="${3:-300}"
    local show_progress="${4:-false}"
    local staging_file connect_timeout
    local -a curl_args=()

    [[ "$url" =~ ^https://[^[:space:]]+$ && -n "$destination" ]] || {
        printf 'Invalid HTTPS download URL or destination.\n' >&2
        return 1
    }
    [[ "$timeout" =~ ^[0-9]+$ && "$timeout" -gt 0 ]] || {
        printf 'Download timeout must be a positive integer.\n' >&2
        return 1
    }

    # The overall budget ($timeout, up to 300s for a package) must not be
    # undermined by a short connect budget: on slow or proxied networks the
    # DNS/TCP/TLS handshake to the release-asset host can legitimately take
    # longer than 10s even though the transfer itself is fast. Give the
    # connect phase up to 30s (still bounded, still retried, and never more
    # than the overall budget).
    connect_timeout="$timeout"
    if [ "$connect_timeout" -gt 30 ]; then
        connect_timeout=30
    fi
    curl_args=(-fsSL --proto '=https' --proto-redir '=https' --max-redirs 10 --connect-timeout "$connect_timeout" --max-time "$timeout" --retry 2 --retry-delay 1)

    staging_file=$(mktemp "${destination}.part.XXXXXX") || {
        printf 'Unable to create a staging file for the download.\n' >&2
        return 1
    }
    if [[ "$show_progress" == true ]]; then
        curl_args+=(--progress-bar)
    fi

    if ! curl "${curl_args[@]}" -o "$staging_file" "$url"; then
        rm -f -- "$staging_file"
        printf 'Download failed; the destination was not replaced.\n' >&2
        return 1
    fi
    if [[ ! -s "$staging_file" ]]; then
        rm -f -- "$staging_file"
        printf 'Download returned an empty file; the destination was not replaced.\n' >&2
        return 1
    fi
    if ! mv -f -- "$staging_file" "$destination"; then
        rm -f -- "$staging_file"
        printf 'Unable to atomically publish the downloaded file.\n' >&2
        return 1
    fi
}

validate_deb_metadata() {
    local deb_file="$1"
    local expected_arch="$2"
    local expected_package="${3:-}"
    local package version architecture

    DEB_VALIDATED_PACKAGE=""
    DEB_VALIDATED_VERSION=""
    DEB_VALIDATED_ARCHITECTURE=""
    DEB_VALIDATION_ERROR=""
    DEB_VALIDATION_ERROR_CODE=""
    DEB_IDENTITY_OBSERVED=""

    [[ -f "$deb_file" && -s "$deb_file" ]] || {
        deb_validation_fail "deb_missing" "Downloaded Debian package is missing or empty."
        return 1
    }

    package=$(dpkg-deb -f "$deb_file" Package) || {
        deb_validation_fail "package_field_unreadable" "Unable to read the Debian Package field."
        return 1
    }
    version=$(dpkg-deb -f "$deb_file" Version) || {
        deb_validation_fail "version_field_unreadable" "Unable to read the Debian Version field."
        return 1
    }
    architecture=$(dpkg-deb -f "$deb_file" Architecture) || {
        deb_validation_fail "architecture_field_unreadable" "Unable to read the Debian Architecture field."
        return 1
    }

    [[ "$package" =~ ^[a-z0-9][a-z0-9+.-]*$ ]] || {
        deb_validation_fail "invalid_package_name" "Invalid Debian package name in downloaded archive: $package"
        return 1
    }

    if ! [[ -n "$version" && "$version" != *[$'\n\r']* ]] && dpkg --validate-version "$version" >/dev/null 2>&1; then
        deb_validation_fail "invalid_version" "Invalid or missing Debian package version."
        return 1
    fi
    [[ "$architecture" == "all" || "$architecture" =~ ^[a-z0-9][a-z0-9-]*$ ]] || {
        deb_validation_fail "invalid_architecture" "Invalid Debian architecture in downloaded archive."
        return 1
    }
    [[ "$architecture" == "$expected_arch" || "$architecture" == "all" ]] || {
        deb_validation_fail "architecture_mismatch" "Package architecture ($architecture) does not match system architecture ($expected_arch)."
        return 1
    }
    if [[ -n "$expected_package" && "$package" != "$expected_package" ]]; then
        DEB_IDENTITY_OBSERVED="$package"
        deb_validation_fail "package_identity_mismatch" "Package identity mismatch: expected $expected_package, received $package."
        return 1
    fi

    DEB_VALIDATED_PACKAGE="$package"
    DEB_VALIDATED_VERSION="$version"
    DEB_VALIDATED_ARCHITECTURE="$architecture"
}

verify_deb_sha256() {
    local deb_file="$1"
    local manifest="$2"
    local expected_name="$3"
    local expected_hash actual_hash

    [[ -s "$deb_file" && -s "$manifest" && -n "$expected_name" ]] || {
        printf 'Package or checksum manifest is missing or empty.\n' >&2
        return 1
    }

    expected_hash=$(awk -v wanted="$expected_name" '
        function valid_hash(value) {
            return length(value) == 64 && value ~ /^[[:xdigit:]]+$/
        }
        NF == 1 {
            records++
            if (valid_hash($1)) {
                bare_count++
                bare_hash = tolower($1)
            }
            next
        }
        NF >= 2 {
            records++
            hash = $1
            file = $2
            sub(/^\*/, "", file)
            sub(/^\.\//, "", file)
            n = split(file, parts, "/")
            if (parts[n] == wanted) {
                if (valid_hash(hash)) {
                    matches++
                    selected = tolower(hash)
                } else {
                    invalid_matches++
                }
            }
        }
        END {
            if (matches == 1 && invalid_matches == 0) {
                print selected
                exit 0
            }
            if (matches > 1 || invalid_matches > 0) {
                exit 2
            }
            if (records == 1 && bare_count == 1) {
                print bare_hash
                exit 0
            }
            exit 1
        }
    ' "$manifest") || {
        printf 'Checksum manifest has no unique valid SHA-256 entry for %s.\n' "$expected_name" >&2
        return 1
    }

    actual_hash=$(sha256sum -- "$deb_file") || {
        printf 'Unable to calculate the downloaded package SHA-256.\n' >&2
        return 1
    }
    actual_hash="${actual_hash%% *}"
    [[ "$actual_hash" =~ ^[[:xdigit:]]{64}$ ]] || {
        printf 'Local SHA-256 calculation returned an invalid digest.\n' >&2
        return 1
    }

    if [[ "${actual_hash,,}" != "$expected_hash" ]]; then
        printf 'SHA-256 mismatch for %s.\n' "$expected_name" >&2
        return 1
    fi
}
