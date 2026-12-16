#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\\n\\t'

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=../debup-pkg/usr/local/share/debup/api_cache.sh
source "${ROOT_DIR}/debup-pkg/usr/local/share/debup/api_cache.sh"

TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/bin" "$TEST_DIR/tmp"
cat > "$TEST_DIR/bin/curl" <<'CURL'
#!/usr/bin/env bash
set -u
output=""
write_format=""
dump=""
while (($#)); do
    case "$1" in
        -o) output="$2"; shift 2 ;;
        -w) write_format="$2"; shift 2 ;;
        -D) dump="$2"; shift 2 ;;
        *) shift ;;
    esac
done
if [[ -n "$dump" && "$dump" != "-" ]]; then
    printf 'HTTP/2 %s\nETag: %s\n\n' "${CURL_HTTP_CODE:-200}" "${CURL_ETAG:-\"fake-etag\"}" > "$dump"
fi
[[ -n "$output" ]] || exit 2
if [[ -n "${CURL_MARKER:-}" ]]; then
    printf 'called\n' >> "$CURL_MARKER"
fi
printf '%s' "${CURL_BODY-}" > "$output"
# Mimic real curl: a failed transfer reports HTTP code 000 through -w and
# writes its diagnostic to stderr; a failed HTTP status reports its code.
if [[ "${CURL_EXIT:-0}" != "0" ]]; then
    printf 'curl: (%s) simulated transport failure\n' "$CURL_EXIT" >&2
    [[ -z "$write_format" ]] || printf '000'
    exit "${CURL_EXIT:-0}"
fi
[[ -z "$write_format" ]] || printf '%s' "${CURL_HTTP_CODE:-200}"
CURL
chmod +x "$TEST_DIR/bin/curl"
PATH="$TEST_DIR/bin:$PATH"
export PATH

CACHE_API_DIR="$TEST_DIR/cache"
TEMP_DIR="$TEST_DIR/tmp"
AUTH_HEADER=()
DRY_RUN=false
endpoint="repos/example/project/releases/latest"
cache_key="$(printf '%s' "$endpoint" | sha256sum)"
cache_key="${cache_key%% *}"
cache_file="$CACHE_API_DIR/$cache_key.json"
CURL_MARKER="$TEST_DIR/curl.calls"
export CURL_MARKER

CURL_BODY='{"tag_name":"v1.0"}'
export CURL_BODY
first="$(fetch_github_api "$endpoint" 30)"
[[ "$first" == '{"tag_name":"v1.0"}' ]]
[[ -s "$cache_file" ]]
[[ "$(stat -c '%a' "$CACHE_API_DIR")" == 700 ]]
[[ "$(stat -c '%a' "$cache_file")" == 600 ]]

rm -f "$CURL_MARKER"
CURL_EXIT=22
export CURL_EXIT
fresh="$(fetch_github_api "$endpoint" 30)"
[[ "$fresh" == '{"tag_name":"v1.0"}' ]]
[[ ! -e "$CURL_MARKER" ]]

touch -d '2 hours ago' "$cache_file"
if stale="$(fetch_github_api "$endpoint" 30 2>/dev/null)"; then
    printf 'FAIL: stale cache was returned after an API failure: %s\\n' "$stale" >&2
    exit 1
fi
[[ -z "$stale" ]]
[[ ! -s "$CURL_MARKER" || "$(wc -l < "$CURL_MARKER")" -eq 1 ]]
shopt -s nullglob
staging=("$CACHE_API_DIR"/.api.*)
[[ "${#staging[@]}" -eq 0 ]]

CURL_EXIT=0
CURL_BODY='[]'
export CURL_EXIT CURL_BODY
if fetch_github_api "$endpoint" 30 >/dev/null 2>&1; then
    printf 'FAIL: non-object JSON API response was accepted\\n' >&2
    exit 1
fi
[[ "$(cat "$cache_file")" == '{"tag_name":"v1.0"}' ]]

