#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/fakebin" "$TEST_DIR/home" "$TEST_DIR/tree/usr/local/bin" "$TEST_DIR/etc/debup"

# Run the production dbp from a copied tree with the configuration dir
# redirected, exactly like test_cli_arguments.sh does.
cp -a "${ROOT_DIR}/debup-pkg/usr/local/share" "$TEST_DIR/tree/usr/local/"
sed "s|/etc/debup|$TEST_DIR/etc/debup|g" "${ROOT_DIR}/debup-pkg/usr/local/bin/dbp" > "$TEST_DIR/tree/usr/local/bin/dbp"
chmod 0755 "$TEST_DIR/tree/usr/local/bin/dbp"
DBP_COPY="$TEST_DIR/tree/usr/local/bin/dbp"
printf 'debup|Ruraam/debup\ntermscp|veeso/termscp\n' > "$TEST_DIR/etc/debup/sources.list"
: > "$TEST_DIR/etc/debup/.keep"

cat > "$TEST_DIR/fakebin/apt-cache" <<'FAKE'
#!/usr/bin/env bash
set -u
case "${1:-}" in
    search)
        printf '%s\n' 'fastfetch - neofetch-like tool for fetching system information' 'hyfetch - Command-line Tool that Presents System Info'
        ;;
    policy)
        shift
        for name in "$@"; do
            case "$name" in
                fastfetch) printf '%s\n' 'fastfetch:' '  Candidate: 2.40.4+dfsg-1' ;;
                hyfetch) printf '%s\n' 'hyfetch:' '  Candidate: 1.99.0-1.1' ;;
                *) printf '%s\n' "$name:" '  Candidate: (none)' ;;
            esac
        done
        ;;
    show)
        shift
        [[ "${1:-}" == "--no-all-versions" ]] && shift
        for name in "$@"; do
            case "$name" in
                fastfetch) printf '%s\n' 'Package: fastfetch' 'Architecture: arm64' 'Size: 506000' 'Description: neofetch-like tool for fetching system information' '' ;;
                hyfetch) printf '%s\n' 'Package: hyfetch' 'Architecture: all' 'Size: 12345' 'Description: Command-line Tool that Presents System Info' '' ;;
            esac
        done
        ;;
esac
FAKE

cat > "$TEST_DIR/fakebin/dpkg-query" <<'FAKE'
#!/usr/bin/env bash
set -u
format=""
names=()
while (($#)); do
    case "$1" in
        -W) shift ;;
        -f) format="$2"; shift 2 ;;
        -f*) format="${1#-f}"; shift ;;
        *) names+=("$1"); shift ;;
    esac
done
version_of() {
    case "$1" in
        fastfetch) printf '2.40.4+dfsg-1\n' ;;
        termscp) printf '1.2.3-1\n' ;;
        debup) printf '4.2.3\n' ;;
        *) return 1 ;;
    esac
}
status=0
for name in "${names[@]}"; do
    if [[ "$format" == *'${Package}'* ]]; then
        if ver="$(version_of "$name")"; then
            printf '%s\t%s\n' "$name" "$ver"
        else
            status=1
        fi
    else
        if ver="$(version_of "$name")"; then
            printf '%s\n' "$ver"
        else
            status=1
        fi
    fi
done
exit "$status"
FAKE

cat > "$TEST_DIR/fakebin/apt" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' 'Listing...' 'bash/stable 5.2.37-2+b10 arm64 [upgradable from: 5.2.37-2+b9]'
FAKE

cat > "$TEST_DIR/fakebin/apt-get" <<'FAKE'
#!/usr/bin/env bash
exit 0
FAKE

cat > "$TEST_DIR/fakebin/apt-mark" <<'FAKE'
#!/usr/bin/env bash
exit 0
FAKE

cat > "$TEST_DIR/fakebin/curl" <<'FAKE'
#!/usr/bin/env bash
set -u
output=""
write_format=""
url=""
while (($#)); do
    case "$1" in
        -o) output="$2"; shift 2 ;;
        -w) write_format="$2"; shift 2 ;;
        -D) shift 2 ;;
        -H) shift 2 ;;
        http*://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
