#!/usr/bin/env bash
#
# Print the reprepro distribution configuration for the Debup APT repository.
# Usage: apt_repo_distributions.sh <signing-key-id>
#
# ValidFor bounds the Release file: a mirror that stops refreshing cannot be
# served indefinitely by APT.
#

set -Eeuo pipefail

KEY_ID="${1:-}"
[[ -n "$KEY_ID" ]] || {
    printf 'apt_repo_distributions: a signing key id is required\n' >&2
    exit 2
}

cat <<EOF
Origin: debup
Label: debup
Codename: stable
Architectures: amd64 arm64 armhf i386
Components: main
Description: debup official repository
SignWith: ${KEY_ID}
ValidFor: 7d
EOF
