#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

export SCRIPT_DIR="${ROOT_DIR}/debup-pkg/usr/local/bin"
export ELEVATE=""
export HISTORY_FILE="${TEST_DIR}/state/history.jsonl"
DEBUP_JSON_SCHEMA=1
# history.sh prints with the CLI colour variables; keep them defined under set -u.
RED="" GREEN="" YELLOW="" BLUE="" CYAN="" GRAY="" MAGENTA="" BOLD="" NC=""
export RED GREEN YELLOW BLUE CYAN GRAY MAGENTA BOLD NC

# shellcheck source=../debup-pkg/usr/local/share/debup/json.sh
source "${ROOT_DIR}/debup-pkg/usr/local/share/debup/json.sh"
# shellcheck source=../debup-pkg/usr/local/share/debup/history.sh
source "${ROOT_DIR}/debup-pkg/usr/local/share/debup/history.sh"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

last_entry() {
    tail -n 1 "$1" | jq -c '.'
}

# First use creates a private directory, a 0600 journal and a 0600 id counter.
debup_history_log install pkg-a "" apt "" "1.0" true ""
[[ -f "$HISTORY_FILE" ]] || fail "history file was not created"
[[ "$(stat -c %a "$(dirname "$HISTORY_FILE")")" == "700" ]] || fail "history directory is not 0700"
[[ "$(stat -c %a "$HISTORY_FILE")" == "600" ]] || fail "history file is not 0600"
[[ "$(stat -c %a "${HISTORY_FILE}.id")" == "600" ]] || fail "history id counter is not 0600"
last_entry "$HISTORY_FILE" | jq -e '.id == 1 and .package == "pkg-a" and .success == true' >/dev/null ||
    fail "first history entry is wrong"

debup_history_log update pkg-a "owner/repo" github "1.0" "2.0" true ""
last_entry "$HISTORY_FILE" | jq -e '.id == 2 and .action == "update" and .repo == "owner/repo"' >/dev/null ||
    fail "second history entry is wrong"

# A pre-existing 0644 journal is tightened to 0600 (documented choice).
chmod 0644 "$HISTORY_FILE"
debup_history_log install pkg-b "" apt "" "1.0" true ""
[[ "$(stat -c %a "$HISTORY_FILE")" == "600" ]] || fail "0644 history was not tightened to 0600"
last_entry "$HISTORY_FILE" | jq -e '.id == 3' >/dev/null || fail "tightening reset the id sequence"

# A symlink is refused with a named cause and its target is untouched.
lines_before="$(wc -l < "$HISTORY_FILE")"
ln -s "$HISTORY_FILE" "${TEST_DIR}/history-link.jsonl"
saved_history="$HISTORY_FILE"
HISTORY_FILE="${TEST_DIR}/history-link.jsonl"
if debup_history_log install pkg-c "" apt "" "1.0" true "" 2>"${TEST_DIR}/symlink.err"; then
    fail "symlinked history was accepted"
fi
grep -q 'symlink' "${TEST_DIR}/symlink.err" || fail "symlink refusal was not named"
[[ "$(wc -l < "$saved_history")" == "$lines_before" ]] || fail "symlinked history wrote to its target"
HISTORY_FILE="$saved_history"

# Concurrent appends: unique strictly monotonic ids, one valid JSON object per
# line, never two objects glued together.
concurrent_dir="${TEST_DIR}/concurrent"
install -d -m 0700 "$concurrent_dir"
concurrent_file="${concurrent_dir}/history.jsonl"
for i in $(seq 1 20); do
    (
        printf '{"action":"install","package":"p%s","success":true}\n' "$i" |
            bash "$HISTORY_APPEND_HELPER" "$concurrent_file"
    ) &
done
wait
jq -s -e 'length == 20 and ([.[].id] | unique | length == 20) and ([.[].id] == ([.[].id] | sort))' "$concurrent_file" >/dev/null ||
    fail "concurrent appends produced duplicate or unordered ids"
[[ "$(wc -l < "$concurrent_file")" == "20" ]] || fail "concurrent appends produced glued lines"

