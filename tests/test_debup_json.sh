#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT
CONTRACT_DIR="${TEST_DIR}/contract"
mkdir -p "$CONTRACT_DIR"
: > "${CONTRACT_DIR}/envelopes.ndjson"
mkdir -p "$TEST_DIR/fakebin" "$TEST_DIR/home" "$TEST_DIR/tree/usr/local/bin" "$TEST_DIR/etc/debup"

# Run the production dbp from a copied tree with the configuration dir
# redirected, exactly like test_cli_arguments.sh does.
cp -a "${ROOT_DIR}/debup-pkg/usr/local/share" "$TEST_DIR/tree/usr/local/"
sed "s|/etc/debup|$TEST_DIR/etc/debup|g" "${ROOT_DIR}/debup-pkg/usr/local/bin/dbp" > "$TEST_DIR/tree/usr/local/bin/dbp"
chmod 0755 "$TEST_DIR/tree/usr/local/bin/dbp"
DBP_COPY="$TEST_DIR/tree/usr/local/bin/dbp"
printf 'debup|Ruraam/debup|arm64\ntermscp|veeso/termscp|arm64\n' > "$TEST_DIR/etc/debup/sources.list"
: > "$TEST_DIR/etc/debup/.keep"

make_fixture_deb() {
    local name="$1" version="$2"
    local src="$TEST_DIR/fixsrc-$name"
    mkdir -p "$src/DEBIAN" "$src/usr/share/doc/$name"
    chmod 0755 "$src/DEBIAN"
    cat > "$src/DEBIAN/control" <<EOF
Package: $name
Version: $version
Architecture: all
Maintainer: Fixture <test@example.invalid>
Description: fixture package $name
EOF
    chmod 0644 "$src/DEBIAN/control"
    printf '#!/bin/sh\necho fixture-%s\n' "$name" > "$src/DEBIAN/postinst"
    chmod 0755 "$src/DEBIAN/postinst"
    printf 'data\n' > "$src/usr/share/doc/$name/data.txt"
    dpkg-deb --build "$src" "$TEST_DIR/$name.deb" >/dev/null
}
make_fixture_deb fastfetch 2.72.0
make_fixture_deb termscp 1.2.4-1
make_fixture_deb variant-x11 3.0.0
make_fixture_deb variant-wayland 3.0.0
termscp_sha="$(sha256sum "$TEST_DIR/termscp.deb" | awk '{print $1}')"
{
    printf '%s  %s\n' "$termscp_sha" 'termscp_1.2.4-1_arm64.deb'
    printf '%s  %s\n' "$termscp_sha" 'termscp_1.2.4-1_amd64.deb'
    printf '%s  %s\n' "$termscp_sha" 'termscp_1.2.4-1_armhf.deb'
} > "$TEST_DIR/termscp-checksums.txt"

# Report root for the effective-UID check so ELEVATE stays empty and the
# fake apt-get/dpkg-query in PATH are the ones that run (sudo would reset
# PATH via secure_path). All file operations stay inside TEST_DIR through
# the copied tree's redirected paths and the history/plan env overrides.
cat > "$TEST_DIR/fakebin/id" <<'FAKE'
#!/usr/bin/env bash
if [[ "$*" == "-ru" ]]; then
    printf '0\n'
else
    exec /usr/bin/id "$@"
fi
FAKE

cat > "$TEST_DIR/fakebin/sudo" <<'FAKE'
#!/usr/bin/env bash
exec "$@"
FAKE

cat > "$TEST_DIR/fakebin/dpkg" <<'FAKE'
#!/usr/bin/env bash
if [[ "${1:-}" == "--audit" ]]; then
    if [[ -n "${FAKE_DPKG_AUDIT_FAIL:-}" ]]; then
        printf '%s\n' 'The following packages are in a bad state:'
    fi
    exit "${FAKE_DPKG_AUDIT_RC:-0}"
fi
exec /usr/bin/dpkg "$@"
FAKE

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
                fastfetch) printf '%s\n' 'fastfetch:' '  Installed: 9.9.9' '  Candidate: 9.9.9' '  Version table:' ' *** 9.9.9 100' '        100 /var/lib/dpkg/status' '     2.40.4+dfsg-1 500' '        500 https://deb.debian.org/debian trixie/main arm64 Packages' ;;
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
        bash) printf '5.2.37-2+b10\n' ;;
        apt) printf '2.0.0\n' ;;
        fastfetch) printf '2.40.4+dfsg-1\n' ;;
        termscp) printf '1.2.3-1\n' ;;
        debup) printf '4.2.3\n' ;;
        *) return 1 ;;
    esac
}
state_version() {
    local name="$1" overridden=""
    if [[ -n "${FAKE_DPKG_REMOVED:-}" ]] && grep -qxF -- "$name" "$FAKE_DPKG_REMOVED" 2>/dev/null; then
        return 1
    fi
    if [[ -n "${FAKE_DPKG_VERSIONS:-}" ]]; then
        overridden="$(awk -F= -v n="$name" '$1 == n { print $2; exit }' "$FAKE_DPKG_VERSIONS" 2>/dev/null)"
        if [[ -n "$overridden" ]]; then
            printf '%s\n' "$overridden"
            return 0
        fi
    fi
    version_of "$name"
}
status=0
for name in "${names[@]}"; do
    if [[ "$format" == *'${Package}'* ]]; then
        if ver="$(state_version "$name")"; then
            printf '%s\t%s\n' "$name" "$ver"
        else
            status=1
        fi
    else
        if ver="$(state_version "$name")"; then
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
set -u
printf 'apt-get %s\n' "$*" >> "${APT_MARKER:-/dev/null}"
simulate=false
for a in "$@"; do
    case "$a" in
        --simulate|-s) simulate=true ;;
    esac
done
marker_dir="$(dirname "${APT_MARKER:-/tmp/apt-marker}")"
if [[ "$simulate" == "true" ]]; then
    if [[ " $* " == *" purge "* ]]; then
        printf '%s\n' 'The following packages will be REMOVED:'
        for p in ${FAKE_APT_PURGE_REMOVALS:-termscp libdep}; do
            printf '  %s\n' "$p"
            printf 'Remv %s [1.0]\nPurg %s [1.0]\n' "$p" "$p"
        done
    elif [[ " $* " == *" dist-upgrade "* ]]; then
        if [[ -e "$marker_dir/simulate-v2" ]]; then
            printf '%s\n' 'Inst bash (9.9.9 Debian:stable [amd64])'
        else
            printf '%s\n' 'Inst bash (5.2.37-2+b10 Debian:stable [amd64])'
        fi
    else
        if [[ -e "$marker_dir/simulate-v2" ]]; then
            printf '%s\n' 'Inst fixture (9.9.9 Debian:stable [all])'
        else
            printf '%s\n' 'Inst fixture (2.72.0 Debian:stable [all])'
        fi
    fi
    [[ "${FAKE_APT_SIMULATE_FAIL:-}" != "1" ]] || exit 1
    exit 0
fi
if [[ " $* " == *" purge "* ]]; then
    target=""
    for a in "$@"; do
        case "$a" in
            -*) ;;
            *) target="$a" ;;
        esac
    done
    purged="$target"
    if [[ " $* " == *" --auto-remove "* ]]; then
        purged="$purged ${FAKE_APT_PURGE_REMOVALS:-termscp libdep}"
    fi
    for p in $purged; do
        printf '%s\n' "$p" >> "${APT_PURGED_LOG:-/dev/null}"
        [[ -z "${FAKE_DPKG_REMOVED:-}" ]] || printf '%s\n' "$p" >> "$FAKE_DPKG_REMOVED"
        if [[ -n "${FAKE_DPKG_VERSIONS:-}" ]]; then
            sed -i "/^${p}=/d" "$FAKE_DPKG_VERSIONS"
        fi
    done
fi
if [[ " $* " == *" install "* ]]; then
    for a in "$@"; do
        case "$a" in
            -*|install) ;;
            *.deb)
                if [[ -f "$a" ]]; then
                    pkg="$(/usr/bin/dpkg-deb -f "$a" Package 2>/dev/null)"
                    ver="$(/usr/bin/dpkg-deb -f "$a" Version 2>/dev/null)"
                    if [[ -n "$pkg" ]]; then
                        [[ -z "${FAKE_DPKG_VERSIONS:-}" || -z "$ver" ]] || printf '%s=%s\n' "$pkg" "$ver" >> "$FAKE_DPKG_VERSIONS"
                        if [[ -n "${FAKE_DPKG_REMOVED:-}" ]]; then
                            grep -vxF -- "$pkg" "$FAKE_DPKG_REMOVED" > "$FAKE_DPKG_REMOVED.tmp" 2>/dev/null || true
                            mv -f -- "$FAKE_DPKG_REMOVED.tmp" "$FAKE_DPKG_REMOVED"
                        fi
                    fi
                fi
                ;;
            *)
                if [[ -n "${FAKE_DPKG_REMOVED:-}" ]]; then
                    grep -vxF -- "$a" "$FAKE_DPKG_REMOVED" > "$FAKE_DPKG_REMOVED.tmp" 2>/dev/null || true
                    mv -f -- "$FAKE_DPKG_REMOVED.tmp" "$FAKE_DPKG_REMOVED"
                fi
                ;;
        esac
    done
fi
if [[ " $* " == *" autoremove "* ]]; then
    [[ -z "${FAKE_APT_ORPHAN_MARKER:-}" ]] || rm -f -- "$FAKE_APT_ORPHAN_MARKER"
fi
[[ "${FAKE_APT_FAIL:-}" != "1" ]] || exit 1
exit 0
FAKE

cat > "$TEST_DIR/fakebin/apt-mark" <<'FAKE'
#!/usr/bin/env bash
if [[ "${1:-}" == "showhold" ]]; then
    for p in ${FAKE_HELD_PACKAGES:-lockedpkg}; do
        printf '%s\n' "$p"
    done
elif [[ "${FAKE_APTMARK_FAIL:-}" == "1" ]]; then
    exit 1