printf '%s\n' "$url" >> "${CURL_LOG:-/dev/null}"
emit() {
    local body="$1" code="$2"
    if [[ -n "$output" && "$output" != "/dev/null" ]]; then
        printf '%s' "$body" > "$output"
    fi
    if [[ -n "$write_format" ]]; then
        printf '%s' "$code"
    fi
}
case "$url" in
    *api.github.com/rate_limit*)
        printf '%s\n' 'HTTP/2 200' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 4999' 'x-ratelimit-reset: 1797374622' ''
        ;;
    *api.github.com/search/repositories*)
        emit '{"total_count":3,"items":[{"full_name":"fastfetch-cli/fastfetch","fork":false,"stargazers_count":100,"description":"Fastfetch upstream description"},{"full_name":"someone/fastfetch-fork","fork":true,"stargazers_count":5,"description":"A fork"},{"full_name":"veeso/termscp","fork":false,"stargazers_count":50,"description":"terminal file transfer"}]}' 200
        ;;
    *api.github.com/repos/fastfetch-cli/fastfetch/releases/latest*)
        emit '{"id":111,"tag_name":"2.72.0","assets":[{"name":"fastfetch-linux-aarch64-polyfilled.deb","size":1556270,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-aarch64-polyfilled.deb"},{"name":"fastfetch-linux-x86_64-polyfilled.deb","size":1600000,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-x86_64-polyfilled.deb"},{"name":"fastfetch-linux-armhf-polyfilled.deb","size":1500000,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-armhf-polyfilled.deb"},{"name":"fastfetch-linux-i686-polyfilled.deb","size":1400000,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-i686-polyfilled.deb"}]}' 200
        ;;
    *api.github.com/repos/veeso/termscp/releases/latest*)
        if [[ "${FAKE_403_REPO:-}" == "veeso/termscp" ]]; then
            emit '{"message":"API rate limit exceeded"}' 403
        else
            emit '{"id":222,"tag_name":"v1.2.4","assets":[{"name":"termscp_1.2.4-1_arm64.deb","size":777,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_arm64.deb"},{"name":"termscp_1.2.4-1_arm64.deb.sha256","size":90,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_arm64.deb.sha256"},{"name":"termscp_1.2.4-1_amd64.deb","size":778,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_amd64.deb"},{"name":"termscp_1.2.4-1_amd64.deb.sha256","size":90,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_amd64.deb.sha256"},{"name":"termscp_1.2.4-1_armhf.deb","size":779,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_armhf.deb"},{"name":"termscp_1.2.4-1_armhf.deb.sha256","size":90,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_armhf.deb.sha256"}]}' 200
        fi
        ;;
    *api.github.com/repos/veeso/termscp/releases/tags/v1.2.3-1*)
        emit '{"id":221,"tag_name":"v1.2.3-1","assets":[{"name":"termscp_1.2.3-1_arm64.deb","size":776,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.3-1/termscp_1.2.3-1_arm64.deb"}]}' 200
        ;;
    *api.github.com/repos/Ruraam/debup/releases/latest*)
        emit '{"id":333,"tag_name":"v4.2.3","assets":[{"name":"debup_4.2.3_all.deb","size":39820,"browser_download_url":"https://github.com/Ruraam/debup/releases/download/v4.2.3/debup_4.2.3_all.deb"}]}' 200
        ;;
    *api.github.com/repos/fastfetch-cli/fastfetch)
        emit '{"full_name":"fastfetch-cli/fastfetch","description":"A maintained tool","stargazers_count":25650,"license":{"spdx_id":"MIT"}}' 200
        ;;
    *api.github.com/repos/someone/fastfetch-fork/releases/latest*)
        emit '{"id":444,"tag_name":"v9.9.9","assets":[{"name":"fastfetch_9.9.9_arm64.deb","size":1,"browser_download_url":"https://github.com/someone/fastfetch-fork/releases/download/v9.9.9/fastfetch_9.9.9_arm64.deb"}]}' 200
        ;;
    *)
        emit '{"message":"Not Found"}' 404
        ;;
