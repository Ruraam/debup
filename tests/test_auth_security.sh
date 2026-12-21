#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

AUTH_HELPER="${ROOT_DIR}/debup-pkg/usr/local/share/debup/auth.sh"
DBP_FILE="${ROOT_DIR}/debup-pkg/usr/local/bin/dbp"
export HOME="${TEST_DIR}/home"
export XDG_CONFIG_HOME="${HOME}/.config"
export CONF_DIR="${TEST_DIR}/etc/debup"
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$CONF_DIR"
TOKEN_FILE="${XDG_CONFIG_HOME}/debup/token"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

expect_refused() {
    local code="$1" label="$2"
    shift 2
    if ( "$@" ) >"${TEST_DIR}/out" 2>"${TEST_DIR}/err"; then
        fail "$label was accepted"
    fi
    grep -q "$code" "${TEST_DIR}/err" || {
        cat "${TEST_DIR}/err" >&2
        fail "$label refusal did not name $code"
    }
}

# No token source: anonymous, not an error.
( unset GITHUB_TOKEN; source "$AUTH_HELPER"; [[ -z "$GITHUB_TOKEN" ]]; ! debup_auth_configured ) ||
    fail "tokenless startup is not anonymous"

# Explicit environment token.
( export GITHUB_TOKEN=envtoken; source "$AUTH_HELPER"; [[ "$GITHUB_TOKEN" == envtoken ]]; debup_auth_configured ) ||
    fail "environment token was not used"

# A private user token file is accepted.
mkdir -p "$(dirname "$TOKEN_FILE")"
printf 'filetoken\n' > "$TOKEN_FILE"
chmod 0600 "$TOKEN_FILE"
( unset GITHUB_TOKEN; source "$AUTH_HELPER"; [[ "$GITHUB_TOKEN" == filetoken ]] ) ||
    fail "0600 token file was not used"

# Broader permissions are refused, and anonymous fallback needs an explicit request.
chmod 0644 "$TOKEN_FILE"
expect_refused token_file_permissions "0644 token file" \
    bash -c 'unset GITHUB_TOKEN; source "$1"' _ "$AUTH_HELPER"
( export DEBUP_ALLOW_ANONYMOUS=1; unset GITHUB_TOKEN; source "$AUTH_HELPER"; [[ -z "$GITHUB_TOKEN" ]] ) ||
    fail "explicit anonymous fallback was not honoured"
chmod 0600 "$TOKEN_FILE"

# A symlinked token file is refused even when its target is private.
mv "$TOKEN_FILE" "${TEST_DIR}/real-token"
ln -s "${TEST_DIR}/real-token" "$TOKEN_FILE"
expect_refused token_file_symlink "symlinked token file" \
    bash -c 'unset GITHUB_TOKEN; source "$1"' _ "$AUTH_HELPER"
rm -f "$TOKEN_FILE"
mv "${TEST_DIR}/real-token" "$TOKEN_FILE"

# A foreign owner is refused (stat is mocked so this runs unprivileged too).
mkdir -p "${TEST_DIR}/fakebin"
cat > "${TEST_DIR}/fakebin/stat" <<'FAKE_STAT'
#!/usr/bin/env bash
if [[ "$*" == *"%u"* && "$*" == *"debup/token"* && "${FAKE_OWNER_MISMATCH:-0}" == "1" ]]; then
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
expect_refused token_file_owner "foreign-owned token file" \
    bash -c 'unset GITHUB_TOKEN; source "$1"' _ "$AUTH_HELPER"
PATH="$old_path"
hash -r
unset FAKE_OWNER_MISMATCH

# The token never reaches curl's argv, including through the API cache path,
# and never appears in an xtrace even when the caller enables it.
cat > "${TEST_DIR}/fakebin/curl" <<'FAKE_CURL'
#!/usr/bin/env bash
set -u
printf '%s\n' "$@" >> "${CURL_ARGS_LOG:?}"
output=""
write_format=""
headers=""
while (($#)); do
    case "$1" in
        -o) output="$2"; shift 2 ;;
        -w) write_format="$2"; shift 2 ;;
        -D) headers="$2"; shift 2 ;;
        *) shift ;;
    esac
done
if [[ -n "${CURL_CONFIG_LOG:-}" ]]; then
    cat > "$CURL_CONFIG_LOG"
fi
[[ -z "$headers" ]] || printf 'HTTP/2 200\nx-ratelimit-limit: 5000\nx-ratelimit-remaining: 4999\n\n' > "$headers"
[[ -z "$output" || "$output" == "/dev/null" ]] || printf '%s' '{"ok":true}' > "$output"
[[ -z "$write_format" ]] || printf '200'
FAKE_CURL
chmod 0755 "${TEST_DIR}/fakebin/curl"
old_path="$PATH"
PATH="${TEST_DIR}/fakebin:$PATH"
hash -r
CURL_ARGS_LOG="${TEST_DIR}/curl-args.log"
CURL_CONFIG_LOG="${TEST_DIR}/curl-config.log"
export CURL_ARGS_LOG CURL_CONFIG_LOG
: > "$CURL_ARGS_LOG"
GITHUB_TOKEN="SECRET_TOKEN_VALUE" \
    bash -c 'set -x; source "$1"; debup_curl -sS "https://api.github.com/rate_limit"' _ "$AUTH_HELPER" \
    >"${TEST_DIR}/curl-out" 2>"${TEST_DIR}/curl-trace"