fi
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
        if [[ "${FAKE_RATE_LIMIT_FAIL:-}" == "1" ]]; then
            exit 1
        fi
        printf '%s\n' 'HTTP/2 200' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 4999' 'x-ratelimit-reset: 1797374622' ''
        ;;
    *api.github.com/search/repositories*)
        emit '{"total_count":3,"items":[{"full_name":"fastfetch-cli/fastfetch","fork":false,"stargazers_count":100,"description":"Fastfetch upstream description"},{"full_name":"someone/fastfetch-fork","fork":true,"stargazers_count":5,"description":"A fork"},{"full_name":"veeso/termscp","fork":false,"stargazers_count":50,"description":"terminal file transfer"}]}' 200
        ;;
    *api.github.com/repos/fastfetch-cli/fastfetch/releases/latest*)
        if [[ "${FAKE_BAD_TAG:-}" == "1" ]]; then
            emit '{"id":111,"tag_name":"!!","assets":[]}' 200
        else
            emit '{"id":111,"tag_name":"2.72.0","assets":[{"name":"fastfetch-linux-aarch64-polyfilled.deb","size":1556270,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-aarch64-polyfilled.deb"},{"name":"fastfetch-linux-x86_64-polyfilled.deb","size":1600000,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-x86_64-polyfilled.deb"},{"name":"fastfetch-linux-armhf-polyfilled.deb","size":1500000,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-armhf-polyfilled.deb"},{"name":"fastfetch-linux-i686-polyfilled.deb","size":1400000,"browser_download_url":"https://github.com/fastfetch-cli/fastfetch/releases/download/2.72.0/fastfetch-linux-i686-polyfilled.deb"}]}' 200
        fi
        ;;
    *api.github.com/repos/veeso/termscp/releases/latest*)
        if [[ "${FAKE_403_REPO:-}" == "veeso/termscp" ]]; then
            emit '{"message":"API rate limit exceeded"}' 403
        else
            emit '{"id":222,"tag_name":"v1.2.4","assets":[{"name":"termscp_1.2.4-1_arm64.deb","size":777,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_arm64.deb"},{"name":"termscp_1.2.4-1_arm64.deb.sha256","size":90,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_arm64.deb.sha256"},{"name":"termscp_1.2.4-1_amd64.deb","size":778,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_amd64.deb"},{"name":"termscp_1.2.4-1_amd64.deb.sha256","size":90,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_amd64.deb.sha256"},{"name":"termscp_1.2.4-1_armhf.deb","size":779,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_armhf.deb"},{"name":"termscp_1.2.4-1_armhf.deb.sha256","size":90,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.4/termscp_1.2.4-1_armhf.deb.sha256"}]}' 200
        fi
        ;;
    *api.github.com/repos/veeso/termscp/releases/tags/v1.2.3-1*)
        emit '{"id":221,"tag_name":"v1.2.3-1","assets":[{"name":"termscp_1.2.3-1_arm64.deb","size":776,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.3-1/termscp_1.2.3-1_arm64.deb"},{"name":"termscp_1.2.3-1_amd64.deb","size":777,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.3-1/termscp_1.2.3-1_amd64.deb"},{"name":"termscp_1.2.3-1_armhf.deb","size":778,"browser_download_url":"https://github.com/veeso/termscp/releases/download/v1.2.3-1/termscp_1.2.3-1_armhf.deb"}]}' 200
        ;;
    *api.github.com/repos/Ruraam/debup/releases/latest*)
        emit '{"id":333,"tag_name":"v4.2.3","assets":[{"name":"debup_4.2.3_all.deb","size":39820,"browser_download_url":"https://github.com/Ruraam/debup/releases/download/v4.2.3/debup_4.2.3_all.deb"}]}' 200
        ;;
    *api.github.com/repos/acme/identity-fixture/releases/latest*)
        emit '{"id":555,"tag_name":"v2.72.0","assets":[{"name":"identity-fixture_2.72.0_all.deb","size":123,"browser_download_url":"https://github.com/acme/identity-fixture/releases/download/v2.72.0/identity-fixture_2.72.0_all.deb"}]}' 200
        ;;
    *github.com/acme/identity-fixture/releases/download/*.deb)
        [[ -z "$output" || "$output" == "/dev/null" ]] || cp "$FIXTURE_FASTFETCH" "$output"
        [[ -z "$write_format" ]] || printf '200'
        ;;
    *api.github.com/repos/acme/variant-fixture/releases/latest*)
        emit '{"id":666,"tag_name":"v3.0.0","assets":[{"name":"variant-fixture-x11_3.0.0_all.deb","size":10,"browser_download_url":"https://github.com/acme/variant-fixture/releases/download/v3.0.0/variant-fixture-x11_3.0.0_all.deb"},{"name":"variant-fixture-wayland_3.0.0_all.deb","size":11,"browser_download_url":"https://github.com/acme/variant-fixture/releases/download/v3.0.0/variant-fixture-wayland_3.0.0_all.deb"}]}' 200
        ;;
    *api.github.com/repos/acme/indistinct-fixture/releases/latest*)
        emit '{"id":777,"tag_name":"v1.0.0","assets":[{"name":"indistinct-1_all.deb","size":12,"browser_download_url":"https://github.com/acme/indistinct-fixture/releases/download/v1.0.0/indistinct-1_all.deb"},{"name":"indistinct-2_all.deb","size":13,"browser_download_url":"https://github.com/acme/indistinct-fixture/releases/download/v1.0.0/indistinct-2_all.deb"}]}' 200
        ;;
    *github.com/acme/variant-fixture/releases/download/*x11*.deb)
        [[ -z "$output" || "$output" == "/dev/null" ]] || cp "$FIXTURE_VARIANT_X11" "$output"
        [[ -z "$write_format" ]] || printf '200'
        ;;
    *github.com/acme/variant-fixture/releases/download/*wayland*.deb)
        [[ -z "$output" || "$output" == "/dev/null" ]] || cp "$FIXTURE_VARIANT_WAYLAND" "$output"
        [[ -z "$write_format" ]] || printf '200'
        ;;
    *api.github.com/repos/fastfetch-cli/fastfetch)
        emit '{"full_name":"fastfetch-cli/fastfetch","description":"A maintained tool","stargazers_count":25650,"license":{"spdx_id":"MIT"}}' 200
        ;;
    *api.github.com/repos/someone/fastfetch-fork/releases/latest*)
        emit '{"id":444,"tag_name":"v9.9.9","assets":[{"name":"fastfetch_9.9.9_arm64.deb","size":1,"browser_download_url":"https://github.com/someone/fastfetch-fork/releases/download/v9.9.9/fastfetch_9.9.9_arm64.deb"}]}' 200
        ;;
    *github.com/fastfetch-cli/fastfetch/releases/download/*.deb)
        [[ -z "$output" || "$output" == "/dev/null" ]] || cp "$FIXTURE_FASTFETCH" "$output"
        [[ -z "$write_format" ]] || printf '200'
        ;;
    *github.com/veeso/termscp/releases/download/*.deb.sha256)
        [[ -z "$output" || "$output" == "/dev/null" ]] || cp "$FIXTURE_CHECKSUMS" "$output"
        [[ -z "$write_format" ]] || printf '200'
        ;;
    *github.com/veeso/termscp/releases/download/*.deb)
        [[ -z "$output" || "$output" == "/dev/null" ]] || cp "$FIXTURE_TERMSCP" "$output"
        [[ -z "$write_format" ]] || printf '200'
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
# The plan-directory override is only honoured in explicit test mode.
DEBUP_TEST_MODE=1
DEBUP_LOCK_FILE="$TEST_DIR/debup.lock"
FAKE_DPKG_REMOVED="$TEST_DIR/dpkg-removed"
FAKE_DPKG_VERSIONS="$TEST_DIR/dpkg-versions"
: > "$FAKE_DPKG_REMOVED"
: > "$FAKE_DPKG_VERSIONS"
reset_dpkg_state() { : > "$FAKE_DPKG_REMOVED"; : > "$FAKE_DPKG_VERSIONS"; }

reset_cache() {
    rm -rf -- "$TEST_DIR/home/.cache"
    : > "$CURL_LOG"
}

run_cli() {
    local stdin_file="$1"
    shift
    reset_cache
    set +e
    env -i PATH="${TEST_PATH_OVERRIDE:-$TEST_DIR/fakebin:/usr/bin:/bin}" HOME="$TEST_DIR/home" CURL_LOG="$CURL_LOG" \
        LANG="${LANG:-}" LC_ALL="${LC_ALL:-}" \
        APT_MARKER="$TEST_DIR/apt.log" \
        FIXTURE_FASTFETCH="$TEST_DIR/fastfetch.deb" FIXTURE_TERMSCP="$TEST_DIR/termscp.deb" FIXTURE_CHECKSUMS="$TEST_DIR/termscp-checksums.txt" \
        FIXTURE_VARIANT_X11="$TEST_DIR/variant-x11.deb" FIXTURE_VARIANT_WAYLAND="$TEST_DIR/variant-wayland.deb" \
        DEBUP_HISTORY_FILE="${HISTORY_OVERRIDE:-$TEST_DIR/history.jsonl}" DEBUP_PLAN_DIR="$TEST_DIR/plans" FAKE_DPKG_AUDIT_FAIL="${FAKE_DPKG_AUDIT_FAIL:-}" FAKE_DPKG_AUDIT_RC="${FAKE_DPKG_AUDIT_RC:-}" FAKE_RATE_LIMIT_FAIL="${FAKE_RATE_LIMIT_FAIL:-}" \
        FAKE_403_REPO="${FAKE_403_REPO:-}" GITHUB_TOKEN="${GITHUB_TOKEN:-}" \
        FAKE_APT_PURGE_REMOVALS="${FAKE_APT_PURGE_REMOVALS:-}" APT_PURGED_LOG="${APT_PURGED_LOG:-}" \
        FAKE_APT_ORPHAN_MARKER="${FAKE_APT_ORPHAN_MARKER:-}" FAKE_APT_SIMULATE_FAIL="${FAKE_APT_SIMULATE_FAIL:-}" \
        FAKE_APT_FAIL="${FAKE_APT_FAIL:-}" ROOTFS="${ROOTFS:-}" DEBUP_TEST_MODE="${DEBUP_TEST_MODE:-}" \
        FAKE_HELD_PACKAGES="${FAKE_HELD_PACKAGES:-}" FAKE_BAD_TAG="${FAKE_BAD_TAG:-}" \
        DEBUP_LOCK_FILE="${DEBUP_LOCK_FILE:-}" DEBUP_LOCK_TIMEOUT="${DEBUP_LOCK_TIMEOUT:-}" \
        HOSTILE_MARKER="${HOSTILE_MARKER:-}" FAKE_APTMARK_FAIL="${FAKE_APTMARK_FAIL:-}" \
        FAKE_DPKG_REMOVED="${FAKE_DPKG_REMOVED:-}" FAKE_DPKG_VERSIONS="${FAKE_DPKG_VERSIONS:-}" \
        bash "$DBP_COPY" "$@" > "$OUT_FILE" 2> "$ERR_FILE" < "$stdin_file"
    CLI_RC=$?
    set -e
}

run_json() {
    run_cli /dev/null "$@"
    JSON_RC=$CLI_RC
    if [[ -s "$OUT_FILE" ]]; then
        tail -n 1 "$OUT_FILE" | jq -c . >> "${CONTRACT_DIR}/envelopes.ndjson" 2>/dev/null || true
    fi
}

run_text() {
    local stdin_file="$1"
    shift
    run_cli "$stdin_file" "$@"
    TEXT_RC=$CLI_RC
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

assert_json_contract() {
    local contract="${ROOT_DIR}/docs/json-contract.json"
    local captures="${CONTRACT_DIR}/envelopes.ndjson"
    [[ -r "$contract" ]] || fail "JSON contract is missing"
    [[ -s "$captures" ]] || fail "no JSON envelope was captured"

    local actual_groups="" expected_groups=""
    actual_groups="$(jq -s -c '
        map(. + {contract_command: (if .error == "json_not_supported" then "unsupported" else .command end)})
        | group_by(.contract_command)
        | map({command: .[0].contract_command, fields: (map(keys[] | select(. != "contract_command")) | unique)})
        | sort_by(.command)
    ' "$captures")"
    expected_groups="$(jq -c '[.envelopes | to_entries[] | {command: .key, fields: (.value.fields | sort)}] | sort_by(.command)' "$contract")"
    [[ "$actual_groups" == "$expected_groups" ]] || {
        printf 'actual:   %s\n' "$actual_groups" >&2
        printf 'expected: %s\n' "$expected_groups" >&2
        fail "JSON envelope fields differ from the documented contract"
    }

    local path="" fields="" actual_fields="" expected_fields=""
    while IFS=$'\t' read -r path fields; do
        [[ -n "$path" ]] || continue
        actual_fields="$(jq -r "try (${path}) catch empty | objects | keys_unsorted[]" "$captures" | sort -u | paste -sd, -)"
        expected_fields="$(printf '%s' "$fields" | tr ',' '\n' | sort -u | paste -sd, -)"
        [[ "$actual_fields" == "$expected_fields" ]] || {
            printf 'path:     %s\nactual:   %s\nexpected: %s\n' "$path" "$actual_fields" "$expected_fields" >&2
            fail "nested JSON fields differ from the documented contract"
        }
    done < <(jq -r '.nested | to_entries[] | [.key, (.value | join(","))] | @tsv' "$contract")
}

count_lines() {
    if [[ -f "$1" ]]; then
        wc -l < "$1" | tr -d ' '
    else
        printf '0\n'
    fi
}

count_purges() {
    awk 'index($0, "purge -y --auto-remove") && !index($0, "--simulate") { n++ } END { print n + 0 }' "$1"
}

# --- search: multisource, fork skipped, states, no ANSI -------------------
GITHUB_TOKEN=""
run_json --json search fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "search exit code $JSON_RC"
jq_assert '.schema == 1 and .command == "search" and .complete == true' "search envelope"
jq_assert '.results[] | select(.source == "apt" and .name == "fastfetch") | .version_installed == "2.40.4+dfsg-1" and .version_available == "2.40.4+dfsg-1" and .state == "installed" and (.actions | index("remove")) != null' "apt fastfetch entry (repo candidate excludes dpkg status version)"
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
# Cross-engine format fixture: this is the canonical two-field line emitted
# by the corrected ZYQ writer, consumed here by the Bash implementation.
cp "$ROOT_DIR/tests/fixtures/sources-list-f1-zyq-output.txt" "$TEST_DIR/etc/debup/sources.list"
run_json --json list
[[ "$JSON_RC" -eq 0 ]] || fail "canonical ZYQ-format fixture list exit code"
jq_assert '.packages | length == 2' "canonical ZYQ-format fixture is readable by Bash"
# Legacy three-field rows remain readable by Bash; the architecture suffix is
# ignored for repository lookup and reported as a non-blocking doctor warning.
printf 'debup|Ruraam/debup|arm64\ntermscp|veeso/termscp|arm64\n' > "$TEST_DIR/etc/debup/sources.list"
run_json --json list
[[ "$JSON_RC" -eq 0 ]] || fail "list exit code"
jq_assert '.packages | length == 2' "list length"
jq_assert '.packages[] | select(.package == "termscp") | .state == "update_available" and .latest_version == "1.2.4"' "list termscp state"
jq_assert '.packages[] | select(.package == "debup") | .state == "up_to_date"' "list debup state"
jq_assert '.packages[] | select(.package == "termscp") | .repo == "veeso/termscp"' "legacy source repo must not contain architecture suffix"

# Malformed non-comment rows must be visible in text and make JSON list incomplete.
printf 'not-a-valid-source-row\n' > "$TEST_DIR/etc/debup/sources.list"
run_text /dev/null list
grep -q 'invalid source entry' "$OUT_FILE" || fail "text list hid a malformed source entry"
run_json --json list
[[ "$JSON_RC" -eq 1 ]] || fail "JSON list did not fail closed on a malformed source entry"
jq_assert '.complete == false and any(.errors[]; .source == "sources")' "JSON list reports malformed source entries"
printf 'debup|Ruraam/debup|arm64\ntermscp|veeso/termscp|arm64\n' > "$TEST_DIR/etc/debup/sources.list"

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
jq_assert '.checks[] | select(.name == "sources_list") | .status == "warn" and .code == "sources_legacy_arch" and (.detail | contains("2 legacy architecture suffix(es)"))' "doctor accepts legacy architecture suffixes without failing"
jq_assert '.checks[] | select(.name == "github_api") | .detail | contains("4999")' "doctor quota detail"
jq_assert '.checks[] | select(.name == "history") | .detail | contains("apt_purge_failed")' "doctor history failure detail"

# --- unsupported command ------------------------------------------------------------
run_json --json token foo
[[ "$JSON_RC" -eq 2 ]] || fail "unsupported exit code $JSON_RC"
jq_assert '.error == "json_not_supported" and .command == "token"' "unsupported envelope"

# --- invalid package/repository targets are refused before any external call ---
apt_before="$(count_lines "$TEST_DIR/apt.log")"
curl_before="$(count_lines "$CURL_LOG")"
for bad_target in 'foo=1.0' 'foo+' 'foo-' 'lib.*' '/tmp/evil.deb'; do
    run_json --json install "$bad_target"
    [[ "$JSON_RC" -eq 1 ]] || fail "invalid install target $bad_target exit code $JSON_RC"
    jq_assert '.errors[0].code == "invalid_target"' "invalid install target envelope ($bad_target)"
done
run_json --json install 'apt:foo:arm64'
[[ "$JSON_RC" -eq 1 ]] || fail "apt: invalid target exit code $JSON_RC"
jq_assert '.errors[0].code == "invalid_target"' "apt: invalid target envelope"
for bad_repo in '../evil' 'owner/../evil' 'owner/repo/extra' $'owner/repo\x01'; do
    run_json --json info "$bad_repo"
    [[ "$JSON_RC" -eq 2 ]] || fail "invalid info repository $bad_repo exit code $JSON_RC"
    jq_assert '.errors[0].code == "invalid_target"' "invalid info repository envelope ($bad_repo)"
    run_json --json inspect "$bad_repo"
    [[ "$JSON_RC" -eq 2 ]] || fail "invalid inspect repository $bad_repo exit code $JSON_RC"
    jq_assert '.errors[0].code == "invalid_target"' "invalid inspect repository envelope ($bad_repo)"
done
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "invalid JSON target reached APT"
[[ "$(count_lines "$CURL_LOG")" == "$curl_before" ]] || fail "invalid JSON repository reached the network"

# --- protected set: fail closed, test-only ROOTFS, stanza reset, denylist --------
mkdir -p "$TEST_DIR/rootfs/var/lib/dpkg" "$TEST_DIR/emptyroot/var/lib/dpkg"
fake_status="$TEST_DIR/rootfs/var/lib/dpkg/status"
printf 'Package: termscp\nEssential: yes\n' > "$fake_status"
ROOTFS="$TEST_DIR/rootfs"
DEBUP_TEST_MODE=1
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json remove termscp
[[ "$JSON_RC" -eq 1 ]] || fail "protected fake target exit code $JSON_RC"
jq_assert '.plan == null and .errors[0].code == "protected_package"' "protected fake target envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "protected fake target reached APT"

# ROOTFS is only honoured in explicit test mode. list emits the tracked
# entry even when the repository probe fails, so this needs no mocks.
printf 'Package: termscp\nEssential: yes\n' > "$fake_status"
DEBUP_TEST_MODE=""
run_json --json list
[[ "$JSON_RC" -eq 0 || "$JSON_RC" -eq 1 ]] || fail "list without test mode exit code $JSON_RC"
jq_assert '.packages[] | select(.package == "termscp") | .protected == false' "ROOTFS must be ignored without test mode"
DEBUP_TEST_MODE=1
run_json --json list
[[ "$JSON_RC" -eq 0 || "$JSON_RC" -eq 1 ]] || fail "list in test mode exit code $JSON_RC"
jq_assert '.packages[] | select(.package == "termscp") | .protected == true' "ROOTFS must be honoured in test mode"

# Missing or empty dpkg status is an explicit failure, never an empty set.
ROOTFS="$TEST_DIR/emptyroot"
DEBUP_TEST_MODE=1
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json remove termscp
[[ "$JSON_RC" -eq 1 ]] || fail "missing dpkg status exit code $JSON_RC"
jq_assert '.plan == null and .errors[0].code == "protected_set_unavailable"' "missing dpkg status envelope"
: > "$TEST_DIR/emptyroot/var/lib/dpkg/status"
run_json --json remove termscp
[[ "$JSON_RC" -eq 1 ]] || fail "empty dpkg status exit code $JSON_RC"
jq_assert '.plan == null and .errors[0].code == "protected_set_unavailable"' "empty dpkg status envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "unavailable protected set reached APT"
run_text /dev/null remove --yes termscp
[[ "$TEXT_RC" -ne 0 ]] || fail "text remove accepted an unavailable protected set"
grep -q 'dpkg status' "$ERR_FILE" || fail "text remove did not explain the unavailable protected set"

# A field after a blank line belongs to no earlier stanza.
printf 'Package: termscp\nEssential: no\n\nDescription: orphan field\nEssential: yes\n' > "$fake_status"
ROOTFS="$TEST_DIR/rootfs"
run_json --json remove termscp
[[ "$JSON_RC" -eq 0 ]] || fail "stanza reset exit code $JSON_RC"
jq_assert '.plan.action == "remove"' "stanza reset should not protect termscp"

# Explicit denylist applies to the target and to transitive victims.
ROOTFS=""
DEBUP_TEST_MODE=1
run_json --json remove apt
[[ "$JSON_RC" -eq 1 ]] || fail "denylisted target exit code $JSON_RC"
jq_assert '(.errors[0].code == "protected_package") and (.errors[0].message | contains("apt"))' "denylisted target envelope"
FAKE_APT_PURGE_REMOVALS="termscp systemd"
run_json --json remove termscp
[[ "$JSON_RC" -eq 1 ]] || fail "denylisted victim exit code $JSON_RC"
jq_assert '(.errors[0].code == "protected_package") and (.errors[0].message | contains("systemd"))' "denylisted victim envelope"
FAKE_APT_PURGE_REMOVALS=""

# Search/list never claim protected:false when the set could not be loaded.
ROOTFS="$TEST_DIR/emptyroot"
DEBUP_TEST_MODE=1
run_json --json search fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "search with unavailable protected set exit code $JSON_RC"
jq_assert '([.results[].protected] | length > 0) and ([.results[].protected] | all(. == null))' "search protected must be null"
run_json --json list
[[ "$JSON_RC" -eq 0 ]] || fail "list with unavailable protected set exit code $JSON_RC"
jq_assert '(.packages | length > 0) and ([.packages[].protected] | all(. == null))' "list protected must be null"
ROOTFS=""
DEBUP_TEST_MODE=1

# --- transaction plan/apply: source-switch install ----------------------------------
run_json --json install fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "install plan exit code $JSON_RC"
while IFS= read -r line; do
    jq -e . <<< "$line" >/dev/null 2>&1 || fail "non-JSON line in transaction stdout: $line"
done < "$OUT_FILE"
jq_assert '(.plan.package == "fastfetch") and (.plan.version_to == "2.72.0") and (.plan.version_from == "2.40.4+dfsg-1") and (.plan.source_to == "github")' "install plan fields"
plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
[[ -n "$plan_id" && -f "$TEST_DIR/plans/$plan_id.json" && -f "$TEST_DIR/plans/$plan_id.deb" ]] || fail "plan files were not persisted"
if grep -q -- '--no-remove' "$TEST_DIR/apt.log" 2>/dev/null; then
    fail "planning already applied a transaction"
fi
apt_calls_before="$(count_lines "$TEST_DIR/apt.log")"
history_before="$(count_lines "$TEST_DIR/history.jsonl")"
run_json --json --dry-run install --apply "$plan_id"
[[ "$JSON_RC" -eq 0 ]] || fail "install dry-run apply exit code $JSON_RC"
jq_assert '(.applied == false) and (.dry_run == true) and (.transaction_id == "'"$plan_id"'")' "install dry-run apply envelope"
[[ -f "$TEST_DIR/plans/$plan_id.json" && -f "$TEST_DIR/plans/$plan_id.deb" ]] || fail "dry-run consumed the install plan"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_calls_before" ]] || fail "dry-run install apply ran APT"
[[ "$(count_lines "$TEST_DIR/history.jsonl")" == "$history_before" ]] || fail "dry-run install apply wrote history"
run_json --json install --apply "$plan_id"
[[ "$JSON_RC" -eq 0 ]] || fail "install apply exit code $JSON_RC"
jq_assert '.applied == true and .package == "fastfetch" and .transaction_id == "'"$plan_id"'"' "install apply envelope"
grep -q -- '--no-remove install' "$TEST_DIR/apt.log" || fail "apply did not run the install"
[[ ! -e "$TEST_DIR/plans/$plan_id.json" && ! -e "$TEST_DIR/plans/$plan_id.deb" ]] || fail "applied plan files were not cleaned up"
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.package == "fastfetch" and .success == true and .action == "update"' >/dev/null || fail "history entry for applied install missing"

# --- catalog identity is the installed identity ------------------------------
# An entry without an explicit identity installs as its catalog name.
reset_dpkg_state
run_json --json install fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "catalog default identity plan exit code $JSON_RC"
jq_assert '.plan.expected_package == "fastfetch"' "catalog default identity was not resolved"
default_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json plan --cancel "$default_plan_id"

# The .deb declares another Package: than the catalog entry: both interfaces
# refuse before any APT simulation and no plan is created.
printf 'identity-catalog|github|acme/identity-fixture|expected-identity\n' >> "$TEST_DIR/tree/usr/local/share/debup/curated_db.txt"
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json install acme/identity-fixture
[[ "$JSON_RC" -eq 1 ]] || fail "identity mismatch JSON exit code $JSON_RC"
jq_assert '(.plan == null) and (.errors[0].code == "package_identity_mismatch") and (.errors[0].message | contains("expected-identity") and contains("fastfetch") and contains("identity-catalog|github|acme/identity-fixture|fastfetch"))' "identity mismatch JSON envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "identity mismatch reached APT"
run_text /dev/null install acme/identity-fixture -y
[[ "$TEXT_RC" -eq 1 ]] || fail "identity mismatch text exit code $TEXT_RC"
grep -q 'package_identity_mismatch' "$ERR_FILE" || fail "identity mismatch text refusal was not named"
grep -q 'expected-identity' "$ERR_FILE" || fail "identity mismatch text refusal did not name the expected identity"
grep -q 'identity-catalog|github|acme/identity-fixture|fastfetch' "$ERR_FILE" || fail "identity mismatch text refusal did not indicate the mapping to add"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "identity mismatch text reached APT"

# A staged plan whose expected identity no longer matches its .deb is refused
# at apply time, before APT, and the plan is kept for inspection.
sed -i 's#^identity-catalog|github|acme/identity-fixture|expected-identity$#identity-catalog|github|acme/identity-fixture|fastfetch#' "$TEST_DIR/tree/usr/local/share/debup/curated_db.txt"
run_json --json install acme/identity-fixture
[[ "$JSON_RC" -eq 0 ]] || fail "identity apply plan exit code $JSON_RC"
identity_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
jq '.transaction_id = $id | .expected_package = "other-identity"' --arg id "$identity_plan_id" \
    "$TEST_DIR/plans/$identity_plan_id.json" > "$TEST_DIR/plans/$identity_plan_id.tmp" || fail "could not forge identity plan"
chmod 600 "$TEST_DIR/plans/$identity_plan_id.tmp"
mv -f -- "$TEST_DIR/plans/$identity_plan_id.tmp" "$TEST_DIR/plans/$identity_plan_id.json"
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json install --apply "$identity_plan_id"
[[ "$JSON_RC" -eq 1 ]] || fail "identity mismatch apply exit code $JSON_RC"
jq_assert '.errors[0].code == "package_identity_mismatch"' "identity mismatch apply envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "identity mismatch apply reached APT"
[[ -f "$TEST_DIR/plans/$identity_plan_id.json" ]] || fail "identity mismatch apply deleted the plan"
run_json --json plan --cancel "$identity_plan_id"
sed -i 's#^identity-catalog|github|acme/identity-fixture|fastfetch$#identity-catalog|github|acme/identity-fixture|expected-identity#' "$TEST_DIR/tree/usr/local/share/debup/curated_db.txt"

# --- catalog variants are distinct, selectable identities --------------------
printf 'variant-fixture-x11|github|acme/variant-fixture|variant-x11\nvariant-fixture-wayland|github|acme/variant-fixture|variant-wayland\nindistinct-fixture|github|acme/indistinct-fixture\n' >> "$TEST_DIR/tree/usr/local/share/debup/curated_db.txt"
run_json --json search variant-fixture
[[ "$JSON_RC" -eq 0 ]] || fail "variant search exit code $JSON_RC"
jq_assert '[.results[] | select(.repo == "acme/variant-fixture")] | length == 2' "both variants must be exposed"
jq_assert '[.results[] | select(.repo == "acme/variant-fixture") | .catalog_package] | sort == ["variant-fixture-wayland", "variant-fixture-x11"]' "variant catalog names must be distinct"
jq_assert '[.results[] | select(.repo == "acme/variant-fixture") | .expected_package] | sort == ["variant-wayland", "variant-x11"]' "variant Debian identities must be distinct"
jq_assert '[.results[] | select(.repo == "acme/variant-fixture") | .name] | sort == ["variant-fixture-wayland", "variant-fixture-x11"]' "variant result names must be the catalog names"

printf '1\nn\n' > "$TEST_DIR/variant-stdin"
run_text "$TEST_DIR/variant-stdin" search variant-fixture
[[ "$TEXT_RC" -eq 0 || "$TEXT_RC" -eq 3 ]] || fail "variant text search exit code $TEXT_RC"
grep -q 'Curated package: variant-fixture-x11' "$OUT_FILE" || fail "text search hid the x11 variant"
grep -q 'Curated package: variant-fixture-wayland' "$OUT_FILE" || fail "text search hid the wayland variant"
grep -q 'variant-fixture-x11_3.0.0_all.deb' "$OUT_FILE" || fail "text search selected the wrong x11 asset"
grep -q 'variant-fixture-wayland_3.0.0_all.deb' "$OUT_FILE" || fail "text search selected the wrong wayland asset"

run_json --json install catalog:variant-fixture-x11
[[ "$JSON_RC" -eq 0 ]] || fail "x11 variant install plan exit code $JSON_RC"
jq_assert '.plan.package == "variant-x11" and .plan.expected_package == "variant-x11" and .plan.asset == "variant-fixture-x11_3.0.0_all.deb"' "x11 variant plan identity"
x11_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json plan --cancel "$x11_plan_id"
run_json --json install catalog:variant-fixture-wayland
[[ "$JSON_RC" -eq 0 ]] || fail "wayland variant install plan exit code $JSON_RC"
jq_assert '.plan.package == "variant-wayland" and .plan.expected_package == "variant-wayland" and .plan.asset == "variant-fixture-wayland_3.0.0_all.deb"' "wayland variant plan identity"
wayland_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json plan --cancel "$wayland_plan_id"

apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json install acme/variant-fixture
[[ "$JSON_RC" -eq 1 ]] || fail "ambiguous repo install exit code $JSON_RC"
jq_assert '(.plan == null) and (.errors[0].code == "package_identity_ambiguous")' "ambiguous repo install envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "ambiguous repo install reached APT"

run_json --json install catalog:indistinct-fixture
[[ "$JSON_RC" -eq 1 ]] || fail "indistinguishable asset install exit code $JSON_RC"
jq_assert '(.plan == null) and (.errors[0].code == "variant_asset_ambiguous")' "indistinguishable asset envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "indistinguishable asset install reached APT"

reset_dpkg_state
run_text /dev/null install catalog:variant-fixture-x11 -y
[[ "$TEXT_RC" -eq 0 ]] || fail "text x11 variant install exit code $TEXT_RC"
grep -q 'variant-fixture-x11_3.0.0_all.deb' "$TEST_DIR/apt.log" || fail "text install did not use the x11 asset"
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.package == "variant-x11" and .success == true' >/dev/null || fail "text variant install was not journaled with its identity"
sed -i '/^variant-x11|/d' "$TEST_DIR/etc/debup/sources.list"
reset_dpkg_state

# --- source selection is explicit and never silently substituted -------------
run_json --json install fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "bare APT/catalog plan exit code $JSON_RC"
jq_assert '.plan.requested_source == "apt" and .plan.source_to == "apt"' "a bare name present in APT and catalog must use APT"
bare_source_plan="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json plan --cancel "$bare_source_plan"

run_json --json install apt:fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "apt: plan exit code $JSON_RC"
jq_assert '.plan.requested_source == "apt" and .plan.source_to == "apt"' "apt: must use APT even when the catalog carries the name"
apt_source_plan="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json plan --cancel "$apt_source_plan"

run_json --json install catalog:fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "catalog: plan exit code $JSON_RC"
jq_assert '.plan.requested_source == "catalog" and .plan.source_to == "github" and .plan.package == "fastfetch"' "catalog: must use the catalog even when APT carries the name"
catalog_source_plan="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json plan --cancel "$catalog_source_plan"

run_json --json install dpkg:fastfetch
[[ "$JSON_RC" -eq 2 ]] || fail "unknown source prefix exit code $JSON_RC"
jq_assert '.errors[0].code == "unknown_source_prefix"' "unknown source prefix envelope"

run_json --json install catalog:definitely-not-a-catalog-package
[[ "$JSON_RC" -eq 1 ]] || fail "missing catalog target exit code $JSON_RC"
jq_assert '.errors[0].code == "catalog_package_not_found"' "missing catalog target envelope"

FAKE_APT_SIMULATE_FAIL=1
run_json --json install apt:fastfetch
[[ "$JSON_RC" -eq 1 ]] || fail "unavailable apt: target exit code $JSON_RC"
jq_assert '.errors[0].code == "simulation_failed"' "unavailable apt: target envelope"
FAKE_APT_SIMULATE_FAIL=""
if grep -q 'fastfetch-cli/fastfetch/releases' "$CURL_LOG"; then
    fail "an unavailable explicit APT source was silently switched to the catalog"
fi

run_text /dev/null --dry-run install fastfetch
[[ "$TEXT_RC" -eq 0 ]] || fail "bare text APT dry-run exit code $TEXT_RC"
grep -q 'Would install APT package: fastfetch' "$OUT_FILE" || fail "bare text name did not report APT"
run_text /dev/null --dry-run install apt:fastfetch
[[ "$TEXT_RC" -eq 0 ]] || fail "apt: text dry-run exit code $TEXT_RC"
grep -q 'Would install APT package: fastfetch' "$OUT_FILE" || fail "apt: text target did not report APT"
run_text /dev/null --dry-run install catalog:fastfetch
[[ "$TEXT_RC" -eq 0 ]] || fail "catalog: text dry-run exit code $TEXT_RC"
grep -q 'Would download:' "$OUT_FILE" || fail "catalog: text target did not report the catalog source"
run_text /dev/null install weird:fastfetch
[[ "$TEXT_RC" -eq 1 ]] || fail "unknown text source prefix exit code $TEXT_RC"
grep -q 'Unknown source prefix' "$ERR_FILE" || fail "unknown text source prefix was not named"

# --- dry-run apply validates the plan id without applying ------------------------------
run_json --json --dry-run install --apply deadbeef-0000
[[ "$JSON_RC" -eq 1 ]] || fail "dry-run install with unknown id exit code $JSON_RC"
jq_assert '(.applied == false) and (.errors[0].code == "plan_not_found")' "dry-run install unknown id envelope"
run_json --json --dry-run remove --apply deadbeef-0000
[[ "$JSON_RC" -eq 1 ]] || fail "dry-run remove with unknown id exit code $JSON_RC"
jq_assert '(.applied == false) and (.errors[0].code == "plan_not_found")' "dry-run remove unknown id envelope"
run_json --json --dry-run upgrade --apply deadbeef-0000
[[ "$JSON_RC" -eq 1 ]] || fail "dry-run upgrade with unknown id exit code $JSON_RC"
jq_assert '(.applied == false) and (.errors[0].code == "plan_not_found")' "dry-run upgrade unknown id envelope"

# --- stale plan is refused ------------------------------------------------------------
run_json --json install veeso/termscp
[[ "$JSON_RC" -eq 0 ]] || fail "termscp plan exit code $JSON_RC"
stale_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
touch "$TEST_DIR/simulate-v2"
installs_before="$(grep -c -- '--no-remove install' "$TEST_DIR/apt.log")"
run_json --json install --apply "$stale_id"
[[ "$JSON_RC" -eq 1 ]] || fail "stale apply exit code $JSON_RC"
jq_assert '.errors[0].code == "plan_stale"' "stale plan envelope"
installs_after="$(grep -c -- '--no-remove install' "$TEST_DIR/apt.log")"
[[ "$installs_before" == "$installs_after" ]] || fail "stale plan applied a transaction"
rm -f "$TEST_DIR/simulate-v2"

# --- release tag and downgrade are fail-closed ------------------------------------------
FAKE_BAD_TAG=1
run_json --json install fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 1 ]] || fail "unconvertible tag JSON exit code $JSON_RC"
jq_assert '(.plan == null) and (.errors[0].code == "invalid_release_version")' "unconvertible tag envelope"
run_text /dev/null install fastfetch-cli/fastfetch -y
[[ "$TEXT_RC" -eq 1 ]] || fail "unconvertible tag text exit code $TEXT_RC"
grep -q 'invalid_release_version' "$ERR_FILE" || fail "unconvertible tag text refusal was not named"
FAKE_BAD_TAG=""

reset_dpkg_state
run_json --json install veeso/termscp
[[ "$JSON_RC" -eq 0 ]] || fail "downgrade plan exit code $JSON_RC"
downgrade_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
jq '.transaction_id = $id | .version_to = "1.2.0" | .tag = "v1.2.0"' --arg id "$downgrade_id" \
    "$TEST_DIR/plans/$downgrade_id.json" > "$TEST_DIR/plans/$downgrade_id.tmp" || fail "could not forge downgrade plan"
chmod 600 "$TEST_DIR/plans/$downgrade_id.tmp"
mv -f -- "$TEST_DIR/plans/$downgrade_id.tmp" "$TEST_DIR/plans/$downgrade_id.json"
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json install --apply "$downgrade_id"
[[ "$JSON_RC" -eq 1 ]] || fail "downgrade apply exit code $JSON_RC"
jq_assert '.errors[0].code == "downgrade_refused"' "downgrade apply envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "downgrade apply reached APT"
[[ -f "$TEST_DIR/plans/$downgrade_id.json" ]] || fail "downgrade apply deleted the plan"
run_json --json plan --cancel "$downgrade_id"

run_json --json install veeso/termscp
[[ "$JSON_RC" -eq 0 ]] || fail "version-floor plan exit code $JSON_RC"
floor_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
jq '.transaction_id = $id | .version_to = "1.0.0"' --arg id "$floor_id" \
    "$TEST_DIR/plans/$floor_id.json" > "$TEST_DIR/plans/$floor_id.tmp" || fail "could not forge floor plan"
chmod 600 "$TEST_DIR/plans/$floor_id.tmp"
mv -f -- "$TEST_DIR/plans/$floor_id.tmp" "$TEST_DIR/plans/$floor_id.json"
run_json --json install --apply "$floor_id"
[[ "$JSON_RC" -eq 1 ]] || fail "plan below release floor exit code $JSON_RC"
jq_assert '.errors[0].code == "plan_invalid" and (.errors[0].message | contains("below release tag"))' "plan below release floor envelope"
run_json --json plan --cancel "$floor_id"
reset_dpkg_state

# --- remove plan/apply and protected refusal -------------------------------------------
: > "$TEST_DIR/apt-purged.log"
touch "$TEST_DIR/foreign-orphan"
FAKE_APT_PURGE_REMOVALS="termscp libdep"
APT_PURGED_LOG="$TEST_DIR/apt-purged.log"
FAKE_APT_ORPHAN_MARKER="$TEST_DIR/foreign-orphan"
run_json --json remove termscp
[[ "$JSON_RC" -eq 0 ]] || fail "remove plan exit code $JSON_RC"
jq_assert '(.plan.action == "remove") and (.plan.removals | index("libdep") != null)' "remove plan fields"
remove_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
plan_removals="$(tail -n 1 "$OUT_FILE" | jq -c '.plan.removals | unique')"
apt_calls_before="$(count_lines "$TEST_DIR/apt.log")"
history_before="$(count_lines "$TEST_DIR/history.jsonl")"
run_json --json --dry-run remove --apply "$remove_id"
[[ "$JSON_RC" -eq 0 ]] || fail "remove dry-run apply exit code $JSON_RC"
jq_assert '(.applied == false) and (.dry_run == true) and (.transaction_id == "'"$remove_id"'")' "remove dry-run apply envelope"
[[ -f "$TEST_DIR/plans/$remove_id.json" ]] || fail "dry-run consumed the remove plan"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_calls_before" ]] || fail "dry-run remove apply ran APT"
[[ "$(count_lines "$TEST_DIR/history.jsonl")" == "$history_before" ]] || fail "dry-run remove apply wrote history"
run_json --json remove --apply "$remove_id"
[[ "$JSON_RC" -eq 0 ]] || fail "remove apply exit code $JSON_RC"
[[ -e "$TEST_DIR/foreign-orphan" ]] || fail "remove apply deleted an unrelated auto-installed orphan"
[[ "$(grep -c 'apt-get purge -y --auto-remove termscp' "$TEST_DIR/apt.log")" -eq 1 ]] || fail "remove apply did not run exactly one purge with --auto-remove"
if grep -q 'apt-get autoremove' "$TEST_DIR/apt.log"; then
    fail "remove apply still runs a standalone autoremove"
fi
purged_set="$(sort -u "$TEST_DIR/apt-purged.log" | jq -R -s -c 'split("\n") | map(select(length > 0))')"
[[ "$purged_set" == "$plan_removals" ]] || fail "purged set $purged_set differs from plan removals $plan_removals"
run_json --json remove bash
[[ "$JSON_RC" -eq 1 ]] || fail "protected remove exit code $JSON_RC"
jq_assert '.errors[0].code == "protected_package"' "protected remove envelope"

# --- single-package update plan/apply ---------------------------------------------------
printf 'termscp|veeso/termscp\n' >> "$TEST_DIR/etc/debup/sources.list"
run_json --json update termscp
[[ "$JSON_RC" -eq 0 ]] || fail "update single plan exit code $JSON_RC"
jq_assert '(.plan.package == "termscp") and (.plan.version_to == "1.2.4-1")' "update single plan"
update_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json install --apply "$update_id"
[[ "$JSON_RC" -eq 0 ]] || fail "update apply exit code $JSON_RC"

reset_dpkg_state
# --- global upgrade plan/apply ------------------------------------------------------------
run_json --json upgrade
[[ "$JSON_RC" -eq 0 ]] || fail "upgrade plan exit code $JSON_RC"
jq_assert '(.plan.action == "upgrade") and (.plan.subplans | length >= 1)' "upgrade plan fields"
upgrade_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
apt_calls_before="$(count_lines "$TEST_DIR/apt.log")"
history_before="$(count_lines "$TEST_DIR/history.jsonl")"
run_json --json --dry-run upgrade --apply "$upgrade_id"
[[ "$JSON_RC" -eq 0 ]] || fail "upgrade dry-run apply exit code $JSON_RC"
jq_assert '(.applied == false) and (.dry_run == true) and (.transaction_id == "'"$upgrade_id"'")' "upgrade dry-run apply envelope"
[[ -f "$TEST_DIR/plans/$upgrade_id.json" ]] || fail "dry-run consumed the upgrade plan"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_calls_before" ]] || fail "dry-run upgrade apply ran APT"
[[ "$(count_lines "$TEST_DIR/history.jsonl")" == "$history_before" ]] || fail "dry-run upgrade apply wrote history"
run_json --json upgrade --apply "$upgrade_id"
[[ "$JSON_RC" -eq 0 ]] || fail "upgrade apply exit code $JSON_RC"
grep -q 'dist-upgrade -y' "$TEST_DIR/apt.log" || grep -q 'dist-upgrade' "$TEST_DIR/apt.log" || fail "upgrade apply did not run dist-upgrade"

reset_dpkg_state
# --- plan schema, provenance and permissions -------------------------------------------
run_json --json install fastfetch
apt_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json install veeso/termscp
gh_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json remove termscp
schema_remove_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json upgrade
schema_upgrade_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"

[[ "$apt_plan_id" =~ ^[0-9]{14}-[0-9a-f]{32}$ ]] || fail "plan id is not 128-bit random shaped"
[[ "$apt_plan_id" != "$gh_plan_id" ]] || fail "plan ids repeat"
[[ "$(stat -c %a "$TEST_DIR/plans")" == "700" ]] || fail "plan directory mode is not 0700"
[[ "$(stat -c %a "$TEST_DIR/plans/$gh_plan_id.json")" == "600" ]] || fail "plan file mode is not 0600"
[[ -f "$TEST_DIR/plans/$gh_plan_id.deb" ]] || fail "GitHub plan has no staged package"
[[ "$(stat -c %a "$TEST_DIR/plans/$gh_plan_id.deb")" == "600" ]] || fail "staged package mode is not 0600"

forge_plan() {
    local src="$1" id="$2" filter="$3" mode="${4:-600}"
    jq --arg id "$id" "$filter" "$TEST_DIR/plans/$src.json" > "$TEST_DIR/plans/$id.json" || fail "could not forge $id"
    chmod "$mode" "$TEST_DIR/plans/$id.json"
}

expect_plan_invalid() {
    local label="$1" action="$2" id="$3"
    local apt_before=""
    apt_before="$(count_lines "$TEST_DIR/apt.log")"
    run_json --json "$action" --apply "$id"
    [[ "$JSON_RC" -ne 0 ]] || fail "$label was accepted"
    jq_assert '.errors[0].code == "plan_invalid"' "$label envelope"
    [[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "$label reached APT"
    [[ -f "$TEST_DIR/plans/$id.json" ]] || fail "$label deleted the plan"
}

forge_plan "$schema_remove_id" "forged-remove-01" '.transaction_id=$id | .package="lib.*"'
expect_plan_invalid "invalid package" remove forged-remove-01
forge_plan "$schema_remove_id" "forged-remove-02" '.transaction_id=$id | .repo="owner/../evil"'
expect_plan_invalid "invalid repository" remove forged-remove-02
forge_plan "$schema_remove_id" "forged-remove-03" '.transaction_id=$id | .source_from="none"'
expect_plan_invalid "invalid source_from" remove forged-remove-03
forge_plan "$schema_remove_id" "forged-remove-04" '.transaction_id=$id | .source_to="apt"'
expect_plan_invalid "invalid source_to" remove forged-remove-04
forge_plan "$schema_remove_id" "forged-remove-05" '.transaction_id=$id | .version_from="1.0 with space"'
expect_plan_invalid "invalid version_from" remove forged-remove-05
forge_plan "$schema_remove_id" "forged-remove-06" '.transaction_id=$id | .version_to="1.0"'
expect_plan_invalid "non-null version_to" remove forged-remove-06
forge_plan "$schema_remove_id" "forged-remove-07" '.transaction_id=$id | .simulate_sha256="zz"'
expect_plan_invalid "invalid simulate_sha256" remove forged-remove-07
forge_plan "$schema_remove_id" "forged-remove-08" '.transaction_id=$id | .fingerprint="1234"'
expect_plan_invalid "invalid fingerprint" remove forged-remove-08
forge_plan "$schema_remove_id" "forged-remove-09" '.transaction_id=$id | .deb_sha256="abc"'
expect_plan_invalid "unexpected deb_sha256" remove forged-remove-09
forge_plan "$schema_remove_id" "forged-remove-10" '.transaction_id=$id | .removals=["lib.*"]'
expect_plan_invalid "invalid removals entry" remove forged-remove-10
forge_plan "$schema_remove_id" "forged-remove-11" '.transaction_id=$id | .removals="libdep"'
expect_plan_invalid "removals not an array" remove forged-remove-11
forge_plan "$schema_remove_id" "forged-remove-12" '.transaction_id=$id | .action="install"'
expect_plan_invalid "crossed action" remove forged-remove-12
forge_plan "$schema_remove_id" "forged-remove-13" '.transaction_id="someone-else-01"'
expect_plan_invalid "transaction id differs from file" remove forged-remove-13
forge_plan "$schema_remove_id" "forged-remove-14" '. = "not an object"'
expect_plan_invalid "plan is not an object" remove forged-remove-14
forge_plan "$schema_remove_id" "forged-remove-15" '.transaction_id=$id' 644
expect_plan_invalid "plan file is world-readable" remove forged-remove-15

forge_plan "$gh_plan_id" "forged-install-01" '.transaction_id=$id | .source_to="none"'
expect_plan_invalid "install source_to none" install forged-install-01
forge_plan "$gh_plan_id" "forged-install-02" '.transaction_id=$id | .deb_sha256=null'
expect_plan_invalid "GitHub install without deb checksum" install forged-install-02

forge_plan "$schema_upgrade_id" "forged-upgrade-01" '.transaction_id=$id | .subplans=["bad id!"]'
expect_plan_invalid "invalid upgrade subplan id" upgrade forged-upgrade-01
forge_plan "$schema_upgrade_id" "forged-upgrade-02" '.transaction_id=$id | .complete="yes"'
expect_plan_invalid "non-boolean upgrade complete" upgrade forged-upgrade-02
forge_plan "$schema_upgrade_id" "forged-upgrade-03" '.transaction_id=$id | .package="termscp"'
expect_plan_invalid "upgrade with a package" upgrade forged-upgrade-03

# An existing plan directory with broad permissions is tightened before use.
chmod 0755 "$TEST_DIR/plans"
run_json --json --dry-run remove --apply "$schema_remove_id"
[[ "$JSON_RC" -eq 0 ]] || fail "dry-run after broad plan directory exit code $JSON_RC"
[[ "$(stat -c %a "$TEST_DIR/plans")" == "700" ]] || fail "broad plan directory was not tightened"

# The plan-directory override is ignored without explicit test mode.
DEBUP_TEST_MODE=""
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json remove --apply "$schema_remove_id"
[[ "$JSON_RC" -eq 1 ]] || fail "plan override without test mode exit code $JSON_RC"
jq_assert '.errors[0].code == "plan_not_found"' "plan override without test mode envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "ignored plan override reached APT"
DEBUP_TEST_MODE=1

# Holds are re-checked at apply time and keep the plan for inspection.
FAKE_HELD_PACKAGES="termscp"
run_json --json remove --apply "$schema_remove_id"
[[ "$JSON_RC" -eq 1 ]] || fail "held apply exit code $JSON_RC"
jq_assert '.errors[0].code == "package_held"' "held apply envelope"
[[ -f "$TEST_DIR/plans/$schema_remove_id.json" ]] || fail "held apply deleted the plan"
FAKE_HELD_PACKAGES=""

# Protected victims are re-checked from the stored removals at apply time.
forge_plan "$schema_remove_id" "forged-remove-victim" '.transaction_id=$id | .removals=["termscp","bash"]'
purge_before="$(count_purges "$TEST_DIR/apt.log")"
run_json --json remove --apply forged-remove-victim
[[ "$JSON_RC" -eq 1 ]] || fail "protected victim apply exit code $JSON_RC"
jq_assert '.errors[0].code == "protected_package"' "protected victim apply envelope"
[[ "$(count_purges "$TEST_DIR/apt.log")" == "$purge_before" ]] || fail "protected victim apply purged"
[[ -f "$TEST_DIR/plans/forged-remove-victim.json" ]] || fail "protected victim apply deleted the plan"

# A genuine plan still applies after all the forged ones.
run_json --json remove --apply "$schema_remove_id"
[[ "$JSON_RC" -eq 0 ]] || fail "valid remove plan no longer applies"
[[ ! -e "$TEST_DIR/plans/$schema_remove_id.json" ]] || fail "applied remove plan was not consumed"
run_json --json plan --cancel "$apt_plan_id"
run_json --json plan --cancel "$gh_plan_id"
run_json --json plan --cancel "$schema_upgrade_id"

reset_dpkg_state
# --- holds are respected everywhere and tracking follows the repo ---------------------
FAKE_HELD_PACKAGES="termscp"
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_text /dev/null install termscp
[[ "$TEXT_RC" -ne 0 ]] || fail "text APT install accepted a held package"
grep -q 'unpin' "$OUT_FILE" || fail "held refusal did not mention unpin"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "held text APT install reached APT"

FAKE_HELD_PACKAGES="fastfetch"
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json install fastfetch
[[ "$JSON_RC" -eq 1 ]] || fail "held JSON plan exit code $JSON_RC"
jq_assert '.errors[0].code == "package_held"' "held JSON plan envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "held JSON plan reached APT"

FAKE_HELD_PACKAGES="termscp"
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json install veeso/termscp
[[ "$JSON_RC" -eq 1 ]] || fail "held GitHub JSON plan exit code $JSON_RC"
jq_assert '.errors[0].code == "package_held"' "held GitHub JSON plan envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "held GitHub JSON plan reached APT"

FAKE_HELD_PACKAGES=""
run_json --json remove termscp
held_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
FAKE_HELD_PACKAGES="termscp"
run_json --json remove --apply "$held_plan_id"
[[ "$JSON_RC" -eq 1 ]] || fail "held apply exit code $JSON_RC"
jq_assert '.errors[0].code == "package_held"' "held apply envelope"
[[ -f "$TEST_DIR/plans/$held_plan_id.json" ]] || fail "held apply deleted the plan"
FAKE_HELD_PACKAGES=""

printf 'termscp|veeso/termscp|arm64\n' >> "$TEST_DIR/etc/debup/sources.list"
FAKE_HELD_PACKAGES="termscp"
run_json --json upgrade
[[ "$JSON_RC" -eq 0 ]] || fail "upgrade plan with held package exit code $JSON_RC"
jq_assert '.plan.held_skipped | index("termscp") != null' "upgrade plan must list held packages"
upgrade_plan_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
while IFS= read -r sub_id; do
    [[ "$(jq -r '.package' "$TEST_DIR/plans/$sub_id.json")" != "termscp" ]] || fail "upgrade planned a held package"
done < <(tail -n 1 "$OUT_FILE" | jq -r '.plan.subplans[]')
run_text /dev/null upgrade --yes
[[ "$TEXT_RC" -eq 0 ]] || fail "text upgrade with held package exit code $TEXT_RC"
grep -q 'Skipped 1 held package(s): termscp' "$OUT_FILE" || fail "text upgrade did not report the held package"
FAKE_HELD_PACKAGES=""
run_json --json plan --cancel "$upgrade_plan_id"

# Reinstalling from another repository moves the tracking entry (text).
sed -i 's#^termscp|veeso/termscp|arm64$#termscp|oldowner/termscp|arm64#' "$TEST_DIR/etc/debup/sources.list"
run_text /dev/null install veeso/termscp -y
[[ "$TEXT_RC" -eq 0 ]] || fail "text reinstall from another repo exit code $TEXT_RC"
grep -q 'Tracking termscp moved from oldowner/termscp to veeso/termscp' "$OUT_FILE" || fail "text reinstall did not report the tracking move"
[[ "$(grep -c '^termscp|' "$TEST_DIR/etc/debup/sources.list")" -eq 1 ]] || fail "tracking move left duplicates"
grep -qx 'termscp|veeso/termscp' "$TEST_DIR/etc/debup/sources.list" || fail "tracking move did not persist"
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.package == "termscp" and .repo == "veeso/termscp"' >/dev/null || fail "tracking move was not journaled"

# Same move through the JSON apply, reported in the envelope.
reset_dpkg_state
sed -i 's#^termscp|veeso/termscp$#termscp|oldowner/termscp|arm64#' "$TEST_DIR/etc/debup/sources.list"
run_json --json install veeso/termscp
json_track_plan="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json install --apply "$json_track_plan"
[[ "$JSON_RC" -eq 0 ]] || fail "JSON reinstall from another repo exit code $JSON_RC"
jq_assert '.repo_updated == true and .repo_from == "oldowner/termscp" and .repo_to == "veeso/termscp"' "JSON tracking move envelope"
grep -qx 'termscp|veeso/termscp' "$TEST_DIR/etc/debup/sources.list" || fail "JSON tracking move did not persist"
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.package == "termscp" and .repo == "veeso/termscp"' >/dev/null || fail "JSON tracking move was not journaled"

# Same repository: no tracking change.
reset_dpkg_state
run_json --json install veeso/termscp
same_repo_plan="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json install --apply "$same_repo_plan"
[[ "$JSON_RC" -eq 0 ]] || fail "same-repo reinstall exit code $JSON_RC"
jq_assert '.repo_updated == false' "same-repo reinstall must not move tracking"

# --- inspect -------------------------------------------------------------------------------
run_json --json inspect fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "inspect exit code $JSON_RC"
jq_assert '.data.package == "fastfetch" and .data.version == "2.72.0"' "inspect data"
jq_assert '.data.maintainer_scripts.postinst.content | contains("fixture-fastfetch")' "inspect script content"
jq_assert '.data.files | index("./usr/share/doc/fastfetch/data.txt") != null' "inspect file list"
sha_len="$(jq -r '.data.sha256 | length' "$OUT_FILE")"
[[ "$sha_len" == "64" ]] || fail "inspect sha256 length $sha_len"

# --- catalog browse (no network) ------------------------------------------------------
run_json --json catalog --limit 3
[[ "$JSON_RC" -eq 0 ]] || fail "catalog limit exit code"
jq_assert '.entries | length == 3' "catalog limit"
jq_assert '.entries[0].name == "activitywatch" and .entries[0].source == "catalog" and (.entries[0].repo | contains("/"))' "catalog first entry"
run_json --json catalog
catalog_total="$(wc -l < "$TEST_DIR/tree/usr/local/share/debup/curated_db.txt" | tr -d ' ')"
jq_assert ".entries | length == $catalog_total" "catalog full length"
run_json catalog --limit 2
[[ "$JSON_RC" -eq 0 ]] || fail "catalog text exit code"
[[ "$(wc -l < "$OUT_FILE")" -eq 2 ]] || fail "catalog text line count"

# --- NDJSON streaming search -----------------------------------------------------------
run_json --jsonl search fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "jsonl search exit code $JSON_RC"
while IFS= read -r line; do
    jq -e . <<< "$line" >/dev/null 2>&1 || fail "non-JSON line in jsonl stdout: $line"
done < "$OUT_FILE"
jq -s -e '[.[] | select(.event == "entry")] | length >= 2' "$OUT_FILE" >/dev/null || fail "jsonl entry events missing"
last_line="$(tail -n 1 "$OUT_FILE")"
printf '%s' "$last_line" | jq -e '.streamed == true and .complete == true and (.results_count >= 2)' >/dev/null || fail "jsonl final envelope"
entry_count="$(jq -s '[.[] | select(.event == "entry")] | length' "$OUT_FILE")"
[[ "$(printf '%s' "$last_line" | jq -r '.results_count')" == "$entry_count" ]] || fail "jsonl results_count mismatch"

# --- undo apply -------------------------------------------------------------------------
run_json --json undo --apply
[[ "$JSON_RC" -eq 0 ]] || fail "undo apply exit code $JSON_RC"
jq_assert '.applied == true and .proposal.package == "termscp" and .proposal.tag == "v1.2.3-1"' "undo apply envelope"
grep -q -- '--no-remove install' "$TEST_DIR/apt.log" || fail "undo apply did not install"

# --- doctor: pending plans and broken dpkg state -----------------------------------------
mkdir -p "$TEST_DIR/plans"
printf '{}' > "$TEST_DIR/plans/pending1.json"
run_json --json doctor
[[ "$JSON_RC" -eq 0 ]] || fail "doctor with pending plan exit code"
jq_assert '.checks[] | select(.name == "transaction_plans") | .detail | contains("pending plan")' "doctor pending plans"
FAKE_DPKG_AUDIT_FAIL=1
export FAKE_DPKG_AUDIT_FAIL
run_json --json doctor
[[ "$JSON_RC" -eq 1 ]] || fail "doctor broken dpkg exit code $JSON_RC"
jq_assert '.checks[] | select(.name == "dpkg_audit") | .status == "fail"' "doctor dpkg audit failure"
FAKE_DPKG_AUDIT_FAIL=""
export FAKE_DPKG_AUDIT_FAIL

# --- doctor/history honesty matrix ------------------------------------------------------
run_json --json doctor
[[ "$JSON_RC" -eq 0 ]] || fail "healthy doctor exit code $JSON_RC"
jq_assert '.complete == true and .errors == []' "healthy doctor must be complete"

FAKE_DPKG_AUDIT_RC=2
run_json --json doctor
[[ "$JSON_RC" -eq 1 ]] || fail "doctor unreadable dpkg audit exit code $JSON_RC"
jq_assert '.complete == false and (.checks[] | select(.name == "dpkg_audit") | .status == "fail" and .code == "dpkg_audit_failed") and (.errors[] | select(.code == "dpkg_audit_failed"))' "doctor dpkg audit failure envelope"
FAKE_DPKG_AUDIT_RC=""

FAKE_RATE_LIMIT_FAIL=1
run_json --json doctor
[[ "$JSON_RC" -eq 1 ]] || fail "doctor unavailable quota exit code $JSON_RC"
jq_assert '.complete == false and (.checks[] | select(.name == "github_api") | .status == "skipped" and .code == "github_api_unavailable") and (.errors[] | select(.code == "github_api_unavailable"))' "doctor unavailable quota envelope"
FAKE_RATE_LIMIT_FAIL=""

catalog_file="$TEST_DIR/tree/usr/local/share/debup/curated_db.txt"
printf 'broken-catalog-entry\n' >> "$catalog_file"
run_json --json doctor
[[ "$JSON_RC" -eq 1 ]] || fail "doctor malformed catalog exit code $JSON_RC"
jq_assert '.complete == false and (.checks[] | select(.name == "catalog") | .status == "fail" and .code == "catalog_invalid") and (.errors[] | select(.code == "catalog_invalid"))' "doctor malformed catalog envelope"
sed -i '$d' "$catalog_file"

mv "$TEST_DIR/etc/debup/sources.list" "$TEST_DIR/etc/debup/sources.list.saved"
mkdir "$TEST_DIR/etc/debup/sources.list"
run_json --json doctor
[[ "$JSON_RC" -eq 1 ]] || fail "doctor unreadable sources exit code $JSON_RC"
jq_assert '.complete == false and (.checks[] | select(.name == "sources_list") | .status == "fail" and .code == "sources_unreadable") and (.errors[] | select(.code == "sources_unreadable"))' "doctor unreadable sources envelope"
rmdir "$TEST_DIR/etc/debup/sources.list"
mv "$TEST_DIR/etc/debup/sources.list.saved" "$TEST_DIR/etc/debup/sources.list"

printf 'not-json\n' >> "$TEST_DIR/history.jsonl"
run_json --json doctor
[[ "$JSON_RC" -eq 1 ]] || fail "doctor corrupt history exit code $JSON_RC"
jq_assert '.complete == false and (.checks[] | select(.name == "history") | .status == "fail" and .code == "history_corrupt_lines") and (.errors[] | select(.code == "history_corrupt_lines"))' "doctor corrupt history envelope"
run_text /dev/null doctor
[[ "$TEXT_RC" -eq 1 ]] || fail "text doctor corrupt history exit code $TEXT_RC"
grep -q 'history_corrupt_lines' "$OUT_FILE" || fail "text doctor did not name the corrupt history cause"
sed -i '$d' "$TEST_DIR/history.jsonl"

# 007 is a decimal id, not invalid JSON, in both interfaces.
printf '{"id":7,"time":"2026-12-15T13:00:00Z","action":"install","package":"seven","repo":null,"source":"apt","old_version":null,"new_version":"1.0","success":true,"error":null}\n' >> "$TEST_DIR/history.jsonl"
run_json --json history show 007
[[ "$JSON_RC" -eq 0 ]] || fail "history show 007 exit code $JSON_RC"
jq_assert '.entry.id == 7 and .entry.package == "seven" and .complete == true' "history show 007 envelope"
run_text /dev/null history show 007
[[ "$TEXT_RC" -eq 0 ]] || fail "text history show 007 exit code $TEXT_RC"
grep -q '"package": "seven"' "$OUT_FILE" || fail "text history show 007 did not print the entry"

# --- config ---------------------------------------------------------------------------
run_json --json config
[[ "$JSON_RC" -eq 0 ]] || fail "config exit code"
jq_assert '.data.version != "" and .data.probe_concurrency == 4 and .data.tracked_count >= 2' "config data"
jq_assert '.data.locked_packages | index("lockedpkg") != null' "config locked packages"
run_json --json config set probe_concurrency 8
[[ "$JSON_RC" -eq 0 ]] || fail "config set exit code"
jq_assert '.applied == true and .value == 8' "config set envelope"
grep -Fq 'DEBUP_PROBE_CONCURRENCY=8' "$TEST_DIR/etc/debup/config.sh" || fail "config file was not written"
run_json --json config
jq_assert '.data.probe_concurrency == 8' "config persisted concurrency"
run_json --json --dry-run config set probe_concurrency 12
[[ "$JSON_RC" -eq 0 ]] || fail "config dry-run set exit code $JSON_RC"
jq_assert '(.applied == false) and (.dry_run == true) and (.value == 12)' "config dry-run set envelope"
grep -Fq 'DEBUP_PROBE_CONCURRENCY=8' "$TEST_DIR/etc/debup/config.sh" || fail "config dry-run changed the file"
run_json --json config
jq_assert '.data.probe_concurrency == 8' "config dry-run persisted nothing"
run_json --dry-run config set probe_concurrency 12
[[ "$JSON_RC" -eq 0 ]] || fail "config text dry-run set exit code $JSON_RC"
grep -Fq 'DEBUP_PROBE_CONCURRENCY=8' "$TEST_DIR/etc/debup/config.sh" || fail "text config dry-run changed the file"
run_json --json --dry-run config set probe_concurrency 99
[[ "$JSON_RC" -eq 2 ]] || fail "config dry-run invalid value exit code $JSON_RC"
jq_assert '.applied == false and (.errors | length) == 1' "config dry-run invalid value envelope"
grep -Fq 'DEBUP_PROBE_CONCURRENCY=8' "$TEST_DIR/etc/debup/config.sh" || fail "invalid config dry-run changed the file"
run_json --json config set probe_concurrency 12
[[ "$JSON_RC" -eq 0 ]] || fail "config set after dry-run exit code $JSON_RC"
jq_assert '.applied == true and .value == 12' "config set after dry-run envelope"
run_json --json config
jq_assert '.data.probe_concurrency == 12' "config set after dry-run persisted"
run_json --json config set probe_concurrency 99
[[ "$JSON_RC" -eq 2 ]] || fail "config invalid value exit code $JSON_RC"

# --- text remove: same safeguards and simulation as the JSON path ---------------------
text_stdin="$TEST_DIR/text-stdin"
: > "$text_stdin"
FAKE_APT_PURGE_REMOVALS="termscp libdep"
source_line='termscp|veeso/termscp'

# Dry-run simulates and lists everything, but purges/untracks/writes nothing.
apt_before="$(count_lines "$TEST_DIR/apt.log")"
purge_before="$(count_purges "$TEST_DIR/apt.log")"
sources_before="$(cat "$TEST_DIR/etc/debup/sources.list")"
history_before="$(count_lines "$TEST_DIR/history.jsonl")"
run_text /dev/null --dry-run remove --yes termscp
[[ "$TEXT_RC" -eq 0 ]] || fail "text remove dry-run exit code $TEXT_RC"
grep -q -- 'apt-get --simulate purge -y --auto-remove termscp' "$TEST_DIR/apt.log" || fail "text remove dry-run did not simulate"
[[ "$(count_purges "$TEST_DIR/apt.log")" == "$purge_before" ]] || fail "text remove dry-run purged"
[[ "$(cat "$TEST_DIR/etc/debup/sources.list")" == "$sources_before" ]] || fail "text remove dry-run changed tracking"
[[ "$(count_lines "$TEST_DIR/history.jsonl")" == "$history_before" ]] || fail "text remove dry-run wrote history"
grep -q 'libdep' "$OUT_FILE" || fail "text remove dry-run did not list the simulated removals"

# Every refusal happens before a purge.
refuse_without_purge() {
    local label="$1"
    shift
    local purge_count=""
    purge_count="$(count_purges "$TEST_DIR/apt.log")"
    run_text /dev/null "$@"
    [[ "$TEXT_RC" -ne 0 ]] || fail "$label was accepted"
    [[ "$(count_purges "$TEST_DIR/apt.log")" == "$purge_count" ]] || fail "$label reached purge"
}
refuse_without_purge "remove with an APT regex name" remove 'lib.*'
refuse_without_purge "remove with a leading dash name" remove -libfoo
refuse_without_purge "remove of a package that is not installed" remove ghostpkg
refuse_without_purge "remove of a protected target" remove bash
grep -q 'bash' "$ERR_FILE" || fail "protected target refusal did not name the package"

FAKE_APT_PURGE_REMOVALS="termscp libdep bash"
refuse_without_purge "remove with a protected transitive victim" remove --yes termscp
grep -q 'bash' "$ERR_FILE" || fail "protected victim refusal did not name the victim"
FAKE_APT_PURGE_REMOVALS="termscp libdep"

FAKE_APT_SIMULATE_FAIL=1
refuse_without_purge "remove when APT simulation fails" remove --yes termscp
FAKE_APT_SIMULATE_FAIL=""

# Cancelling at the confirmation exits 3 and keeps the package tracked.
printf 'n\n' > "$text_stdin"
purge_before="$(count_purges "$TEST_DIR/apt.log")"
run_text "$text_stdin" remove termscp
[[ "$TEXT_RC" -eq 3 ]] || fail "cancelled text remove exit code $TEXT_RC"
[[ "$(count_purges "$TEST_DIR/apt.log")" == "$purge_before" ]] || fail "cancelled text remove purged"
grep -q 'libdep' "$OUT_FILE" || fail "confirmation did not list all simulated removals"
grep -Fq "$source_line" "$TEST_DIR/etc/debup/sources.list" || fail "cancelled text remove changed tracking"

# --yes purges exactly the simulated set, keeps foreign orphans and records history.
: > "$TEST_DIR/apt-purged.log"
purge_before="$(count_purges "$TEST_DIR/apt.log")"
history_before="$(count_lines "$TEST_DIR/history.jsonl")"
run_text /dev/null remove --yes termscp
[[ "$TEXT_RC" -eq 0 ]] || fail "text remove --yes exit code $TEXT_RC"
[[ "$(count_purges "$TEST_DIR/apt.log")" -eq $((purge_before + 1)) ]] || fail "text remove --yes did not run exactly one purge"
[[ -e "$TEST_DIR/foreign-orphan" ]] || fail "text remove deleted an unrelated auto-installed orphan"
purged_set="$(sort -u "$TEST_DIR/apt-purged.log" | jq -R -s -c 'split("\n") | map(select(length > 0))')"
expected_set="$(printf '%s\n' termscp libdep | sort -u | jq -R -s -c 'split("\n") | map(select(length > 0))')"
[[ "$purged_set" == "$expected_set" ]] || fail "text remove purged $purged_set, expected $expected_set"
if grep -Fq "$source_line" "$TEST_DIR/etc/debup/sources.list"; then
    fail "text remove did not untrack the purged package"
fi
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.action == "remove" and .success == true' >/dev/null || fail "text remove history entry missing"

# A failed purge is reported as a failure.
reset_dpkg_state
FAKE_APT_FAIL=1
run_text /dev/null remove --yes termscp
[[ "$TEXT_RC" -ne 0 ]] || fail "text remove reported success after a failed purge"
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.action == "remove" and .success == false' >/dev/null || fail "failed text remove history entry missing"
FAKE_APT_FAIL=""

reset_dpkg_state
# --- upgrade completeness, resume and recursive cancel -------------------------------
rewrite_plan() {
    local id="$1" filter="$2"
    jq "$filter" "$TEST_DIR/plans/$id.json" > "$TEST_DIR/plans/$id.tmp" || fail "rewrite $id"
    chmod 600 "$TEST_DIR/plans/$id.tmp"
    mv -f -- "$TEST_DIR/plans/$id.tmp" "$TEST_DIR/plans/$id.json"
}

saved_sources="$(cat "$TEST_DIR/etc/debup/sources.list")"
printf '%s\n' 'termscp|veeso/termscp' 'ghostpkg|owner/ghost' 'malformed-only' 'fastfetch|fastfetch-cli/fastfetch' > "$TEST_DIR/etc/debup/sources.list"
FAKE_403_REPO="veeso/termscp"
FAKE_BAD_TAG=1
run_json --json upgrade
[[ "$JSON_RC" -eq 1 ]] || fail "incomplete upgrade plan exit code $JSON_RC"
jq_assert '.complete == false and .plan.complete == false' "incomplete upgrade envelope"
jq_assert '.plan.subplan_errors | contains("termscp") and contains("ghostpkg") and contains("invalid sources entry") and contains("expected package|owner/repo") and contains("fastfetch")' "incomplete upgrade causes must be named"
incomplete_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
apt_before="$(count_lines "$TEST_DIR/apt.log")"
run_json --json upgrade --apply "$incomplete_id"
[[ "$JSON_RC" -eq 1 ]] || fail "incomplete upgrade apply exit code $JSON_RC"
jq_assert '.errors[0].code == "plan_incomplete"' "incomplete upgrade apply envelope"
[[ "$(count_lines "$TEST_DIR/apt.log")" == "$apt_before" ]] || fail "incomplete upgrade reached APT"
FAKE_403_REPO=""
FAKE_BAD_TAG=""
printf '%s\n' "$saved_sources" > "$TEST_DIR/etc/debup/sources.list"
printf 'fastfetch|fastfetch-cli/fastfetch\n' >> "$TEST_DIR/etc/debup/sources.list"

run_json --json upgrade
[[ "$JSON_RC" -eq 0 ]] || fail "resume upgrade plan exit code $JSON_RC"
resume_main="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
mapfile -t resume_subs < <(jq -r '.subplans[]' "$TEST_DIR/plans/$resume_main.json")
[[ "${#resume_subs[@]}" -ge 2 ]] || fail "resume test needs at least two subplans"
resume_first="${resume_subs[0]}"
resume_second="${resume_subs[1]}"
resume_second_pkg="$(jq -r '.package' "$TEST_DIR/plans/$resume_second.json")"
cp "$TEST_DIR/plans/$resume_second.json" "$TEST_DIR/resume-second-backup.json"
rewrite_plan "$resume_second" '.version_from = "0.0.0"'
dist_before="$(awk 'index($0, "--no-remove dist-upgrade") { n++ } END { print n + 0 }' "$TEST_DIR/apt.log")"
run_json --json upgrade --apply "$resume_main"
[[ "$JSON_RC" -eq 1 ]] || fail "interrupted upgrade apply exit code $JSON_RC"
jq_assert '.errors[0].message | contains("can be resumed") and contains("'"$resume_second_pkg"'")' "interrupted upgrade names the package and resume"
[[ -f "$TEST_DIR/plans/$resume_main.json" ]] || fail "interrupted upgrade deleted the main plan"
jq -e '.apt_phase_complete == true and (.applied_subplans | length) == 1' "$TEST_DIR/plans/$resume_main.json" >/dev/null || fail "upgrade progress was not persisted"
[[ ! -e "$TEST_DIR/plans/$resume_first.json" ]] || fail "applied subplan was not consumed"
[[ "$(awk 'index($0, "--no-remove dist-upgrade") { n++ } END { print n + 0 }' "$TEST_DIR/apt.log")" -eq $((dist_before + 1)) ]] || fail "dist-upgrade count after interruption"
cp "$TEST_DIR/resume-second-backup.json" "$TEST_DIR/plans/$resume_second.json"
chmod 600 "$TEST_DIR/plans/$resume_second.json"
# Isolate the resume behaviour from package-state changes made by the
# first, deliberately interrupted apply.
reset_dpkg_state
run_json --json upgrade --apply "$resume_main"
[[ "$JSON_RC" -eq 0 ]] || fail "upgrade resume exit code $JSON_RC"
[[ ! -e "$TEST_DIR/plans/$resume_main.json" ]] || fail "completed resumed upgrade kept the main plan"
[[ ! -e "$TEST_DIR/plans/$resume_second.json" ]] || fail "completed resumed upgrade kept the second subplan"
[[ "$(awk 'index($0, "--no-remove dist-upgrade") { n++ } END { print n + 0 }' "$TEST_DIR/apt.log")" -eq $((dist_before + 1)) ]] || fail "resume ran dist-upgrade again"

reset_dpkg_state
run_json --json upgrade
cancel_main="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
mapfile -t cancel_subs < <(jq -r '.subplans[]' "$TEST_DIR/plans/$cancel_main.json")
[[ "${#cancel_subs[@]}" -gt 0 ]] || fail "cancel test needs subplans"
run_json --json plan --cancel "$cancel_main"
[[ "$JSON_RC" -eq 0 ]] || fail "upgrade cancel exit code $JSON_RC"
for sub_id in "${cancel_subs[@]}"; do
    [[ ! -e "$TEST_DIR/plans/$sub_id.json" && ! -e "$TEST_DIR/plans/$sub_id.deb" ]] || fail "cancel left subplan $sub_id"
done
[[ ! -e "$TEST_DIR/plans/$cancel_main.json" ]] || fail "cancel left the main plan"

reset_dpkg_state
run_json --json upgrade
partial_main="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
mapfile -t partial_subs < <(jq -r '.subplans[]' "$TEST_DIR/plans/$partial_main.json")
rewrite_plan "$partial_main" '.apt_phase_complete = true'
run_json --json plan --cancel "$partial_main"
[[ "$JSON_RC" -eq 1 ]] || fail "cancel of a started upgrade exit code $JSON_RC"
jq_assert '.errors[0].code == "plan_partially_applied" and (.errors[0].message | contains("applied subplans"))' "cancel of a started upgrade envelope"
[[ -f "$TEST_DIR/plans/$partial_main.json" && -f "$TEST_DIR/plans/${partial_subs[0]}.json" ]] || fail "cancel of a started upgrade deleted files"
rewrite_plan "$partial_main" '.apt_phase_complete = false'
run_json --json plan --cancel "$partial_main"

reset_dpkg_state
# --- one mutation lock, bounded wait, reads stay free --------------------------------
run_json --json remove termscp
lock_plan="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
(
    flock -x 9
    sleep 4
) 9>>"$DEBUP_LOCK_FILE" &
lock_holder=$!
sleep 0.3
DEBUP_LOCK_TIMEOUT=1
run_json --json config set probe_concurrency 9
[[ "$JSON_RC" -eq 1 ]] || fail "locked mutation exit code $JSON_RC"
jq_assert '.errors[0].code == "lock_timeout"' "locked mutation envelope"
[[ "$(stat -c %a "$DEBUP_LOCK_FILE")" == "600" ]] || fail "lock file mode is not 0600"
run_json --json stats
[[ "$JSON_RC" -eq 0 ]] || fail "read was blocked by the mutation lock"
wait "$lock_holder"
DEBUP_LOCK_TIMEOUT=""
run_json --json remove --apply "$lock_plan"
[[ "$JSON_RC" -eq 0 ]] || fail "apply after lock release exit code $JSON_RC"

reset_dpkg_state
# --- unprivileged reads, trusted sourcing, locale and PATH ------------- -------------
rm -rf "$TEST_DIR/etc/debup"
run_text /dev/null help
[[ "$TEXT_RC" -eq 0 ]] || fail "help without a config directory exit code $TEXT_RC"
[[ ! -e "$TEST_DIR/etc/debup" ]] || fail "help wrote the config directory"
run_text /dev/null search fastfetch
# Cancelling the selection (3) is fine here: this checks startup, not the choice.
[[ "$TEXT_RC" -eq 0 || "$TEXT_RC" -eq 3 ]] || fail "search without a config directory exit code $TEXT_RC"
run_text /dev/null stats
[[ "$TEXT_RC" -eq 0 ]] || fail "stats without a config directory exit code $TEXT_RC"
[[ ! -e "$TEST_DIR/etc/debup" ]] || fail "read command wrote the config directory"

mkdir -p "$TEST_DIR/etc/debup"
printf 'DEBUP_PROBE_CONCURRENCY=4\n' > "$TEST_DIR/etc/debup/config.sh"
chmod 0666 "$TEST_DIR/etc/debup/config.sh"
run_text /dev/null help
[[ "$TEXT_RC" -ne 0 ]] || fail "group/other-writable config.sh was accepted"
grep -q 'config.sh' "$ERR_FILE" || fail "untrusted config refusal did not name the file"
rm -f "$TEST_DIR/etc/debup/config.sh"

LANG="fr_FR.UTF-8"
run_text /dev/null help
grep -q 'Gestion des paquets' "$OUT_FILE" || fail "French locale was not loaded"
LANG='../../tmp/evil'
run_text /dev/null help
grep -q 'Package management' "$OUT_FILE" || fail "hostile LANG was not ignored"
LANG=""

mkdir -p "$TEST_DIR/hostile"
cat > "$TEST_DIR/hostile/id" <<'HOSTILE'
#!/usr/bin/env bash
printf 'hostile id ran\n' > "$HOSTILE_MARKER"
printf '0\n'
HOSTILE
chmod 0755 "$TEST_DIR/hostile/id"
HOSTILE_MARKER="$TEST_DIR/hostile-ran"
export HOSTILE_MARKER
TEST_PATH_OVERRIDE="$TEST_DIR/hostile:$TEST_DIR/fakebin:/usr/bin:/bin"
DEBUP_TEST_MODE=""
run_text /dev/null help
[[ "$TEXT_RC" -eq 0 ]] || fail "help with a hostile PATH exit code $TEXT_RC"
[[ ! -e "$TEST_DIR/hostile-ran" ]] || fail "hostile PATH command ran outside test mode"
DEBUP_TEST_MODE=1
TEST_PATH_OVERRIDE=""
unset HOSTILE_MARKER

reset_dpkg_state
# --- honest text exit codes and summaries --------------------------------------------
FAKE_APTMARK_FAIL=1
run_text /dev/null pin termscp
[[ "$TEXT_RC" -ne 0 ]] || fail "failed pin exited 0"
grep -q 'Failed to pin' "$ERR_FILE" || fail "failed pin did not report the failure"
run_text /dev/null unpin termscp
[[ "$TEXT_RC" -ne 0 ]] || fail "failed unpin exited 0"
grep -q 'Failed to unpin' "$ERR_FILE" || fail "failed unpin did not report the failure"
FAKE_APTMARK_FAIL=""

run_text /dev/null search fastfetch
[[ "$TEXT_RC" -eq 3 ]] || fail "cancelled search exit code $TEXT_RC"

printf 'termscp|veeso/termscp\nfastfetch|fastfetch-cli/fastfetch\n' > "$TEST_DIR/etc/debup/sources.list"
printf 'n\nn\nn\n' > "$text_stdin"
run_text "$text_stdin" upgrade
[[ "$TEXT_RC" -eq 3 ]] || fail "cancelled upgrade exit code $TEXT_RC"
grep -q '2 canceled' "$OUT_FILE" || fail "cancelled upgrade summary is not honest"

FAKE_403_REPO="veeso/termscp"
printf 'n\nn\n' > "$text_stdin"
run_text "$text_stdin" upgrade
[[ "$TEXT_RC" -eq 1 ]] || fail "mixed upgrade exit code $TEXT_RC"
grep -q '1 canceled' "$OUT_FILE" || fail "mixed upgrade did not count the cancellation"
grep -q '1 failed' "$OUT_FILE" || fail "mixed upgrade did not count the failure"
FAKE_403_REPO=""

# --- apply postconditions and unelevated simulations ---------------------------------
if grep -q '\$ELEVATE env LC_ALL=C apt-get --simulate' "$DBP_COPY"; then
    fail "an APT simulation still goes through ELEVATE"
fi

reset_dpkg_state
run_json --json install fastfetch
post_install_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json install --apply "$post_install_id"
[[ "$JSON_RC" -eq 1 ]] || fail "install postcondition exit code $JSON_RC"
jq_assert '.errors[0].code == "postcondition_failed" and (.errors[0].message | contains("expected fastfetch"))' "install postcondition envelope"
[[ -f "$TEST_DIR/plans/$post_install_id.json" ]] || fail "failed install postcondition deleted the plan"
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.success == false and .error == "postcondition_failed"' >/dev/null || fail "install postcondition failure was not journaled"

reset_dpkg_state
run_json --json remove termscp
post_remove_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
FAKE_DPKG_REMOVED="/dev/null"
run_json --json remove --apply "$post_remove_id"
[[ "$JSON_RC" -eq 1 ]] || fail "remove postcondition exit code $JSON_RC"
jq_assert '.errors[0].code == "postcondition_failed" and (.errors[0].message | contains("still installed"))' "remove postcondition envelope"
[[ -f "$TEST_DIR/plans/$post_remove_id.json" ]] || fail "failed remove postcondition deleted the plan"
jq -R -s -c 'split("\n") | map(select(length > 0) | fromjson) | last' "$TEST_DIR/history.jsonl" | jq -e '.success == false and .error == "postcondition_failed"' >/dev/null || fail "remove postcondition failure was not journaled"
FAKE_DPKG_REMOVED="$TEST_DIR/dpkg-removed"

# --- a failed history write is visible, never presented as journaled ---------
reset_dpkg_state
mkdir -p "$TEST_DIR/history-not-a-file"
HISTORY_OVERRIDE="$TEST_DIR/history-not-a-file"
run_json --json install fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "history-failure install plan exit code $JSON_RC"
history_fail_plan="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json install --apply "$history_fail_plan"
[[ "$JSON_RC" -eq 0 ]] || fail "history-failure apply exit code $JSON_RC"
jq_assert '.applied == true and .history_recorded == false and .complete == false and .errors[0].code == "history_write_failed"' "history write failure envelope"
grep -q -- '--no-remove install' "$TEST_DIR/apt.log" || fail "history failure rolled the transaction back"
HISTORY_OVERRIDE=""
reset_dpkg_state

# --- plan lifecycle: expiry and double apply -------------------------------------------
reset_dpkg_state
run_json --json install fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "expiring plan creation exit code $JSON_RC"
expired_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
[[ -f "$TEST_DIR/plans/$expired_id.json" ]] || fail "plan file was not created"
touch -d '2 days ago' "$TEST_DIR/plans/$expired_id.json"
run_json --json install --apply "$expired_id"
[[ "$JSON_RC" -eq 1 ]] || fail "expired plan apply exit code $JSON_RC"
jq_assert '.errors[0].code == "plan_expired"' "expired plan envelope"
[[ ! -e "$TEST_DIR/plans/$expired_id.json" && ! -e "$TEST_DIR/plans/$expired_id.deb" ]] ||
    fail "expired plan was not pruned"

reset_dpkg_state
run_json --json install fastfetch-cli/fastfetch
[[ "$JSON_RC" -eq 0 ]] || fail "double-apply plan creation exit code $JSON_RC"
double_id="$(tail -n 1 "$OUT_FILE" | jq -r '.plan.transaction_id')"
run_json --json install --apply "$double_id"
[[ "$JSON_RC" -eq 0 ]] || fail "first apply exit code $JSON_RC"
run_json --json install --apply "$double_id"
[[ "$JSON_RC" -eq 1 ]] || fail "double apply exit code $JSON_RC"
jq_assert '.errors[0].code == "plan_not_found"' "double apply envelope"

# --- text mode: APT install, failure then resume ---------------------------------------
reset_dpkg_state
run_text /dev/null install hyfetch -y
[[ "$TEXT_RC" -eq 0 ]] || fail "text APT install exit code $TEXT_RC"
grep -qE 'apt-get .*install.*hyfetch' "$TEST_DIR/apt.log" ||
    { tail -n 20 "$TEST_DIR/apt.log" >&2 || true; fail "text APT install did not reach apt-get"; }

printf 'termscp|veeso/termscp\n' > "$TEST_DIR/etc/debup/sources.list"
reset_dpkg_state
FAKE_403_REPO="veeso/termscp"
run_text /dev/null upgrade -y
[[ "$TEXT_RC" -eq 1 ]] || fail "interrupted text upgrade exit code $TEXT_RC"
FAKE_403_REPO=""
run_text /dev/null upgrade -y
[[ "$TEXT_RC" -eq 0 ]] || fail "resumed text upgrade exit code $TEXT_RC"
grep -q 'termscp' "$TEST_DIR/apt.log" || fail "resumed text upgrade did not install termscp"

# --- token never leaks ---------------------------------------------------------------
GITHUB_TOKEN="SECRET_TEST_TOKEN_VALUE"
export GITHUB_TOKEN
run_json --json search fastfetch
if grep -Fq 'SECRET_TEST_TOKEN_VALUE' "$OUT_FILE" "$ERR_FILE"; then
    fail "token leaked into JSON output"
fi
GITHUB_TOKEN=""
export GITHUB_TOKEN

assert_json_contract

printf 'PASS: JSON search/info/list/updates/stats envelopes, source filters, fork skipping, failure semantics, and token non-exposure\n'
