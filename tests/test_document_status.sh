#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
STATUS_DOC="${ROOT_DIR}/docs/DOCUMENT-STATUS.md"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

mapfile -t documents < <(
    cd "$ROOT_DIR"
    printf '%s\n' README.md README.fr.md README.es.md docs/*.md | LC_ALL=C sort
)
[[ "${#documents[@]}" -gt 10 ]] || fail "document inventory is unexpectedly small"

for rel in "${documents[@]}"; do
    file="${ROOT_DIR}/${rel}"
    status_line="$(grep -m 1 'Document status:' "$file" || true)"
    [[ -n "$status_line" ]] || fail "$rel does not declare its document status"
    case "$status_line" in
        *'current'*|*'partially stale'*|*'historical'*) ;;
        *) fail "$rel has an unknown status: $status_line" ;;
    esac
    grep -Fq "\`${rel}\`" "$STATUS_DOC" || fail "$rel is missing from DOCUMENT-STATUS.md"
done

grep -Fq '49e465e' "$STATUS_DOC" || fail "the status inventory does not name the reference commit"

# Claims superseded by lots A–D must not survive as current statements.
if grep -rIn 'raw.githubusercontent.com/Ruraam/debup/main/installer.sh' \
    "${ROOT_DIR}/README.md" "${ROOT_DIR}/README.fr.md" "${ROOT_DIR}/README.es.md" "${ROOT_DIR}/docs" >/dev/null 2>&1; then
    fail "a document still pipes the moving main installer"
fi
if grep -rIn 'AUTH_HEADER' "${ROOT_DIR}/docs" "${ROOT_DIR}/README.md" >/dev/null 2>&1; then
    fail "a document still describes the token-bearing AUTH_HEADER"
fi
if grep -In 'main.*published 4\.x\|main.*stays.*4\.x' "${ROOT_DIR}/docs"/*.md >/dev/null 2>&1; then
    fail "a document still claims main is the 4.x line"
fi
# The only allowed 591-entry count is inside a document explicitly marked historical.
while IFS=: read -r file _rest; do
    [[ -n "$file" ]] || continue
    grep -q 'Document status: historical' "$file" ||
        fail "$file quotes the old 591-entry count without being historical"
done < <(grep -rIn '591.*entr' "${ROOT_DIR}/README.md" "${ROOT_DIR}/README.fr.md" "${ROOT_DIR}/README.es.md" "${ROOT_DIR}/docs"/*.md 2>/dev/null || true)

printf 'PASS: every document declares a status, the inventory covers all of them, and superseded claims are historical only\n'
