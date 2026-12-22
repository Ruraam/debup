#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TOOL="${ROOT_DIR}/scripts/apt_provenance.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

root="${TEST_DIR}/debs"
manifest="${TEST_DIR}/provenance.tsv"
mkdir -p "${root}/v1.0"
printf 'verified package\n' > "${root}/v1.0/debup_1.0_all.deb"
sha="$(sha256sum "${root}/v1.0/debup_1.0_all.deb" | awk '{print $1}')"
bash "$TOOL" record "v1.0" "${root}/v1.0/debup_1.0_all.deb" "$sha" "$manifest"
[[ "$(bash "$TOOL" verify "$manifest" "$root")" == "${root}/v1.0/debup_1.0_all.deb" ]] ||
    fail "a verified artifact was not returned"

printf 'stray package\n' > "${root}/v1.0/stray_1.0_all.deb"
if bash "$TOOL" verify "$manifest" "$root" 2>"${TEST_DIR}/unlisted.err"; then
    fail "an unlisted .deb was accepted"
fi
grep -q 'apt_provenance_unlisted' "${TEST_DIR}/unlisted.err" || fail "unlisted artifact refusal was not named"
rm -f "${root}/v1.0/stray_1.0_all.deb"

printf 'tampered package\n' > "${root}/v1.0/debup_1.0_all.deb"
if bash "$TOOL" verify "$manifest" "$root" 2>"${TEST_DIR}/mismatch.err"; then
    fail "a tampered artifact was accepted"
fi
grep -q 'apt_provenance_mismatch' "${TEST_DIR}/mismatch.err" || fail "tampered artifact refusal was not named"

if bash "$TOOL" verify "${TEST_DIR}/missing.tsv" "$root" 2>"${TEST_DIR}/missing.err"; then
    fail "a missing provenance manifest was accepted"
fi
grep -q 'apt_provenance_missing' "${TEST_DIR}/missing.err" || fail "missing manifest refusal was not named"

printf 'unverified package\n' > "${TEST_DIR}/loose.deb"
if bash "$TOOL" record "v1.0" "${TEST_DIR}/loose.deb" "$(printf '0%.0s' {1..64})" "$manifest" 2>"${TEST_DIR}/record.err"; then
    fail "recording a wrong digest was accepted"
fi
grep -q 'apt_provenance_mismatch' "${TEST_DIR}/record.err" || fail "record mismatch was not named"

printf 'PASS: APT artifacts are imported only from a verified release provenance manifest\n'
