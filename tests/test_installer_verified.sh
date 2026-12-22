#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
INSTALLER="${ROOT_DIR}/installer.sh"
README="${ROOT_DIR}/README.md"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

grep -Fq 'PINNED_RELEASE_TAG=' "$INSTALLER" || fail "the installer has no pinned release"
grep -Fq 'releases/tags/${PINNED_RELEASE_TAG}' "$INSTALLER" || fail "the installer does not query the pinned tag"
if grep -Fq 'releases/latest' "$INSTALLER"; then
    fail "the installer still follows the moving latest release"
fi
grep -Fq 'git clone --branch "$PINNED_RELEASE_TAG"' "$INSTALLER" ||
    fail "the source path is not pinned to the release tag"
grep -Fq 'debup=${PINNED_DEB_VERSION}' "$INSTALLER" ||
    fail "the APT path does not install the pinned version"

grep -Fq 'raw.githubusercontent.com/Ruraam/debup/${TAG}/installer.sh' "$README" ||
    fail "README does not document the pinned installer URL"
grep -Fq 'sha256sum -c -' "$README" || fail "README does not document checksum verification"
grep -Fq '0F43E2925658EB3CAC8BA4B6B3C2F87E36A62AE2' "$README" ||
    fail "README does not document the pinned key fingerprint"
grep -qi 'integrity' "$README" && grep -qi 'authenticity' "$README" ||
    fail "README does not distinguish integrity from authenticity"
if grep -Eq 'curl[^|]*\|[[:space:]]*bash' "${ROOT_DIR}/README.md" "${ROOT_DIR}/README.fr.md" "${ROOT_DIR}/README.es.md"; then
    fail "a README still pipes curl into bash"
fi

grep -Fq 'installer.sh.sha256' "${ROOT_DIR}/.github/workflows/release-deb.yml" ||
    fail "the release does not publish the installer checksum"

# The checksum verifier must refuse a falsified manifest.
awk '/^verify_sha256\(\) \{/ { capture = 1 } capture { print } capture && /^\}$/ { exit }' \
    "$INSTALLER" > "${TEST_DIR}/verify.sh"
[[ -s "${TEST_DIR}/verify.sh" ]] || fail "could not extract verify_sha256"
RED="" GREEN="" YELLOW="" BLUE="" GRAY="" CYAN="" NC=""
# shellcheck source=/dev/null
source "${TEST_DIR}/verify.sh"

mkdir -p "${TEST_DIR}/bin"
cat > "${TEST_DIR}/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%s' "${CURL_BODY:-}"
CURL
chmod 0755 "${TEST_DIR}/bin/curl"
PATH="${TEST_DIR}/bin:$PATH"
export PATH

printf 'package content\n' > "${TEST_DIR}/pkg.deb"
good="$(sha256sum "${TEST_DIR}/pkg.deb" | awk '{print $1}')"
CURL_BODY="${good}  pkg.deb"
export CURL_BODY
verify_sha256 "${TEST_DIR}/pkg.deb" "https://example.invalid/SHA256SUMS" "pkg.deb" ||
    fail "a valid checksum was refused"

CURL_BODY="$(printf '0%.0s' {1..64})  pkg.deb"
export CURL_BODY
if ( verify_sha256 "${TEST_DIR}/pkg.deb" "https://example.invalid/SHA256SUMS" "pkg.deb" ) >/dev/null 2>&1; then
    fail "a falsified checksum was accepted"
fi

CURL_BODY="${good}  another.deb"
export CURL_BODY
if ( verify_sha256 "${TEST_DIR}/pkg.deb" "https://example.invalid/SHA256SUMS" "pkg.deb" ) >/dev/null 2>&1; then
    fail "a checksum for another filename was accepted"
fi

printf 'PASS: the installer targets a pinned release and refuses falsified checksums\n'
