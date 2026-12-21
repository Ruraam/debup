#!/usr/bin/env bash
#
# Synchronize the curated GitHub release package catalog from deb-get recipes.
#

set -Eeuo pipefail
IFS=$'\n\t'

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
readonly REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd -P)"
readonly CATALOG_FILE="${REPO_ROOT}/curated_db.txt"
readonly ARCH_FILE="${REPO_ROOT}/curated_arch.txt"
readonly DESC_FILE="${REPO_ROOT}/curated_desc.txt"
readonly SOURCE_REPO="https://github.com/wimpysworld/deb-get.git"

WORK_DIR=""
TMP_CATALOG=""
TMP_ARCH=""
TMP_DESC=""

cleanup() {
    [[ -z "${WORK_DIR}" ]] || rm -rf -- "$WORK_DIR"
    [[ -z "${TMP_CATALOG}" ]] || rm -f -- "$TMP_CATALOG"
    [[ -z "${TMP_ARCH}" ]] || rm -f -- "$TMP_ARCH"
    [[ -z "${TMP_DESC}" ]] || rm -f -- "$TMP_DESC"
}
trap cleanup EXIT

die() {
    printf '[!] Error: %s\n' "$*" >&2
    exit 1
}

for command in git awk sed sort mktemp; do
    command -v "$command" >/dev/null 2>&1 || die "Required command not found: $command"
done

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/debup-catalog.XXXXXX")"
TMP_CATALOG="$(mktemp "${REPO_ROOT}/.curated_db.txt.XXXXXX")"
TMP_ARCH="$(mktemp "${REPO_ROOT}/.curated_arch.txt.XXXXXX")"
TMP_DESC="$(mktemp "${REPO_ROOT}/.curated_desc.txt.XXXXXX")"

printf '[*] Cloning deb-get recipes...\n'
git clone --depth 1 --filter=blob:none "$SOURCE_REPO" "$WORK_DIR/deb-get" ||
    die "Failed to clone the deb-get repository."

readonly PACKAGE_DIR="${WORK_DIR}/deb-get/01-main/packages"
[[ -d "$PACKAGE_DIR" ]] || die "The expected deb-get package directory is missing."

printf '[*] Parsing package recipes...\n'

# Preserve explicit Debian Package: identity mappings across catalog refreshes.
declare -A expected_package_mappings=()
if [[ -r "$CATALOG_FILE" ]]; then
    while IFS='|' read -r existing_package existing_provider existing_repo existing_expected extra || [[ -n "${existing_package:-}" ]]; do
        [[ -z "${extra:-}" &&
           "$existing_provider" == "github" &&
           "$existing_package" =~ ^[a-z0-9][a-z0-9+.-]*$ &&
           "$existing_repo" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*$ &&
           "$existing_expected" =~ ^[a-z0-9][a-z0-9+.-]*$ ]] || continue
        expected_package_mappings["$existing_package"]="${existing_repo}|${existing_expected}"
    done < "$CATALOG_FILE"
fi

