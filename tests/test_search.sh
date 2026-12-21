#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=../debup-pkg/usr/local/share/debup/search.sh
source "${ROOT_DIR}/debup-pkg/usr/local/share/debup/search.sh"

TEST_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIR"' EXIT
CATALOG="${TEST_DIR}/curated_db.txt"

cat > "$CATALOG" <<'EOF'
alpha-app|github|Acme/Alpha|alpha-deb
shared-tool|github|Acme/Shared
alpha-cli|github|Acme/Alpha
EOF

actual="$(catalog_search_repositories "$CATALOG" "ALPHA")"
expected=$'Acme/Alpha|alpha-app|alpha-deb\nAcme/Alpha|alpha-cli|alpha-cli'
[[ "$actual" == "$expected" ]] || {
    printf 'FAIL: case-insensitive matching or (repo, package) deduplication failed\nExpected: %s\nActual: %s\n' "$expected" "$actual" >&2
    exit 1
}

actual="$(catalog_search_repositories "$CATALOG" "acme")"
[[ -z "$actual" ]] || {
    printf 'FAIL: owner-only substring must not match the curated catalog: %s\n' "$actual" >&2
    exit 1
}

actual="$(catalog_search_repositories "$CATALOG" "shared")"
[[ "$actual" == 'Acme/Shared|shared-tool|shared-tool' ]] || {
    printf 'FAIL: repository-name matching failed: %s\n' "$actual" >&2
    exit 1
}

actual="$(catalog_search_repositories "$CATALOG" "shared-tool")"
[[ "$actual" == 'Acme/Shared|shared-tool|shared-tool' ]] || {
    printf 'FAIL: an entry without an explicit field must default to its catalog name: %s\n' "$actual" >&2
    exit 1
}

actual="$(catalog_search_repositories "$CATALOG" '[')"
[[ -z "$actual" ]] || {
    printf 'FAIL: literal query matching treated punctuation as a pattern: %s\n' "$actual" >&2
    exit 1
}

set +e
actual="$(catalog_search_repositories "${TEST_DIR}/missing.txt" "alpha" 2>"${TEST_DIR}/missing.err")"
missing_status=$?
set -e
[[ "$missing_status" -eq 2 && -z "$actual" ]] || {
    printf 'FAIL: missing catalog must be refused with a named cause (status %s)\n' "$missing_status" >&2
    exit 1
}
grep -q 'catalog_unreadable' "${TEST_DIR}/missing.err" || {
    printf 'FAIL: missing catalog refusal did not name its cause\n' >&2
    exit 1
}

# Malformed entries are rejected with a named cause, never silently skipped.
cat > "${TEST_DIR}/malformed_db.txt" <<'EOF'
malformed|github
invalid-repo|github|not a valid repository
uppercase-name|GITHUB|Acme/Uppercase
invalid-package-map|github|Acme/Invalid|INVALID_NAME
extra-field|github|Acme/Extra|valid-name|unexpected
direct-alpha|direct|https://example.org/alpha.deb
EOF
set +e
actual="$(catalog_search_repositories "${TEST_DIR}/malformed_db.txt" "alpha" 2>"${TEST_DIR}/malformed.err")"
malformed_status=$?
set -e
[[ "$malformed_status" -eq 1 ]] || {
    printf 'FAIL: malformed catalog did not report an incomplete read (status %s)\n' "$malformed_status" >&2
    exit 1
}
[[ -z "$actual" ]] || {
    printf 'FAIL: malformed entries were exposed as catalog candidates: %s\n' "$actual" >&2
    exit 1
}
for cause in \
    'catalog_entry_malformed: line 1' \
    'catalog_entry_malformed: line 2' \
    'catalog_entry_malformed: line 3' \
    'catalog_expected_package_invalid: line 4' \
    'catalog_entry_malformed: line 5' \
    'catalog_entry_malformed: line 6'; do
    grep -Fq "$cause" "${TEST_DIR}/malformed.err" || {
        printf 'FAIL: malformed catalog did not report %s\n--- stderr ---\n%s\n' "$cause" "$(cat "${TEST_DIR}/malformed.err")" >&2
        exit 1
    }
done

actual="$(parse_search_selection '1 3-4,2 1' 5)"
expected=$'1\n3\n4\n2'
[[ "$actual" == "$expected" ]] || {
    printf 'FAIL: selection order, range expansion, or deduplication failed\nExpected:\n%s\nActual:\n%s\n' "$expected" "$actual" >&2
    exit 1
}

actual="$(parse_search_selection '0002,08 10' 10)"
expected=$'2\n8\n10'
[[ "$actual" == "$expected" ]] || {
    printf 'FAIL: leading-zero decimal indices were not parsed safely\n' >&2
    exit 1
}

