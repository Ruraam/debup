#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

export SUDO=""
export ELEVATE=""

# Exercise the exact preferences content the installer writes.
awk '/^debup_apt_preferences_content\(\) \{/ { capture = 1 } capture { print } capture && /^\}$/ { exit }' \
    "${ROOT_DIR}/installer.sh" > "${TEST_DIR}/preferences-function.sh"
[[ -s "${TEST_DIR}/preferences-function.sh" ]] || fail "could not extract the preferences generator"
# shellcheck source=/dev/null
source "${TEST_DIR}/preferences-function.sh"

APT_ROOT="${TEST_DIR}/apt"
mkdir -p "${APT_ROOT}/etc/apt" "${APT_ROOT}/var/lib/apt/lists/partial" \
    "${APT_ROOT}/var/cache/apt/archives/partial" "${APT_ROOT}/var/lib/dpkg" "${TEST_DIR}/empty-parts"
prefs="${APT_ROOT}/etc/apt/preferences"
sources="${APT_ROOT}/etc/apt/sources.list"
status="${APT_ROOT}/var/lib/dpkg/status"
: > "$status"
debup_apt_preferences_content > "$prefs"

make_deb() {
    local name="$1" version="$2" destination="$3"
    local src="${TEST_DIR}/build/${name}-${version}"
    mkdir -p "${src}/DEBIAN" "${src}/usr/share/doc/${name}"
    chmod 0755 "${src}/DEBIAN"
    cat > "${src}/DEBIAN/control" <<EOF
Package: ${name}
Version: ${version}
Architecture: all
Maintainer: Test <test@example.invalid>
Description: fixture ${name} ${version}
EOF
    chmod 0644 "${src}/DEBIAN/control"
    printf 'fixture\n' > "${src}/usr/share/doc/${name}/data.txt"
    dpkg-deb --build "$src" "${destination}/${name}_${version}_all.deb" >/dev/null
}

write_repo() {
    local repo_dir="$1" origin="$2"
    shift 2
    mkdir -p "$repo_dir"
    : > "${repo_dir}/Packages"
    local spec name version
    for spec in "$@"; do
        name="${spec%%=*}"
        version="${spec#*=}"
        local deb="${repo_dir}/${name}_${version}_all.deb"
        make_deb "$name" "$version" "$repo_dir"
        local sha size
        sha="$(sha256sum "$deb" | awk '{print $1}')"
        size="$(wc -c < "$deb" | tr -d ' ')"
        cat >> "${repo_dir}/Packages" <<EOF
Package: ${name}
Version: ${version}
Architecture: all
Maintainer: Test <test@example.invalid>
Filename: ./$(basename "$deb")
Size: ${size}
SHA256: ${sha}
Description: fixture ${name}

EOF
    done
    cat > "${repo_dir}/Release" <<EOF
Origin: ${origin}
Label: ${origin}
Suite: stable
Codename: stable
Architectures: all
Components: main
Description: ${origin} fixture
EOF
}

write_repo "${TEST_DIR}/repo/debian" "Debian" "shared-tool=1.0"
write_repo "${TEST_DIR}/repo/debup" "debup" "shared-tool=2.0" "debup-tool=1.0"
cat > "$sources" <<EOF
deb [trusted=yes] file:${TEST_DIR}/repo/debian ./
deb [trusted=yes] file:${TEST_DIR}/repo/debup ./
EOF

cat > "$status" <<'EOF'
Package: shared-tool
Status: install ok installed
Priority: optional
Section: utils
Maintainer: Test <test@example.invalid>
Architecture: all
Version: 1.0
Description: installed fixture

Package: debup-tool
Status: install ok installed
Priority: optional
Section: utils
Maintainer: Test <test@example.invalid>
Architecture: all
Version: 0.9
Description: installed fixture
EOF

apt_opts=(
    -o "Dir::Etc::sourcelist=${sources}"
    -o "Dir::Etc::sourceparts=${TEST_DIR}/empty-parts"
    -o "Dir::Etc::preferences=${prefs}"
    -o "Dir::Etc::preferencesparts=${TEST_DIR}/empty-parts"
    -o "Dir::State=${APT_ROOT}/var/lib/apt"
    -o "Dir::State::status=${status}"
    -o "Dir::Cache=${APT_ROOT}/var/cache/apt"
    -o "APT::Get::List-Cleanup=0"
    -o "Debug::NoLocking=1"
)
if [[ "$EUID" -eq 0 ]]; then
    apt_opts+=(-o "APT::Sandbox::User=root")
fi

apt-get "${apt_opts[@]}" update >/dev/null 2>"${TEST_DIR}/apt-update.err" || {
    cat "${TEST_DIR}/apt-update.err" >&2
    fail "APT could not read the fixture repositories"
}

candidate="$(apt-cache "${apt_opts[@]}" policy shared-tool | awk '/Candidate:/ { print $2; exit }')"
[[ "$candidate" == "1.0" ]] || fail "Debup repository shadowed a Debian package (candidate $candidate, expected 1.0)"

unpinned_candidate="$(apt-cache "${apt_opts[@]}" -o Dir::Etc::preferences=/dev/null policy shared-tool | awk '/Candidate:/ { print $2; exit }')"
[[ "$unpinned_candidate" == "2.0" ]] ||
    fail "fixture does not expose the Debup 2.0 candidate without pinning ($unpinned_candidate)"

simulation="$(apt-get "${apt_opts[@]}" -s install shared-tool)"
if grep -q '2\.0' <<< "$simulation"; then
    fail "APT proposed the Debup version over the Debian package of the same name"
fi

simulation="$(apt-get "${apt_opts[@]}" -s install debup-tool)"
grep -qE 'Inst debup-tool .*1\.0|upgraded.*debup-tool|1 upgraded' <<< "$simulation" ||
    fail "an installed Debup package was not upgradable: $simulation"

printf 'PASS: the Debup APT pin keeps Debian same-name packages and still upgrades Debup packages\n'