shopt -s nullglob
recipe_files=("${PACKAGE_DIR}"/*)
shopt -u nullglob
(("${#recipe_files[@]}" > 0)) || die "No package recipes were found."

for recipe in "${recipe_files[@]}"; do
    [[ -f "$recipe" ]] || continue
    package_name="$(basename -- "$recipe")"
    [[ "$package_name" =~ ^[a-z0-9][a-z0-9+.-]*$ ]] || continue

    # Only accept literal, quoted upstream values. Dynamic shell expressions
    # are intentionally ignored instead of being evaluated.
    github_repo="$(awk '
        /^[[:space:]]*get_github_releases[[:space:]]+/ {
            if (match($0, /get_github_releases[[:space:]]+"[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+"/)) {
                value = substr($0, RSTART, RLENGTH)
                sub(/^[^"]*"/, "", value)
                sub(/"$/, "", value)
                print value
                exit
            }
        }
    ' "$recipe")"

    # A few upstream recipes quote the same literal with single quotes.
    if [[ -z "$github_repo" ]]; then
        github_repo="$(sed -n "s/^[[:space:]]*get_github_releases[[:space:]][[:space:]]*'\([A-Za-z0-9_.-][A-Za-z0-9_.-]*\/[A-Za-z0-9_.-][A-Za-z0-9_.-]*\)'.*/\1/p" "$recipe" | awk 'NR == 1')"
    fi

    if [[ -n "$github_repo" && "$github_repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
        mapped_identity="${expected_package_mappings[$package_name]:-}"
        expected_deb_package="$package_name"
        if [[ "$mapped_identity" == "${github_repo}|"* ]]; then
            expected_deb_package="${mapped_identity#*|}"
        fi
        # The Debian Package: identity is always written explicitly. It
        # defaults to the catalog name; curated_db.txt's fourth field pins it
        # when the real package is named differently, and the mapping above
        # preserves that pin across regenerations.
        printf '%s|github|%s|%s\n' "$package_name" "$github_repo" "$expected_deb_package" >> "$TMP_CATALOG"
        arch_list="$(sed -n "s/^ARCHS_SUPPORTED=[\"']\([a-z0-9 ]*\)[\"'].*/\1/p" "$recipe" | awk 'NR == 1')"
        if [[ -n "$arch_list" ]]; then
            arch_list="$(printf '%s' "$arch_list" | sed 's/\bi686\b/i386/g' | awk '{ for (i = 1; i <= NF; i++) if (!seen[$i]++) printf "%s%s", (out ? " " : ""), $i, out = 1 } END { print "" }')"
        fi
        if [[ -n "$arch_list" && "$arch_list" =~ ^(amd64|arm64|armhf|i386|all)([ ](amd64|arm64|armhf|i386|all))*$ ]]; then
            printf '%s\t%s\n' "$package_name" "$arch_list" >> "$TMP_ARCH"
        fi
        desc_list="$(sed -n "s/^SUMMARY=[\"']\(.*\)[\"']$/\1/p" "$recipe" | awk 'NR == 1')"
        if [[ -n "$desc_list" ]]; then
            desc_clean="$(printf '%s' "$desc_list" | tr '\t\r' '  ' | cut -c 1-200)"
            printf '%s\t%s\n' "$package_name" "$desc_clean" >> "$TMP_DESC"
        fi
        continue
    fi

    # Only GitHub release repositories are supported by debup's curated search.
    # Direct-download recipes are intentionally excluded until they have a
    # dedicated validation, integrity, and update-tracking implementation.

done

# Merge maintainer-curated extras that upstream deb-get does not carry
# (for example debup's own ecosystem packages). The same validation below
# applies to them; a malformed or conflicting entry fails the sync and
# preserves the previous catalog.
EXTRAS_FILE="${REPO_ROOT}/curated_extras.txt"
if [[ -r "$EXTRAS_FILE" ]]; then
    awk -F'|' '/^[[:space:]]*(#|$)/ { next }
        NF == 5 { print $1 "|" $2 "|" $3 "|" ($4 == "" ? $1 : $4) }
        NF != 5 { print }' "$EXTRAS_FILE" >> "$TMP_CATALOG"
    awk -F'|' '/^[[:space:]]*(#|$)/ { next } NF == 5 && $5 != "" { print $1 "\t" $5 }' "$EXTRAS_FILE" >> "$TMP_ARCH"
fi

if [[ -s "$TMP_CATALOG" ]]; then
    LC_ALL=C sort -u -o "$TMP_CATALOG" "$TMP_CATALOG" ||
        die "Failed to sort the generated catalog."
    LC_ALL=C sort -u -o "$TMP_ARCH" "$TMP_ARCH" ||
        die "Failed to sort the generated architecture list."
    LC_ALL=C sort -u -o "$TMP_DESC" "$TMP_DESC" ||
        die "Failed to sort the generated description list."
else
    die "Catalog generation produced no entries; preserving the existing catalog."
fi

# Validate every generated record before replacing the tracked catalog.
awk -F'|' '
    (NF != 3 && NF != 4) || $1 !~ /^[a-z0-9][a-z0-9+.-]*$/ || $2 != "github" || $3 !~ /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/ || (NF == 4 && $4 !~ /^[a-z0-9][a-z0-9+.-]*$/) {
        exit 1
    }
    identity = $3 "|" (NF == 4 ? $4 : "")
    seen[$1] && seen[$1] != identity {
        exit 1
    }
    {
        seen[$1] = identity
    }
' "$TMP_CATALOG" || die "Generated catalog failed validation or contains ambiguous package names."

awk -F'\t' '
    NF != 2 || $1 !~ /^[a-z0-9][a-z0-9+.-]*$/ { exit 1 }
    {
        n = split($2, tokens, " ")
        if (n == 0) exit 1
        for (i = 1; i <= n; i++) {
            if (tokens[i] != "amd64" && tokens[i] != "arm64" && tokens[i] != "armhf" && tokens[i] != "i386" && tokens[i] != "all") exit 1
        }
    }
' "$TMP_ARCH" || die "Generated architecture list failed validation."

total="$(wc -l < "$TMP_CATALOG")"
chmod 0644 "$TMP_CATALOG" || die "Failed to set catalog permissions."
mv -f -- "$TMP_CATALOG" "$CATALOG_FILE" || die "Failed to atomically replace the catalog."
TMP_CATALOG=""
chmod 0644 "$TMP_ARCH" || die "Failed to set architecture list permissions."
mv -f -- "$TMP_ARCH" "$ARCH_FILE" || die "Failed to atomically replace the architecture list."
TMP_ARCH=""
awk -F'\t' 'NF != 2 || $1 !~ /^[a-z0-9][a-z0-9+.-]*$/ { exit 1 }' "$TMP_DESC" ||
    die "Generated description list failed validation."
chmod 0644 "$TMP_DESC" || die "Failed to set description list permissions."
mv -f -- "$TMP_DESC" "$DESC_FILE" || die "Failed to atomically replace the description list."
TMP_DESC=""

printf '[+] Catalog synchronized: %s packages written to %s\n' "$total" "$CATALOG_FILE"
printf '\n--- Sample entries ---\n'
head -n 25 "$CATALOG_FILE"