DRY_RUN=true
CACHE_API_DIR="$TEST_DIR/dry-cache"
CURL_BODY='{"tag_name":"v2.0"}'
export CURL_BODY
dry_result="$(fetch_github_api "$endpoint" 30)"
[[ "$dry_result" == '{"tag_name":"v2.0"}' ]]
[[ ! -e "$CACHE_API_DIR" ]]
tmp_files=("$TEMP_DIR"/*)
[[ "${#tmp_files[@]}" -eq 0 ]]

if fetch_github_api 'repos/example/../../etc/passwd' 30 >/dev/null 2>&1; then
    printf 'FAIL: invalid API endpoint was accepted\\n' >&2
    exit 1
fi

# HTTP 404 (a repository without releases) is a distinct, silent outcome:
# no JSON on stdout, nothing on stderr, nothing cached, dedicated exit code.
DRY_RUN=false
CACHE_API_DIR="$TEST_DIR/cache"
export CURL_EXIT=0
CURL_HTTP_CODE=404
CURL_BODY='{"message":"Not Found"}'
export CURL_HTTP_CODE CURL_BODY
missing_endpoint="repos/example/missing/releases/latest"
missing_key="$(printf '%s' "$missing_endpoint" | sha256sum)"
missing_key="${missing_key%% *}"
set +e
missing_out="$(fetch_github_api "$missing_endpoint" 30 2>"$TEST_DIR/404.err")"
missing_rc=$?
set -e
[[ "$missing_rc" -eq "$DEBUP_GITHUB_NOT_FOUND_RC" ]] || {
    printf 'FAIL: HTTP 404 exit code %s is not the not-found code %s\n' "$missing_rc" "$DEBUP_GITHUB_NOT_FOUND_RC" >&2
    exit 1
}
[[ -z "$missing_out" ]] || {
    printf 'FAIL: HTTP 404 returned output: %s\n' "$missing_out" >&2
    exit 1
}
[[ ! -s "$TEST_DIR/404.err" ]] || {
    printf 'FAIL: HTTP 404 was reported as an API failure: %s\n' "$(cat "$TEST_DIR/404.err")" >&2
    exit 1
}
[[ ! -e "$CACHE_API_DIR/$missing_key.json" ]] || {
    printf 'FAIL: HTTP 404 response was cached\n' >&2
    exit 1
}

# Other HTTP failures (for example 403 rate limiting) stay loud, keep the
# GitHub message, return a plain failure, and are never cached.
CURL_HTTP_CODE=403
CURL_BODY='{"message":"API rate limit exceeded"}'
export CURL_HTTP_CODE CURL_BODY
limited_endpoint="repos/example/limited/releases/latest"
limited_key="$(printf '%s' "$limited_endpoint" | sha256sum)"
limited_key="${limited_key%% *}"
set +e
limited_out="$(fetch_github_api "$limited_endpoint" 30 2>"$TEST_DIR/403.err")"
limited_rc=$?
set -e
[[ "$limited_rc" -eq 1 ]] || {
    printf 'FAIL: HTTP 403 exit code %s is not a plain failure\n' "$limited_rc" >&2
    exit 1
}
[[ -z "$limited_out" ]] || {
    printf 'FAIL: HTTP 403 returned output: %s\n' "$limited_out" >&2
    exit 1
}
grep -Fq 'HTTP 403: API rate limit exceeded' "$TEST_DIR/403.err" || {
    printf 'FAIL: HTTP 403 diagnostic lost the GitHub message: %s\n' "$(cat "$TEST_DIR/403.err")" >&2
    exit 1
}
grep -Fq 'stale cached data will not be used' "$TEST_DIR/403.err" || {
    printf 'FAIL: HTTP 403 diagnostic dropped the fail-closed notice: %s\n' "$(cat "$TEST_DIR/403.err")" >&2
    exit 1
}
[[ ! -e "$CACHE_API_DIR/$limited_key.json" ]] || {
    printf 'FAIL: HTTP 403 response was cached\n' >&2
    exit 1
}

# ETag revalidation: a stale entry with a stored ETag is revalidated
# conditionally; a 304 serves the cached body and refreshes its mtime.
DRY_RUN=false
CACHE_API_DIR="$TEST_DIR/cache"
export CURL_EXIT=0
CURL_HTTP_CODE=200
CURL_ETAG='"v1-etag"'
CURL_BODY='{"tag_name":"v3.0"}'
export CURL_HTTP_CODE CURL_ETAG CURL_BODY
etag_endpoint="repos/example/etag/releases/latest"
etag_key="$(printf '%s' "$etag_endpoint" | sha256sum)"
etag_key="${etag_key%% *}"
etag_cache="$CACHE_API_DIR/$etag_key.json"
etag_out="$(fetch_github_api "$etag_endpoint" 30)"
[[ "$etag_out" == '{"tag_name":"v3.0"}' ]] || {
    printf 'FAIL: ETag priming fetch returned unexpected body: %s\n' "$etag_out" >&2
    exit 1
}
[[ -f "$etag_cache.etag" && "$(cat "$etag_cache.etag")" == '"v1-etag"' ]] || {
    printf 'FAIL: ETag sidecar was not stored\n' >&2
    exit 1
}
touch -d '2 hours ago' "$etag_cache"
CURL_HTTP_CODE=304
CURL_BODY=''
export CURL_HTTP_CODE CURL_BODY
etag_out="$(fetch_github_api "$etag_endpoint" 30)"
[[ "$etag_out" == '{"tag_name":"v3.0"}' ]] || {
    printf 'FAIL: 304 revalidation did not serve the cached body: %s\n' "$etag_out" >&2
    exit 1
}
find "$etag_cache" -mmin '-30' -print -quit 2>/dev/null | grep -q . || {
    printf 'FAIL: 304 revalidation did not refresh the cache timestamp\n' >&2
    exit 1
}
rm -f "$CURL_MARKER"
etag_out="$(fetch_github_api "$etag_endpoint" 30)"
[[ "$etag_out" == '{"tag_name":"v3.0"}' && ! -e "$CURL_MARKER" ]] || {
    printf 'FAIL: revalidated cache entry was not served as fresh\n' >&2
    exit 1
}
staging_etag=("$CACHE_API_DIR"/.etag.*)
[[ "${#staging_etag[@]}" -eq 0 ]] || {
    printf 'FAIL: ETag staging files were left behind\n' >&2
    exit 1
}

printf 'PASS: GitHub API cache freshness, failure handling, HTTP 404/403 semantics, ETag revalidation, atomic writes, permissions, and dry-run behavior\n'