esac
FAKE
chmod 0755 "$TEST_DIR/fakebin"/*

export CURL_LOG="$TEST_DIR/curl.log"
OUT_FILE="$TEST_DIR/out.json"
ERR_FILE="$TEST_DIR/err.txt"

reset_cache() {
    rm -rf -- "$TEST_DIR/home/.cache"
    : > "$CURL_LOG"
}

run_json() {
    reset_cache
    set +e
    env -i PATH="$TEST_DIR/fakebin:/usr/bin:/bin" HOME="$TEST_DIR/home" CURL_LOG="$CURL_LOG" \
        DEBUP_HISTORY_FILE="$TEST_DIR/history.jsonl" DEBUP_PLAN_DIR="$TEST_DIR/plans" \
        FAKE_403_REPO="${FAKE_403_REPO:-}" GITHUB_TOKEN="${GITHUB_TOKEN:-}" \
        bash "$DBP_COPY" "$@" > "$OUT_FILE" 2> "$ERR_FILE" </dev/null
    JSON_RC=$?
    set -e
}

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    printf '%s\n' '--- stdout ---' >&2
    cat "$OUT_FILE" >&2 || true
    printf '%s\n' '--- stderr ---' >&2
    cat "$ERR_FILE" >&2 || true
    exit 1
}

jq_assert() {
    jq -e "$1" "$OUT_FILE" >/dev/null 2>&1 || fail "$2"
}

# --- search: multisource, fork skipped, states, no ANSI -------------------
GITHUB_TOKEN=""
run_json --json search fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "search exit code $JSON_RC"
jq_assert '.schema == 1 and .command == "search" and .complete == true' "search envelope"
jq_assert '.results[] | select(.source == "apt" and .name == "fastfetch") | .version_installed == "2.40.4+dfsg-1" and .state == "installed" and (.actions | index("remove")) != null' "apt fastfetch entry"
jq_assert '.results[] | select(.source == "catalog") | .repo == "fastfetch-cli/fastfetch" and .version_available == "2.72.0" and .state == "update_available" and (.actions | index("update")) != null and (.limitations | index("publisher_checksum_unavailable")) != null' "catalog fastfetch entry"
jq_assert '.results[] | select(.source == "github" and .repo == "veeso/termscp") | .version_available == "1.2.4" and .version_installed == "1.2.3-1" and (.limitations | index("publisher_checksum_unavailable")) == null' "github termscp entry"
if jq -e '.results[] | select(.repo == "someone/fastfetch-fork")' "$OUT_FILE" >/dev/null 2>&1; then
    fail "fork candidate was not skipped"
fi
if grep -Fq 'fastfetch-fork/releases' "$CURL_LOG"; then
    fail "fork repository was probed despite being skipped"
fi
if grep -q "$(printf '\033')" "$OUT_FILE"; then
    fail "ANSI escape found in JSON stdout"
fi

# --- search source filters ---------------------------------------------------
run_json --json search fastfetch --source apt
[[ "$JSON_RC" -eq 0 ]] || fail "search --source apt exit code"
jq_assert '[.results[].source] | all(. == "apt")' "source apt filter"
run_json --json search fastfetch --source github
jq_assert '[.results[].source] | all(. == "github" or . == "catalog")' "source github filter"
run_json --json search fastfetch --source bogus
[[ "$JSON_RC" -eq 2 ]] || fail "invalid --source exit code $JSON_RC"
jq_assert '.errors[0].source == "usage"' "invalid --source envelope"

# --- info ---------------------------------------------------------------------
run_json --json info fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "info exit code"
jq_assert '.data.latest_version == "2.72.0" and .data.stars == 25650 and (.data.compatible_debs | length) == 1' "info data"
jq_assert '.data.system_architecture == "" or (.data.system_architecture | length > 0)' "info architecture present"

# --- list (tracked fixture) -----------------------------------------------------
run_json --json list
[[ "$JSON_RC" -eq 0 ]] || fail "list exit code"
jq_assert '.packages | length == 2' "list length"
jq_assert '.packages[] | select(.package == "termscp") | .state == "update_available" and .latest_version == "1.2.4"' "list termscp state"
jq_assert '.packages[] | select(.package == "debup") | .state == "up_to_date"' "list debup state"

# --- updates (dry) ---------------------------------------------------------------
run_json --json -d update
[[ "$JSON_RC" -eq 0 ]] || fail "updates exit code"
jq_assert '.apt[] | select(.name == "bash") | .available_version == "5.2.37-2+b10"' "updates apt entry"
jq_assert '.github[] | select(.name == "termscp") | .available_version == "1.2.4"' "updates github entry"
jq_assert '.complete == true and .errors.apt == null and .errors.github == null' "updates complete"

FAKE_403_REPO="veeso/termscp"
export FAKE_403_REPO
run_json --json -d update
[[ "$JSON_RC" -eq 1 ]] || fail "updates with API failure exit code $JSON_RC"
jq_assert '.complete == false and (.errors.github | tostring | contains("403"))' "updates incomplete envelope"
FAKE_403_REPO=""
export FAKE_403_REPO

# --- stats ------------------------------------------------------------------------
run_json --json stats
[[ "$JSON_RC" -eq 0 ]] || fail "stats exit code"
jq_assert '.quota.remaining == 4999 and .quota.limit == 5000 and .network_ok == true' "stats quota"
jq_assert '.github_tracked.count == 2' "stats tracked count"
catalog_lines="$(wc -l < "$TEST_DIR/tree/usr/local/share/debup/curated_db.txt" | tr -d ' ')"
jq_assert ".catalog.entries == $catalog_lines" "stats catalog entries"

# --- history / doctor / undo ---------------------------------------------------------
run_json --json history
[[ "$JSON_RC" -eq 0 ]] || fail "empty history exit code"
jq_assert '.entries | length == 0' "empty history"

cat > "$TEST_DIR/history.jsonl" <<'HISTORY'
{"id":1,"time":"2026-12-15T10:00:00Z","action":"install","package":"bash","repo":null,"source":"apt","old_version":null,"new_version":"5.2.37-2+b10","success":true,"error":null}
{"id":2,"time":"2026-12-15T11:00:00Z","action":"update","package":"termscp","repo":"veeso/termscp","source":"github","old_version":"1.2.3-1","new_version":"1.2.4-1","success":true,"error":null}
{"id":3,"time":"2026-12-15T12:00:00Z","action":"remove","package":"extras","repo":null,"source":"apt","old_version":"1.0","new_version":null,"success":false,"error":"apt_purge_failed"}
HISTORY

run_json --json history
jq_assert '.entries | length == 3' "history entries"
run_json --json history --limit 2
jq_assert '(.entries | length == 2) and (.entries[0].id == 2)' "history limit"
run_json --json history show 1
jq_assert '.entry.package == "bash" and .entry.action == "install"' "history show by id"
run_json --json history show
jq_assert '.entry.id == 3 and .entry.success == false' "history show last"

run_json --json undo --dry-run
[[ "$JSON_RC" -eq 0 ]] || fail "undo dry-run exit code"
jq_assert '.proposal.package == "termscp" and .proposal.repo == "veeso/termscp" and .proposal.tag == "v1.2.3-1" and .proposal.from_version == "1.2.3-1"' "undo proposal"
run_json --json undo
[[ "$JSON_RC" -eq 2 ]] || fail "undo without dry-run exit code $JSON_RC"

run_json --json doctor
[[ "$JSON_RC" -eq 0 ]] || fail "doctor exit code"
jq_assert '[.checks[].name] | index("dpkg_audit") != null and index("sources_list") != null and index("catalog") != null and index("history") != null' "doctor checks present"
jq_assert '.checks[] | select(.name == "github_api") | .detail | contains("4999")' "doctor quota detail"
jq_assert '.checks[] | select(.name == "history") | .detail | contains("apt_purge_failed")' "doctor history failure detail"

# --- unsupported command ------------------------------------------------------------
run_json --json install foo
[[ "$JSON_RC" -eq 2 ]] || fail "unsupported exit code $JSON_RC"
jq_assert '.error == "json_not_supported" and .command == "install"' "unsupported envelope"

# --- token never leaks ---------------------------------------------------------------
GITHUB_TOKEN="SECRET_TEST_TOKEN_VALUE"
export GITHUB_TOKEN
run_json --json search fastfetch
if grep -Fq 'SECRET_TEST_TOKEN_VALUE' "$OUT_FILE" "$ERR_FILE"; then
    fail "token leaked into JSON output"
fi
GITHUB_TOKEN=""
export GITHUB_TOKEN

printf 'PASS: JSON search/info/list/updates/stats envelopes, source filters, fork skipping, failure semantics, and token non-exposure\n'
