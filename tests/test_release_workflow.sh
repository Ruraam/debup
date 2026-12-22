#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORKFLOW="${ROOT_DIR}/.github/workflows/release-deb.yml"
RUNNER="${ROOT_DIR}/scripts/run_test_suite.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

grep -Fq 'bash scripts/run_test_suite.sh' "$WORKFLOW" || fail "the release does not run the test suite"
if grep -q 'continue-on-error' "$WORKFLOW"; then
    fail "the release workflow can bypass a failing step"
fi
if grep -Eq 'run_test_suite\.sh.*\|\|' "$WORKFLOW"; then
    fail "the release test run has an error-swallowing fallback"
fi
test_line="$(grep -n 'Run the full test suite' "$WORKFLOW" | head -n 1 | cut -d: -f1)"
build_line="$(grep -n 'Build DEB package' "$WORKFLOW" | head -n 1 | cut -d: -f1)"
publish_line="$(grep -n 'Publish DEB to GitHub Release' "$WORKFLOW" | head -n 1 | cut -d: -f1)"
[[ -n "$test_line" && -n "$build_line" && -n "$publish_line" ]] || fail "release steps are missing"
[[ "$test_line" -lt "$build_line" && "$build_line" -lt "$publish_line" ]] ||
    fail "tests are not executed before build and publication"

grep -Fq 'sha256sum debup_*.deb installer.sh > SHA256SUMS' "$WORKFLOW" ||
    fail "release checksums do not cover every published artifact"
grep -Fq 'sha256sum --check SHA256SUMS' "$WORKFLOW" ||
    fail "release checksums are not verified before publication"
notes_block="$(awk '/Append the test report to the release notes/,0' "$WORKFLOW")"
grep -Fq '## Test summary' <<< "$notes_block" || fail "the release report does not list the test counters"
grep -Fq 'gh release edit' <<< "$notes_block" || fail "the release notes are not updated with the report"
grep -Fqi 'integrity' <<< "$notes_block" && grep -Fqi 'authenticity' <<< "$notes_block" ||
    fail "the release report does not distinguish integrity from authenticity"

mkdir -p "${TEST_DIR}/passing" "${TEST_DIR}/failing" "${TEST_DIR}/empty"
cat > "${TEST_DIR}/passing/test_one.sh" <<'EOF'
#!/usr/bin/env bash
echo "PASS one"
EOF
cat > "${TEST_DIR}/passing/test_two.sh" <<'EOF'
#!/usr/bin/env bash
echo "SKIP: not applicable here"
EOF
cat > "${TEST_DIR}/failing/test_bad.sh" <<'EOF'
#!/usr/bin/env bash
echo "FAIL bad"
exit 1
EOF

summary="${TEST_DIR}/summary.txt"
TEST_SUMMARY_FILE="$summary" bash "$RUNNER" "${TEST_DIR}/passing" >/dev/null ||
    fail "the passing fixture suite failed"
head -n 1 "$summary" | grep -Fxq 'tests=2 passed=1 failed=0 skipped=1' ||
    fail "unexpected passing counters: $(head -n 1 "$summary")"

if TEST_SUMMARY_FILE="${TEST_DIR}/bad-summary.txt" bash "$RUNNER" "${TEST_DIR}/failing" >/dev/null 2>&1; then
    fail "a failing suite did not block the runner"
fi
head -n 1 "${TEST_DIR}/bad-summary.txt" | grep -Fxq 'tests=1 passed=0 failed=1 skipped=0' ||
    fail "unexpected failing counters: $(head -n 1 "${TEST_DIR}/bad-summary.txt")"

if bash "$RUNNER" "${TEST_DIR}/empty" >/dev/null 2>&1; then
    fail "an empty test directory was accepted"
fi

printf 'PASS: the release runs the full suite before publishing, blocks on failure, and publishes verifiable checksums and test counters\n'