for invalid in '1,11' '1,invalid' '0' '3-2' '1-999999999999999999999999999' ',1' '1,' '1,,2' '1 - 2'; do
    if parse_search_selection "$invalid" 10 >/dev/null 2>&1; then
        printf 'FAIL: invalid selection was accepted: %s\n' "$invalid" >&2
        exit 1
    fi
done

if parse_search_selection '   ' 10 >/dev/null 2>&1; then
    printf 'FAIL: empty selection parser input was accepted\n' >&2
    exit 1
fi

actual="$(printf '%s\n' \
    'activity-aware-firefox - wrapper to make Firefox aware of activities' \
    'bleachbit - delete unnecessary files from the system' \
    'firefox-esr - Mozilla Firefox web browser - Extended Support Release (ESR)' \
    'firefox - Transitional package for firefox-esr' \
    | rank_apt_results firefox | awk 'NR <= 3')"
expected=$'firefox - Transitional package for firefox-esr\nfirefox-esr - Mozilla Firefox web browser - Extended Support Release (ESR)\nactivity-aware-firefox - wrapper to make Firefox aware of activities'
[[ "$actual" == "$expected" ]] || {
    printf 'FAIL: exact and prefix package names must rank before containing names\nExpected:\n%s\nActual:\n%s\n' "$expected" "$actual" >&2
    exit 1
}

# --- Search output rendering regressions (4.2.2 audit) ---
DBP_FILE="${ROOT_DIR}/debup-pkg/usr/local/bin/dbp"

# Color variables must hold a bare ESC sequence, never a literal leading
# '=' (the 4.2.2 'BOLD==...' typo sprayed '=' through every output line),
# and TERM=dumb / NO_COLOR must disable them.
color_block="${TEST_DIR}/colors.sh"
awk '/^BOLD=/ { capture=1 } capture { print } capture && /^fi$/ { exit }' "$DBP_FILE" > "$color_block"
[[ -s "$color_block" ]] || {
    printf 'FAIL: could not extract the production color assignments\n' >&2
    exit 1
}
(
    TERM=xterm-256color
    export TERM
    unset NO_COLOR || true
    # shellcheck source=/dev/null
    source "$color_block"
    [[ "$BOLD" == $'\033'* && "$BOLD" != "="* ]] || {
        printf 'FAIL: BOLD does not start with a bare ESC: %q\n' "$BOLD" >&2
        exit 1
    }
    [[ "$NC" == $'\033'* ]] || {
        printf 'FAIL: NC does not start with a bare ESC: %q\n' "$NC" >&2
        exit 1
    }
)
(
    TERM=dumb
    export TERM
    unset NO_COLOR || true
    # shellcheck source=/dev/null
    source "$color_block"
    [[ -z "$BOLD$RED$GREEN$YELLOW$BLUE$CYAN$GRAY$MAGENTA$NC" ]] || {
        printf 'FAIL: TERM=dumb must disable all colors\n' >&2
        exit 1
    }
)
(
    NO_COLOR=1
    TERM=xterm-256color
    export NO_COLOR TERM
    # shellcheck source=/dev/null
    source "$color_block"
    [[ -z "$BOLD$NC" ]] || {
        printf 'FAIL: NO_COLOR must disable colors\n' >&2
        exit 1
    }
)

# The description sanitizer extracted from production must replace only
# control characters with spaces and preserve every other character. The
# previous [\u0000-\u001F\u007F] class blanked most of each description
# with jq 1.7 (Debian), leaving unreadable sparse fragments.
sanitize_call="$(grep -o 'gsub("[^"]*"; " ")' "$DBP_FILE" | head -n 1)"
[[ "$sanitize_call" == 'gsub("[[:cntrl:]]"; " ")' ]] || {
    printf 'FAIL: unexpected description sanitization in production: %s\n' "$sanitize_call" >&2
    exit 1
}
sanitize_filter="\$d | ${sanitize_call}"
sample="$(printf 'Lightweight, rootless\tzero\001daemon\007sandboxed applications/read-only OS runtime for all Linux distributions.')"
cleaned="$(jq -n -r --arg d "$sample" "$sanitize_filter")"
expected='Lightweight, rootless zero daemon sandboxed applications/read-only OS runtime for all Linux distributions.'
[[ "$cleaned" == "$expected" ]] || {
    printf 'FAIL: description sanitizer altered printable text\nExpected: %s\nActual:   %s\n' "$expected" "$cleaned" >&2
    exit 1
}

