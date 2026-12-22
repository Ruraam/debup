#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

# No suite may reset the umask: the whole suite must be runnable under both
# the normal and a restrictive caller umask, with fixture permissions fixed
# where dpkg-deb requires it.
for test_file in "${ROOT_DIR}"/tests/test_*.sh; do
    if grep -q '^umask ' "$test_file"; then
        fail "$(basename "$test_file") resets the caller umask instead of fixing its fixtures"
    fi
done

# Representative suites, including the dpkg-deb fixture that used to fail
# under a restrictive umask.
for test_name in test_package_validation.sh test_history.sh; do
    if ( umask 077; bash "${ROOT_DIR}/tests/${test_name}" ) >"${TEST_DIR}/${test_name}.log" 2>&1; then
        :
    else
        tail -n 20 "${TEST_DIR}/${test_name}.log" >&2
        fail "${test_name} fails under umask 077"
    fi
done

printf 'PASS: no suite resets the umask and representative suites pass under a restrictive umask\n'