# A missing final newline is repaired before the next append.
no_newline="${concurrent_dir}/no-newline.jsonl"
printf '{"id":99,"action":"install","package":"old","success":true}' > "$no_newline"
printf '{"action":"install","package":"new","success":true}\n' | bash "$HISTORY_APPEND_HELPER" "$no_newline"
[[ "$(wc -l < "$no_newline")" == "2" ]] || fail "missing final newline was not repaired"
jq -R -s -e 'split("\n") | map(select(length > 0)) | length == 2 and (.[0] | fromjson | .id == 99) and (.[1] | fromjson | .id == 100)' "$no_newline" >/dev/null ||
    fail "append after a missing newline corrupted the journal"

# Ids stay monotonic after trailing lines are deleted and after corruption.
mono="${concurrent_dir}/monotonic.jsonl"
for i in 1 2 3; do
    printf '{"action":"install","package":"m%s","success":true}\n' "$i" | bash "$HISTORY_APPEND_HELPER" "$mono"
done
head -n 2 "$mono" > "${mono}.tmp" && mv -f -- "${mono}.tmp" "$mono"
printf '{"action":"install","package":"m4","success":true}\n' | bash "$HISTORY_APPEND_HELPER" "$mono"
printf 'not-json\n' >> "$mono"
printf '{"action":"install","package":"m5","success":true}\n' | bash "$HISTORY_APPEND_HELPER" "$mono"
mapfile -t mono_ids < <(jq -R -r 'try fromjson catch empty | .id? // empty' "$mono")
[[ "${mono_ids[*]}" == $'1\n2\n4\n5' ]] || fail "ids were reused after truncation/corruption: ${mono_ids[*]}"

# Corrupted lines are counted, located and reported, never silently dropped.
HISTORY_FILE="$mono"
debup_history_scan || fail "history scan failed on a readable file"
[[ "$HISTORY_CORRUPT_COUNT" == "1" ]] || fail "corrupted line count is $HISTORY_CORRUPT_COUNT, expected 1"
[[ "$HISTORY_FIRST_CORRUPT_LINE" == "4" ]] || fail "first corrupted line is $HISTORY_FIRST_CORRUPT_LINE, expected 4"
[[ "$(jq 'length' <<< "$HISTORY_ENTRIES_JSON")" == "4" ]] || fail "valid entries were lost by the scan"
set +e
history_json="$(debup_history_json)"
history_rc=$?
set -e
[[ "$history_rc" -eq 1 ]] || fail "history JSON with corruption exit code $history_rc, expected 1"
jq -e '.complete == false and .corrupt_lines == 1 and .errors[0].code == "history_corrupt_lines"' <<< "$history_json" >/dev/null ||
    fail "history JSON did not report the corruption"
history_json="$(debup_history_json show 4)"
jq -e '.entry.id == 4 and .complete == false and .corrupt_lines == 1' <<< "$history_json" >/dev/null ||
    fail "history show did not report the corruption"
text_rc=0
debup_history_text show 4 >/dev/null 2>"${TEST_DIR}/history-text.err" || text_rc=$?
[[ "$text_rc" -eq 0 ]] || {
    cat "${TEST_DIR}/history-text.err" >&2
    fail "history text show failed with status $text_rc"
}
grep -q 'corrupted history line' "${TEST_DIR}/history-text.err" || fail "history text hid the corruption"

# A write failure is visible in the output, and the journal is untouched.
mkdir -p "${TEST_DIR}/bad/history.jsonl"
HISTORY_FILE="${TEST_DIR}/bad/history.jsonl"
if debup_history_log install pkg-d "" apt "" "1.0" true "" 2>"${TEST_DIR}/write-failure.err"; then
    fail "unwritable history was reported as success"
fi
grep -q 'not recorded' "${TEST_DIR}/write-failure.err" || fail "write failure was swallowed"
HISTORY_FILE="$saved_history"