# Display truncation must count Unicode codepoints, not bytes, even under
# the C locale (where bash substring expansion would split characters).
truncate_file="${TEST_DIR}/truncate_for_display.sh"
awk '/^truncate_for_display\(\) \{/ { capture=1 } capture { print } capture && /^\}$/ { exit }' "$DBP_FILE" > "$truncate_file"
[[ -s "$truncate_file" ]] || {
    printf 'FAIL: could not extract truncate_for_display from production\n' >&2
    exit 1
}
# shellcheck source=/dev/null
source "$truncate_file"
long_text='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#$%^&*()_+-=[]{};:,.<>/?'
actual="$(truncate_for_display "$long_text" 70)"
[[ "$actual" == "${long_text:0:70}" ]] || {
    printf 'FAIL: ASCII truncation changed: %s\n' "$actual" >&2
    exit 1
}
unicode_text='abc🖥def酷炫的ghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
actual="$(LC_ALL=C truncate_for_display "$unicode_text" 70)"
expected="$(jq -n -r --arg t "$unicode_text" '$t[0:70]')"
[[ "$actual" == "$expected" ]] || {
    printf 'FAIL: C-locale truncation split a multibyte character\nExpected: %s\nActual:   %s\n' "$expected" "$actual" >&2
    exit 1
}
[[ "$(printf '%s' "$actual" | jq -R 'length')" == '70' ]] || {
    printf 'FAIL: truncated text is not 70 codepoints: %s\n' "$actual" >&2
    exit 1
}
[[ "$(truncate_for_display 'short' 70)" == 'short' ]] || {
    printf 'FAIL: short text was altered by truncation\n' >&2
    exit 1
}
raw_text="$(printf 'abcd\xff\xfeefghij')"
actual="$(truncate_for_display "$raw_text" 5)"
[[ "$(printf '%s' "$actual" | jq -R 'length')" == '5' && "$actual" == abcd* ]] || {
    printf 'FAIL: invalid UTF-8 was not replaced safely by truncation\n' >&2
    exit 1
}

# Candidate probing in debup_search must capture per-repository API
# diagnostics and report the first genuine failure only once (with the
# failure count), instead of repeating one line per candidate.
grep -Fq 'first_release_error=' "$DBP_FILE" || {
    printf 'FAIL: search does not retain the first release-fetch error\n' >&2
    exit 1
}
grep -Fq '2>"$TEMP_DIR/release-fetch.err"' "$DBP_FILE" || {
    printf 'FAIL: search candidate fetches are not captured for deduplication\n' >&2
    exit 1
}
grep -Fq 'printf " ${YELLOW}%s${NC}\n" "$first_release_error"' "$DBP_FILE" || {
    printf 'FAIL: search does not report the retained release-fetch error\n' >&2
    exit 1
}

# Architecture aliases used by real upstream assets (for example
# LocalSend's linux-arm-64 / linux-x86-64 .deb names) must match the
# production get_arch_regex for the right architecture only.
arch_file="${TEST_DIR}/get_arch_regex.sh"
awk '/^get_arch_regex\(\) \{/ { capture=1 } capture { print } capture && /^\}$/ { exit }' "$DBP_FILE" > "$arch_file"
[[ -s "$arch_file" ]] || {
    printf 'FAIL: could not extract get_arch_regex from production\n' >&2
    exit 1
}
# shellcheck source=/dev/null
source "$arch_file"
ARCH=arm64
arm64_pattern="$(get_arch_regex)"
for asset in 'LocalSend-1.19.1-linux-arm-64.deb' 'hyperfine_2.0.0_arm64.deb' 'teip-2.3.3.aarch64-unknown-linux-musl.deb' 'tool_1.0_all.deb'; do
    printf '%s\n' "$asset" | grep -qiE "$arm64_pattern" || {
        printf 'FAIL: arm64 pattern rejected %s: %s\n' "$asset" "$arm64_pattern" >&2
        exit 1
    }
done
if printf '%s\n' 'LocalSend-1.19.1-linux-x86-64.deb' | grep -qiE "$arm64_pattern"; then
    printf 'FAIL: arm64 pattern accepted an x86-64 asset: %s\n' "$arm64_pattern" >&2
    exit 1
fi
ARCH=amd64
amd64_pattern="$(get_arch_regex)"
for asset in 'LocalSend-1.19.1-linux-x86-64.deb' 'hyperfine_2.0.0_amd64.deb'; do
    printf '%s\n' "$asset" | grep -qiE "$amd64_pattern" || {
        printf 'FAIL: amd64 pattern rejected %s: %s\n' "$asset" "$amd64_pattern" >&2
        exit 1
    }