if grep -Fq 'SECRET_TOKEN_VALUE' "$CURL_ARGS_LOG" "${TEST_DIR}/curl-trace"; then
    fail "token appeared in curl argv or in an xtrace"
fi
grep -Fq 'Authorization: Bearer SECRET_TOKEN_VALUE' "$CURL_CONFIG_LOG" ||
    fail "authorization header was not passed through the stdin config"

# The cache path goes through the same debup_curl wrapper.
( 
    export GITHUB_TOKEN="SECRET_TOKEN_VALUE"
    source "$AUTH_HELPER"
    source "${ROOT_DIR}/debup-pkg/usr/local/share/debup/api_cache.sh"
    CACHE_API_DIR="${TEST_DIR}/cache"
    TEMP_DIR="${TEST_DIR}/tmp"
    DRY_RUN=false
    mkdir -p "$TEMP_DIR"
    : > "$CURL_ARGS_LOG"
    fetch_github_api "repos/example/project/releases/latest" 30 >/dev/null
)
if grep -Fq 'SECRET_TOKEN_VALUE' "$CURL_ARGS_LOG"; then
    fail "token appeared in the API cache curl argv"
fi
PATH="$old_path"
hash -r

# Redirects do not forward the Authorization header to another host. Real
# curl and real HTTP servers are used: the behaviour is verified, not assumed.
if ! command -v python3 >/dev/null 2>&1; then
    printf 'FAIL: python3 is required to verify curl redirect behaviour\n' >&2
    exit 1
fi
REDIRECT_DIR="${TEST_DIR}/redirect"
mkdir -p "$REDIRECT_DIR"
cat > "${REDIRECT_DIR}/server.py" <<'PY'
import http.server, json, pathlib, sys, threading, time

out = pathlib.Path(sys.argv[1])
state = {}

class A(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        (out / "a.headers").write_text(json.dumps(dict(self.headers)))
        self.send_response(302)
        self.send_header("Location", f"http://localhost:{state['b']}/target")
        self.end_headers()
    def log_message(self, *args):
        pass

class B(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        (out / "b.headers").write_text(json.dumps(dict(self.headers)))
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(b'{"ok":true}')
    def log_message(self, *args):
        pass

a = http.server.HTTPServer(("127.0.0.1", 0), A)
b = http.server.HTTPServer(("localhost", 0), B)
state["b"] = b.server_port
threading.Thread(target=a.serve_forever, daemon=True).start()
threading.Thread(target=b.serve_forever, daemon=True).start()
(out / "ports").write_text(f"{a.server_port} {b.server_port}\n")
time.sleep(30)
PY
python3 "${REDIRECT_DIR}/server.py" "$REDIRECT_DIR" &
redirect_pid=$!
for _ in $(seq 1 100); do
    [[ -s "${REDIRECT_DIR}/ports" ]] && break
    sleep 0.05
done
[[ -s "${REDIRECT_DIR}/ports" ]] || fail "redirect test server did not start"
IFS=' ' read -r redirect_a redirect_b < "${REDIRECT_DIR}/ports"
redirect_ok=false
for _ in $(seq 1 50); do
    if ( export GITHUB_TOKEN="REDIRECT_SECRET"; source "$AUTH_HELPER"; debup_curl -sSL "http://127.0.0.1:${redirect_a}/start" >/dev/null ); then
        redirect_ok=true
        break
    fi
    sleep 0.05
done
[[ "$redirect_ok" == "true" ]] || fail "redirect request never succeeded"
for _ in $(seq 1 100); do
    [[ -s "${REDIRECT_DIR}/b.headers" ]] && break
    sleep 0.05
done
kill "$redirect_pid" 2>/dev/null || true
wait "$redirect_pid" 2>/dev/null || true
grep -qi 'authorization' "${REDIRECT_DIR}/a.headers" || fail "authorization header was not sent to the initial host"
if grep -qi 'authorization' "${REDIRECT_DIR}/b.headers"; then
    fail "authorization header leaked across the cross-host redirect"
fi

# No authenticated call bypasses the wrapper or rebuilds an argv header.
if grep -Fq 'AUTH_HEADER' "$DBP_FILE" "${ROOT_DIR}/debup-pkg/usr/local/share/debup/api_cache.sh"; then
    fail "an authenticated call still builds an Authorization argv header"
fi
grep -Fq 'rate_headers=$(debup_curl' "$DBP_FILE" || fail "rate-limit curl is not wrapped"
grep -Fq 'debup_curl "${curl_args[@]}"' "${ROOT_DIR}/debup-pkg/usr/local/share/debup/api_cache.sh" ||
    fail "API cache curl is not wrapped"

printf 'PASS: token sources are permission-checked, the token never reaches argv or xtrace, and cross-host redirects drop authorization\n'
