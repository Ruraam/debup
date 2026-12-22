#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORKFLOW="${ROOT_DIR}/.github/workflows/sync-catalog.yml"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

grep -Fq 'SYNC_BRANCH: catalog/sync' "$WORKFLOW" || fail "the synchronization branch is not stable"
grep -Fq 'git push --force-with-lease origin "$SYNC_BRANCH"' "$WORKFLOW" ||
    fail "the catalog is not pushed to the dedicated branch"
if grep -Eqi 'git push[^#]*(origin[[:space:]]+)?(main|HEAD:main)' "$WORKFLOW"; then
    fail "a workflow path still pushes directly to main"
fi
if grep -Fq '[skip ci]' "$WORKFLOW"; then
    fail "the catalog PR path still skips CI"
fi
grep -Fq 'gh pr create' "$WORKFLOW" || fail "the workflow does not open a pull request"
grep -Fq 'gh pr edit' "$WORKFLOW" || fail "the workflow does not update the existing pull request"
grep -Fq 'gh workflow run installer-validation.yml --ref "$SYNC_BRANCH"' "$WORKFLOW" ||
    fail "the workflow does not dispatch CI on the synchronization branch"
grep -Fq 'summarize_catalog_diff.sh' "$WORKFLOW" || fail "the workflow does not summarize mappings"
grep -Fq 'pull-requests: write' "$WORKFLOW" || fail "the workflow cannot manage its pull request"
if grep -Eq '^[[:space:]]*(pages|id-token): write' "$WORKFLOW"; then
    fail "the catalog workflow asks for publishing permissions it does not need"
fi

OLD_DB="${TEST_DIR}/old_db"
NEW_DB="${TEST_DIR}/new_db"
OLD_ARCH="${TEST_DIR}/old_arch"
NEW_ARCH="${TEST_DIR}/new_arch"
OLD_DESC="${TEST_DIR}/old_desc"
NEW_DESC="${TEST_DIR}/new_desc"
printf '%s\n' \
    'base|github|acme/base' \
    'mapped|github|acme/mapped|real-mapped' \
    'moved|github|old/moved' \
    'removed|github|acme/removed' > "$OLD_DB"
printf '%s\n' \
    'base|github|acme/base' \
    'mapped|github|acme/mapped|new-mapped' \
    'added|github|acme/added' \
    'moved|github|new/moved' > "$NEW_DB"
printf 'base\tamd64\n' > "$OLD_ARCH"
printf 'base\tamd64 arm64\n' > "$NEW_ARCH"
printf 'base\tOld description\n' > "$OLD_DESC"
printf 'base\tNew description\n' > "$NEW_DESC"

summary="$(bash "${ROOT_DIR}/scripts/summarize_catalog_diff.sh" \
    "$OLD_DB" "$NEW_DB" "$OLD_ARCH" "$NEW_ARCH" "$OLD_DESC" "$NEW_DESC")"
grep -q 'explicit human review required' <<< "$summary" || fail "identity changes are not flagged for review"
grep -q 'expected_package changed.*`mapped`.*`real-mapped`.*`new-mapped`' <<< "$summary" ||
    fail "an expected_package mapping change was not named"
grep -q 'repository changed.*`moved`.*`old/moved`.*`new/moved`' <<< "$summary" ||
    fail "a repository identity change was not named"
grep -q 'added `added`' <<< "$summary" || fail "an added entry was not listed"
grep -q 'removed `removed`' <<< "$summary" || fail "a removed entry was not listed"
grep -q 'architecture lists changed for: base' <<< "$summary" ||
    fail "architecture-only changes were not reported"
grep -q 'descriptions changed for: base' <<< "$summary" ||
    fail "description-only changes were not reported"

printf 'base\tSame description\n' > "$NEW_DESC"
printf 'base\tamd64\n' > "$NEW_ARCH"
cp "$OLD_DB" "$NEW_DB"
summary="$(bash "${ROOT_DIR}/scripts/summarize_catalog_diff.sh" \
    "$OLD_DB" "$NEW_DB" "$OLD_ARCH" "$NEW_ARCH" "$OLD_DESC" "$NEW_DESC")"
grep -q 'None: no repository or `expected_package` mapping changed.' <<< "$summary" ||
    fail "a non-identity refresh did not say so explicitly"
grep -q 'descriptions changed for: base' <<< "$summary" ||
    fail "a description-only refresh did not report its change"

printf 'PASS: catalog synchronization opens a reviewed PR, never pushes main, dispatches CI, and summarizes identity changes\n'