done
if printf '%s\n' 'LocalSend-1.19.1-linux-arm-64.deb' | grep -qiE "$amd64_pattern"; then
    printf 'FAIL: amd64 pattern accepted an arm-64 asset: %s\n' "$amd64_pattern" >&2
    exit 1
fi

# Generic GitHub search candidates that are forks must be skipped before
# any release probing (curated catalog entries are unaffected).
grep -Fq 'fork: (.fork == true)' "$DBP_FILE" || {
    printf 'FAIL: search does not extract the fork flag from GitHub results\n' >&2
    exit 1
}
grep -Fq '[ "$repo_fork" = "true" ] && continue' "$DBP_FILE" || {
    printf 'FAIL: search does not skip fork candidates\n' >&2
    exit 1
}

# Variant discrimination: every catalog variant keeps its own identity and
# asset, never the first compatible one.
cat > "${TEST_DIR}/variants_db.txt" <<'EOF'
espanso|github|espanso/espanso
espanso-wayland|github|espanso/espanso
veracrypt|github|veracrypt/VeraCrypt
veracrypt-console|github|veracrypt/VeraCrypt
EOF
variant_map="$(catalog_variant_map "${TEST_DIR}/variants_db.txt" espanso/espanso)"
[[ "$variant_map" == $'espanso|\nespanso-wayland|wayland' ]] || {
    printf 'FAIL: variant token map is not deterministic:\n%s\n' "$variant_map" >&2
    exit 1
}
espanso_assets=$'espanso-debian-wayland-amd64.deb\nespanso-debian-x11-amd64.deb'
select_variant_deb_asset "$espanso_assets" debian espanso/espanso espanso "${TEST_DIR}/variants_db.txt" || {
    printf 'FAIL: base variant selection failed: %s\n' "$VARIANT_ASSET_ERROR" >&2
    exit 1
}
[[ "$VARIANT_ASSET" == 'espanso-debian-x11-amd64.deb' ]] || {
    printf 'FAIL: base variant selected %s\n' "$VARIANT_ASSET" >&2
    exit 1
}
select_variant_deb_asset "$espanso_assets" debian espanso/espanso espanso-wayland "${TEST_DIR}/variants_db.txt" || {
    printf 'FAIL: wayland variant selection failed: %s\n' "$VARIANT_ASSET_ERROR" >&2
    exit 1
}
[[ "$VARIANT_ASSET" == 'espanso-debian-wayland-amd64.deb' ]] || {
    printf 'FAIL: wayland variant selected %s\n' "$VARIANT_ASSET" >&2
    exit 1
}
veracrypt_assets=$'veracrypt-1.26.31-Debian-13-arm64.deb\nveracrypt-1.26.31-Ubuntu-24.04-arm64.deb\nveracrypt-console-1.26.31-Debian-13-arm64.deb\nveracrypt-console-1.26.31-Ubuntu-24.04-arm64.deb'
select_variant_deb_asset "$veracrypt_assets" debian veracrypt/VeraCrypt veracrypt-console "${TEST_DIR}/variants_db.txt" || {
    printf 'FAIL: console variant selection failed: %s\n' "$VARIANT_ASSET_ERROR" >&2
    exit 1
}
[[ "$VARIANT_ASSET" == 'veracrypt-console-1.26.31-Debian-13-arm64.deb' ]] || {
    printf 'FAIL: console variant selected %s\n' "$VARIANT_ASSET" >&2
    exit 1
}
if select_variant_deb_asset $'espanso-1-amd64.deb\nespanso-2-amd64.deb' debian espanso/espanso espanso "${TEST_DIR}/variants_db.txt"; then
    printf 'FAIL: indistinguishable assets were selected silently\n' >&2
    exit 1
fi
[[ "$VARIANT_ASSET_ERROR_CODE" == 'variant_asset_ambiguous' ]] || {
    printf 'FAIL: indistinguishable assets were not refused as ambiguous: %s\n' "$VARIANT_ASSET_ERROR_CODE" >&2
    exit 1
}
if select_variant_deb_asset $'veracrypt-1.26.31-Debian-13-arm64.deb\nveracrypt-1.26.31-Debian-12-arm64.deb' debian veracrypt/VeraCrypt veracrypt "${TEST_DIR}/variants_db.txt"; then
    printf 'FAIL: two same-distro assets were selected silently\n' >&2
    exit 1
fi
[[ "$VARIANT_ASSET_ERROR_CODE" == 'variant_asset_ambiguous' ]] || {
    printf 'FAIL: same-distro ambiguity was not named: %s\n' "$VARIANT_ASSET_ERROR_CODE" >&2
    exit 1
}

printf 'PASS: curated lookup, apt ranking, strict ordered multi-selection parsing, and search output rendering
'
