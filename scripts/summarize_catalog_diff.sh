#!/usr/bin/env bash
#
# Summarize a curated-catalog refresh for the synchronization pull request.
#
# Usage: summarize_catalog_diff.sh OLD_DB NEW_DB OLD_ARCH NEW_ARCH OLD_DESC NEW_DESC
#
# Every identity change (repository or expected Debian Package) is listed by
# name and marked as requiring explicit human review. Pure description or
# architecture changes are reported separately, so a refresh that touches no
# identity says so instead of hiding behind a generic diff.
#

set -Eeuo pipefail
IFS=$'\n\t'

OLD_DB="${1:-}"
NEW_DB="${2:-}"
OLD_ARCH="${3:-}"
NEW_ARCH="${4:-}"
OLD_DESC="${5:-}"
NEW_DESC="${6:-}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TMP_DIR"' EXIT

normalize_catalog() {
    local file="$1" output="$2"
    if [[ -r "$file" ]]; then
        awk -F'|' 'NF == 3 || NF == 4 {
            expected = (NF == 4 ? $4 : $1)
            print $1 "|" $3 "|" expected
        }' "$file" | LC_ALL=C sort -u > "$output"
    else
        : > "$output"
    fi
}

normalize_catalog "$OLD_DB" "${TMP_DIR}/old_db"
normalize_catalog "$NEW_DB" "${TMP_DIR}/new_db"

awk -F'|' '
    FNR == NR { old[$1] = $2 "|" $3; next }
    {
        new[$1] = $2 "|" $3
        seen[$1] = 1
    }
    END {
        for (name in new) {
            if (!(name in old)) {
                printf "ADDED\t%s\t-\t%s\n", name, new[name]
            } else if (old[name] != new[name]) {
                split(old[name], o, "|")
                split(new[name], n, "|")
                if (o[1] != n[1]) {
                    printf "REPO\t%s\t%s\t%s\n", name, o[1], n[1]
                }
                if (o[2] != n[2]) {
                    printf "EXPECTED\t%s\t%s\t%s\n", name, o[2], n[2]
                }
            }
        }
        for (name in old) {
            if (!(name in seen)) {
                printf "REMOVED\t%s\t%s\t-\n", name, old[name]
            }
        }
    }
' "${TMP_DIR}/old_db" "${TMP_DIR}/new_db" | LC_ALL=C sort > "${TMP_DIR}/catalog_changes"

identity_lines() {
    awk -F'\t' '$1 == "REPO" || $1 == "EXPECTED" { print }' "${TMP_DIR}/catalog_changes"
}

printf '### Catalog synchronization summary\n\n'

if [[ -n "$(identity_lines)" ]]; then
    printf '### Identity changes — explicit human review required\n\n'
    while IFS=$'\t' read -r kind name old_value new_value; do
        case "$kind" in
            REPO) printf -- '- **repository changed** for `%s`: `%s` → `%s`\n' "$name" "$old_value" "$new_value" ;;
            EXPECTED) printf -- '- **expected_package changed** for `%s`: `%s` → `%s`\n' "$name" "$old_value" "$new_value" ;;
        esac
    done < <(identity_lines)
    printf '\nThis pull request must not be merged without an explicit human review of the lines above.\n\n'
else
    printf '### Identity changes\n\nNone: no repository or `expected_package` mapping changed.\n\n'
fi

added="$(awk -F'\t' '$1 == "ADDED" { print }' "${TMP_DIR}/catalog_changes")"
removed="$(awk -F'\t' '$1 == "REMOVED" { print }' "${TMP_DIR}/catalog_changes")"
printf '### Entries added or removed\n\n'
if [[ -z "$added$removed" ]]; then
    printf 'None.\n\n'
else
    while IFS=$'\t' read -r _ name _ new_value; do
        [[ -n "$name" ]] && printf -- '- added `%s` → `%s`\n' "$name" "$new_value"
    done <<< "$added"
    while IFS=$'\t' read -r _ name old_value _; do
        [[ -n "$name" ]] && printf -- '- removed `%s` (was `%s`)\n' "$name" "$old_value"
    done <<< "$removed"
    printf '\n'
fi

# Non-identity changes: architecture lists and descriptions.
changed_arch=""
if [[ -r "$OLD_ARCH" && -r "$NEW_ARCH" ]]; then
    changed_arch="$(diff --unchanged-line-format='' --old-line-format='%L' --new-line-format='%L' \
        <(LC_ALL=C sort -u "$OLD_ARCH") <(LC_ALL=C sort -u "$NEW_ARCH") |
        cut -f1 | LC_ALL=C sort -u | paste -sd ', ' - || true)"
fi
changed_desc=""
if [[ -r "$OLD_DESC" && -r "$NEW_DESC" ]]; then
    changed_desc="$(diff --unchanged-line-format='' --old-line-format='%L' --new-line-format='%L' \
        <(LC_ALL=C sort -u "$OLD_DESC") <(LC_ALL=C sort -u "$NEW_DESC") |
        cut -f1 | LC_ALL=C sort -u | paste -sd ', ' - || true)"
fi
printf '### Non-identity changes\n\n'
if [[ -z "$changed_arch$changed_desc" ]]; then
    printf 'None.\n'
else
    [[ -z "$changed_arch" ]] || printf -- '- architecture lists changed for: %s\n' "$changed_arch"
    [[ -z "$changed_desc" ]] || printf -- '- descriptions changed for: %s\n' "$changed_desc"
fi
