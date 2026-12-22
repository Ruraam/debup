#!/usr/bin/env bash
#
# End-to-end transaction test for a clean Debian container.
# Runs as root inside a disposable container: real dpkg/APT, fixture packages,
# a local APT repository and a mocked GitHub API.
#

set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

[[ "$EUID" -eq 0 ]] || fail "this test must run as root in a disposable container"
for command_name in dpkg dpkg-deb dpkg-query apt-get apt-mark jq sha256sum; do
    command -v "$command_name" >/dev/null 2>&1 || fail "$command_name is required"
done

WORK="$(mktemp -d)"
cleanup() {
    local pkg=""
    for pkg in catalog-e2e catalog-other apt-e2e; do
        dpkg --purge "$pkg" >/dev/null 2>&1 || true
    done
    rm -f /etc/apt/sources.list.d/debup-e2e.list 2>/dev/null || true
    rm -rf -- "$WORK"
}
trap cleanup EXIT

# Isolated Debup state, but real dpkg/APT below it.
mkdir -p "${WORK}/home" "${WORK}/etc/debup" "${WORK}/debs" "${WORK}/bin" "${WORK}/state"
cp -a "${ROOT_DIR}/debup-pkg/usr/local" "${WORK}/usr-local"
CLI="${WORK}/usr-local/bin/debup"
sed "s|/etc/debup|${WORK}/etc/debup|g" "${CLI}" > "${CLI}.tmp"
mv -f -- "${CLI}.tmp" "$CLI"
chmod 0755 "$CLI"

export HOME="${WORK}/home"
export DEBUP_TEST_MODE=1
export DEBUP_HISTORY_FILE="${WORK}/history.jsonl"
export DEBUP_PLAN_DIR="${WORK}/plans"
export DEBUP_LOCK_FILE="${WORK}/debup.lock"
export WORK

cat > "${WORK}/usr-local/share/debup/curated_db.txt" <<'EOF'
catalog-e2e|github|acme/catalog-e2e|catalog-e2e
mismatch-e2e|github|acme/mismatch|catalog-e2e
EOF
: > "${WORK}/usr-local/share/debup/curated_arch.txt"
: > "${WORK}/usr-local/share/debup/curated_desc.txt"

make_deb() {
    local name="$1" version="$2"
    local src="${WORK}/build/${name}-${version}"
    mkdir -p "${src}/DEBIAN" "${src}/usr/share/doc/${name}"
    chmod 0755 "${src}/DEBIAN"
    cat > "${src}/DEBIAN/control" <<EOF
Package: ${name}
Version: ${version}
Architecture: all
Maintainer: E2E <e2e@example.invalid>
Description: container fixture ${name} ${version}
EOF
    chmod 0644 "${src}/DEBIAN/control"
    printf 'fixture\n' > "${src}/usr/share/doc/${name}/data.txt"
    dpkg-deb --build "$src" "${WORK}/debs/${name}_${version}_all.deb" >/dev/null
}

make_deb catalog-e2e 1.0
make_deb catalog-e2e 2.0
make_deb catalog-other 1.0
make_deb apt-e2e 1.0
make_deb apt-e2e 2.0
printf '1.0\n' > "${WORK}/state/catalog-version"
printf '1.0\n' > "${WORK}/state/apt-version"

cat > "${WORK}/bin/curl" <<'FAKE_CURL'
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
        --config) shift 2 ;;
        http*://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
emit() {
    local body="$1" code="${2:-200}"
    if [[ -n "$output" && "$output" != "/dev/null" ]]; then
        printf '%s' "$body" > "$output"
    fi
    [[ -z "$write_format" ]] || printf '%s' "$code"
}
catalog_version="$(cat "${WORK}/state/catalog-version")"
case "$url" in
    *api.github.com/repos/acme/catalog-e2e/releases/latest*)
        emit "$(jq -cn --arg v "$catalog_version" '{id: 101, tag_name: ("v" + $v), assets: [{name: ("catalog-e2e_" + $v + "_all.deb"), size: 1, browser_download_url: ("https://github.com/acme/catalog-e2e/releases/download/v" + $v + "/catalog-e2e_" + $v + "_all.deb")}]}')"
        ;;
    *api.github.com/repos/acme/mismatch/releases/latest*)
        emit '{"id":102,"tag_name":"v3.0","assets":[{"name":"mismatch_3.0_all.deb","size":1,"browser_download_url":"https://github.com/acme/mismatch/releases/download/v3.0/mismatch_3.0_all.deb"}]}'
        ;;
    https://github.com/acme/catalog-e2e/releases/download/*)
        cp "${WORK}/debs/catalog-e2e_${catalog_version}_all.deb" "$output"
        ;;
    https://github.com/acme/mismatch/releases/download/*)
        cp "${WORK}/debs/catalog-other_1.0_all.deb" "$output"
        ;;
    *)
        emit '{"message":"Not Found"}' 404
        ;;
esac
FAKE_CURL
chmod 0755 "${WORK}/bin/curl"
export PATH="${WORK}/bin:${PATH}"

