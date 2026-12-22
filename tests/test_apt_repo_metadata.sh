#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

command -v reprepro >/dev/null 2>&1 ||
    fail "reprepro is required for the APT metadata test (apt-get install reprepro)"

base="${TEST_DIR}/repo"
mkdir -p "${base}/conf"
# SignWith is irrelevant to Release metadata; generate an unsigned fixture.
bash "${ROOT_DIR}/scripts/apt_repo_distributions.sh" "TESTKEY" |
    grep -v '^SignWith:' > "${base}/conf/distributions"

reprepro -b "$base" export >/dev/null
release="${base}/dists/stable/Release"
[[ -f "$release" ]] || fail "reprepro did not generate a Release file"
grep -q '^Valid-Until:' "$release" || fail "Release has no Valid-Until field"

valid_until="$(awk -F': ' '/^Valid-Until:/ { print $2; exit }' "$release")"
date_field="$(awk -F': ' '/^Date:/ { print $2; exit }' "$release")"
valid_epoch="$(date -u -d "$valid_until" +%s)"
date_epoch="$(date -u -d "$date_field" +%s)"
span=$(( valid_epoch - date_epoch ))
[[ "$span" -eq $((7 * 24 * 3600)) ]] ||
    fail "Valid-Until is ${span}s after Date, expected 7 days"

printf 'PASS: the generated APT Release carries a bounded Valid-Until (7 days)\n'