# A non-conforming owner is refused (stat is mocked so this also runs unprivileged).
mkdir -p "${TEST_DIR}/fakebin"
cat > "${TEST_DIR}/fakebin/stat" <<'FAKE_STAT'
#!/usr/bin/env bash
if [[ "$*" == *"%u"* && "$*" == *"history.jsonl"* && "${FAKE_OWNER_MISMATCH:-0}" == "1" ]]; then
    printf '12345\n'
    exit 0
fi
exec /usr/bin/stat "$@"
FAKE_STAT
chmod 0755 "${TEST_DIR}/fakebin/stat"
export FAKE_OWNER_MISMATCH=1
old_path="$PATH"
PATH="${TEST_DIR}/fakebin:$PATH"
hash -r
if debup_history_log install pkg-e "" apt "" "1.0" true "" 2>"${TEST_DIR}/owner.err"; then
    cat "${TEST_DIR}/owner.err" >&2
    fail "history owned by another user was accepted"
fi
PATH="$old_path"
hash -r
unset FAKE_OWNER_MISMATCH
grep -q 'unsafe owner' "${TEST_DIR}/owner.err" || fail "owner refusal was not named"

# A permission that cannot be tightened is refused too.
cat > "${TEST_DIR}/fakebin/chmod" <<'FAKE_CHMOD'
#!/usr/bin/env bash
if [[ "${FAKE_CHMOD_FAIL:-0}" == "1" && "$*" == *"history.jsonl"* ]]; then
    exit 1
fi
exec /usr/bin/chmod "$@"
FAKE_CHMOD
chmod 0755 "${TEST_DIR}/fakebin/chmod"
chmod 0644 "$HISTORY_FILE"
export FAKE_CHMOD_FAIL=1
old_path="$PATH"
PATH="${TEST_DIR}/fakebin:$PATH"
hash -r
if debup_history_log install pkg-f "" apt "" "1.0" true "" 2>"${TEST_DIR}/chmod.err"; then
    fail "unsecurable history permissions were accepted"
fi
PATH="$old_path"
hash -r
unset FAKE_CHMOD_FAIL
grep -q 'unsafe owner/permissions' "${TEST_DIR}/chmod.err" || fail "permission refusal was not named"
chmod 0600 "$HISTORY_FILE"

# Writing history while already holding the B2-2 mutation lock must not try to
# reacquire it (no deadlock).
lock_file="${TEST_DIR}/mutation.lock"
cat > "${TEST_DIR}/under-lock.sh" <<'UNDER_LOCK'
#!/usr/bin/env bash
set -u
source "$ROOT_UNDER_TEST/debup-pkg/usr/local/share/debup/json.sh"
source "$ROOT_UNDER_TEST/debup-pkg/usr/local/share/debup/history.sh"
debup_history_log install under-lock "" apt "" "1.0" true ""
UNDER_LOCK
exec 8>>"$lock_file"
flock -x 8
if ! timeout 10 env ROOT_UNDER_TEST="$ROOT_DIR" SCRIPT_DIR="$SCRIPT_DIR" ELEVATE="" \
    HISTORY_FILE="${TEST_DIR}/under-lock/history.jsonl" DEBUP_JSON_SCHEMA=1 \
    bash "${TEST_DIR}/under-lock.sh"; then
    fail "history append deadlocked while the mutation lock was held"
fi
flock -u 8
exec 8>&-
HISTORY_FILE="$saved_history"

# JSON numbers are always valid: leading zeros are normalized.
[[ "$(json_number_or_null 007)" == "7" ]] || fail "007 was not normalized to 7"
[[ "$(json_number_or_null 000)" == "0" ]] || fail "000 was not normalized to 0"
[[ "$(json_number_or_null 0010)" == "10" ]] || fail "0010 was not normalized to 10"
[[ "$(json_number_or_null '')" == "null" ]] || fail "empty number was not null"
printf '{"n":%s}\n' "$(json_number_or_null 007)" | jq -e '.n == 7' >/dev/null ||
    fail "normalized number is not valid JSON"

printf 'PASS: history permissions, symlink/owner refusal, atomic concurrent appends, monotonic ids, corruption reporting and lock independence\n'
