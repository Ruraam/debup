#!/usr/bin/env bash
#
# Run every tests/test_*.sh suite with a hard timeout. Each suite declares
# its own umask, so the runner also works under a restrictive parent umask.
# Usage: run_test_suite.sh [tests-directory]
# Set TEST_SUMMARY_FILE to also write the counters (and the per-suite lines).
# Exits non-zero as soon as a suite failed; there is no bypass flag.
#

set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
TESTS_DIR="${1:-${SCRIPT_DIR}/../tests}"
TIMEOUT_SECONDS="${DEBUP_TEST_TIMEOUT:-600}"

[[ -d "$TESTS_DIR" ]] || {
    printf 'run_test_suite: %s is not a directory\n' "$TESTS_DIR" >&2
    exit 2
}

mapfile -t test_files < <(find "$TESTS_DIR" -maxdepth 1 -type f -name 'test_*.sh' -print | LC_ALL=C sort)
(("${#test_files[@]}" > 0)) || {
    printf 'run_test_suite: no test_*.sh found in %s\n' "$TESTS_DIR" >&2
    exit 2
}

log_file="$(mktemp)"
summary_file="$(mktemp)"
trap 'rm -f -- "$log_file" "$summary_file"' EXIT

total=0
passed=0
failed=0
skipped=0
for test_file in "${test_files[@]}"; do
    total=$((total + 1))
    name="$(basename "$test_file")"
    rc=0
    timeout "$TIMEOUT_SECONDS" bash "$test_file" > "$log_file" 2>&1 || rc=$?
    if [[ "$rc" -eq 0 ]] && grep -qE '^SKIP:' "$log_file"; then
        skipped=$((skipped + 1))
        printf 'SKIP %s\n' "$name" | tee -a "$summary_file"
    elif [[ "$rc" -eq 0 ]]; then
        passed=$((passed + 1))
        printf 'PASS %s\n' "$name" | tee -a "$summary_file"
    else
        failed=$((failed + 1))
        printf 'FAIL %s (rc=%s)\n' "$name" "$rc" | tee -a "$summary_file"
        tail -n 40 "$log_file" || true
    fi
done

counters="tests=${total} passed=${passed} failed=${failed} skipped=${skipped}"
printf '%s\n' "$counters"
if [[ -n "${TEST_SUMMARY_FILE:-}" ]]; then
    {
        printf '%s\n' "$counters"
        cat "$summary_file"
    } > "$TEST_SUMMARY_FILE"
fi

[[ "$failed" -eq 0 ]]