APT_REPO="${WORK}/aptrepo"
mkdir -p "$APT_REPO"
write_apt_repo() {
    local version="$1"
    local deb="${APT_REPO}/apt-e2e_${version}_all.deb"
    cp "${WORK}/debs/apt-e2e_${version}_all.deb" "$deb"
    local sha size
    sha="$(sha256sum "$deb" | awk '{print $1}')"
    size="$(wc -c < "$deb" | tr -d ' ')"
    cat > "${APT_REPO}/Packages" <<EOF
Package: apt-e2e
Version: ${version}
Architecture: all
Maintainer: E2E <e2e@example.invalid>
Filename: ./$(basename "$deb")
Size: ${size}
SHA256: ${sha}
Description: APT container fixture
EOF
    local packages_sha packages_size
    packages_sha="$(sha256sum "${APT_REPO}/Packages" | awk '{print $1}')"
    packages_size="$(wc -c < "${APT_REPO}/Packages" | tr -d ' ')"
    cat > "${APT_REPO}/Release" <<EOF
Origin: debup-e2e
Label: debup-e2e
Suite: stable
Codename: stable
Architectures: all
Components: main
Description: container APT fixture
Date: $(date -Ru)
SHA256:
 ${packages_sha} ${packages_size} Packages
EOF
    rm -f "${APT_REPO}"/*.deb
    cp "${WORK}/debs/apt-e2e_${version}_all.deb" "${APT_REPO}/apt-e2e_${version}_all.deb"
}
write_apt_repo 1.0
printf 'deb [trusted=yes] file:%s ./\n' "$APT_REPO" > /etc/apt/sources.list.d/debup-e2e.list
apt-get -o APT::Sandbox::User=root update -qq

expect_installed() {
    local name="$1" version="$2" state=""
    state="$(dpkg-query -W -f='${Status} ${Version}' "$name" 2>/dev/null || true)"
    [[ "$state" == "install ok installed ${version}" ]] ||
        fail "$name is '$state', expected 'install ok installed ${version}'"
}
expect_absent() {
    local name="$1"
    if dpkg-query -W "$name" >/dev/null 2>&1; then
        fail "$name is still installed"
    fi
}

run_cli_ok() {
    local label="$1"
    shift
    if ! "$CLI" "$@" >"${WORK}/cmd.out" 2>"${WORK}/cmd.err"; then
        printf '%s failed\n' "$label" >&2
        cat "${WORK}/cmd.out" "${WORK}/cmd.err" >&2 || true
        return 1
    fi
}

expect_absent catalog-e2e
expect_absent apt-e2e

run_cli_ok "catalog install" install catalog:catalog-e2e -y
expect_installed catalog-e2e 1.0
run_cli_ok "APT install" install apt:apt-e2e -y
expect_installed apt-e2e 1.0

printf '2.0\n' > "${WORK}/state/catalog-version"
rm -rf "${HOME}/.cache/debup"
run_cli_ok "catalog upgrade" install catalog:catalog-e2e -y
expect_installed catalog-e2e 2.0

write_apt_repo 2.0
apt-get -o APT::Sandbox::User=root update -qq
apt_candidate="$(apt-cache policy apt-e2e | awk '/Candidate:/ { print $2; exit }')"
[[ "$apt_candidate" == "2.0" ]] || fail "APT candidate is $apt_candidate, expected 2.0"
run_cli_ok "APT upgrade" install apt:apt-e2e -y
expect_installed apt-e2e 2.0

mismatch_rc=0
"$CLI" install catalog:mismatch-e2e -y >"${WORK}/mismatch.out" 2>"${WORK}/mismatch.err" || mismatch_rc=$?
[[ "$mismatch_rc" -ne 0 ]] || fail "identity mismatch was accepted"
if ! grep -q 'package_identity_mismatch' "${WORK}/mismatch.err"; then
    printf 'mismatch rc=%s\n' "$mismatch_rc" >&2
    cat "${WORK}/mismatch.out" "${WORK}/mismatch.err" >&2 || true
    fail "identity mismatch was not named"
fi
expect_absent catalog-other
expect_installed catalog-e2e 2.0

jq -s -e 'map(select(.success == true)) | length >= 4' "$DEBUP_HISTORY_FILE" >/dev/null ||
    fail "successful transactions were not all journaled"
jq -s -e 'any(.[]; .action == "update" and .package == "catalog-e2e")' "$DEBUP_HISTORY_FILE" >/dev/null ||
    fail "the catalog upgrade was not journaled as an update"

run_cli_ok "catalog remove" remove --yes catalog-e2e
run_cli_ok "APT remove" remove --yes apt-e2e
expect_absent catalog-e2e
expect_absent apt-e2e
jq -s -e 'any(.[]; .action == "remove" and .success == true and .package == "catalog-e2e")' "$DEBUP_HISTORY_FILE" >/dev/null ||
    fail "the removal was not journaled"

printf 'PASS: real catalog/APT install, upgrade, identity refusal and remove in a Debian container\n'
