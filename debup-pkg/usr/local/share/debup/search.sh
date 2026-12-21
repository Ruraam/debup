#!/usr/bin/env bash
#
# Curated GitHub repository lookup and interactive selection helpers.
#

# The curated catalog is the identity record shared by search and install:
# <package>|github|<owner>/<repo>[|<expected Debian Package:>]. The fourth
# field is optional on disk for compatibility, but the identity it carries is
# always determined: an entry without it installs as its catalog package name.
#
# catalog_scan prints normalized "repo|package|expected" records for entries
# matching QUERY (an empty query keeps every entry). Rejected lines are named
# on stderr, never dropped silently. It returns 0 when every line was usable,
# 1 when some lines were rejected (usable entries are still printed) and 2
# when the catalog cannot be read.
catalog_scan() {
    local catalog_file="$1"
    local query="${2-}"

    [[ -r "$catalog_file" ]] || {
        printf 'catalog_unreadable: cannot read %s\n' "$catalog_file" >&2
        return 2
    }

    awk -F'|' -v query="$query" '
        BEGIN {
            query = tolower(query)
            bad = 0
        }
        {
            if (NF != 3 && NF != 4) {
                printf "catalog_entry_malformed: line %d: expected 3 or 4 fields, found %d\n", NR, NF > "/dev/stderr"
                bad = 1
                next
            }
            if ($1 !~ /^[a-z0-9][a-z0-9+.-]*$/) {
                printf "catalog_entry_malformed: line %d: invalid package name \"%s\"\n", NR, $1 > "/dev/stderr"
                bad = 1
                next
            }
            if ($2 != "github") {
                printf "catalog_entry_malformed: line %d: unsupported provider \"%s\"\n", NR, $2 > "/dev/stderr"
                bad = 1
                next
            }
            if ($3 !~ /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/) {
                printf "catalog_entry_malformed: line %d: invalid repository \"%s\"\n", NR, $3 > "/dev/stderr"
                bad = 1
                next
            }
            expected = (NF == 4 ? $4 : $1)
            if (expected !~ /^[a-z0-9][a-z0-9+.-]*$/) {
                printf "catalog_expected_package_invalid: line %d: \"%s\" is not a Debian package name\n", NR, expected > "/dev/stderr"
                bad = 1
                next
            }
            package_name = tolower($1)
            repository = tolower($3)
            repository_name = repository
            sub(/^[^\/]*\//, "", repository_name)
            if (query != "" && !index(package_name, query) && !index(repository_name, query)) {
                next
            }
            print $3 "|" $1 "|" expected
        }
        END {
            exit bad ? 1 : 0
        }
    ' "$catalog_file"
}

catalog_search_repositories() {
    local catalog_file="$1"
    local query="$2"
    local status=0

    [[ -n "$query" ]] || return 0

    catalog_scan "$catalog_file" "$query" |
        awk -F'|' '!seen[tolower($1)]++ && count < 10 { print; count++ }'
    status=("${PIPESTATUS[@]}")
    return "${status[0]}"
}

# Every catalog record tied to a repository, as "package|expected".
catalog_identities_for_repo() {
    local catalog_file="$1"
    local repo="$2"

    catalog_scan "$catalog_file" "" |
        awk -F'|' -v repo="$repo" 'tolower($1) == tolower(repo) { print $2 "|" $3 }'
}

# The catalog record for an exact package name, as "repo|expected".
catalog_identity_for_package() {
    local catalog_file="$1"
    local package="$2"

    catalog_scan "$catalog_file" "" |
        awk -F'|' -v package="$package" 'tolower($2) == tolower(package) { print $1 "|" $3 }'
}

# Resolve one catalog identity without ever guessing between variants.
# Sets CATALOG_IDENTITY_{PACKAGE,REPO,EXPECTED} or CATALOG_IDENTITY_ERROR(_CODE).
catalog_resolve_identity() {
    local catalog_file="$1"
    local repo="$2"
    local package="${3:-}"
    local repo_matches="" package_matches="" count=0

    CATALOG_IDENTITY_PACKAGE=""
    CATALOG_IDENTITY_REPO=""
    CATALOG_IDENTITY_EXPECTED=""
    CATALOG_IDENTITY_ERROR=""
    CATALOG_IDENTITY_ERROR_CODE=""

    repo_matches="$(catalog_identities_for_repo "$catalog_file" "$repo" | sort -u)"
    if [[ -n "$package" ]]; then
        package_matches="$(catalog_identity_for_package "$catalog_file" "$package" | sort -u)"
        count="$(awk 'NF { n++ } END { print n + 0 }' <<< "$package_matches")"
        if [[ "$count" -gt 1 ]]; then
            CATALOG_IDENTITY_ERROR="catalog package $package maps to several Debian identities"
            CATALOG_IDENTITY_ERROR_CODE="package_identity_ambiguous"
            return 1
        fi
        if [[ "$count" -eq 1 ]]; then
            CATALOG_IDENTITY_PACKAGE="$package"
            CATALOG_IDENTITY_REPO="${package_matches%%|*}"
            CATALOG_IDENTITY_EXPECTED="${package_matches#*|}"
            if [[ "${CATALOG_IDENTITY_REPO,,}" != "${repo,,}" ]]; then
                CATALOG_IDENTITY_ERROR="catalog package $package belongs to $CATALOG_IDENTITY_REPO, not $repo"
                CATALOG_IDENTITY_ERROR_CODE="package_identity_mismatch"
                CATALOG_IDENTITY_PACKAGE=""
                CATALOG_IDENTITY_REPO=""
                CATALOG_IDENTITY_EXPECTED=""
                return 1
            fi
            return 0
        fi
    fi

    count="$(awk 'NF { n++ } END { print n + 0 }' <<< "$repo_matches")"
    if [[ "$count" -gt 1 ]]; then
        CATALOG_IDENTITY_ERROR="repository $repo has several catalog variants; select one by catalog package name"
        CATALOG_IDENTITY_ERROR_CODE="package_identity_ambiguous"
        return 1
    fi
    if [[ "$count" -eq 1 ]]; then
        CATALOG_IDENTITY_PACKAGE="${repo_matches%%|*}"
        CATALOG_IDENTITY_REPO="$repo"
        CATALOG_IDENTITY_EXPECTED="${repo_matches#*|}"
    fi
    return 0
}

rank_apt_results() {
    local query="$1"
    local first_word="${query%% *}"
    local tab
    tab="$(printf '\t')"

    awk -v q="${first_word,,}" '
        {
            name = $1
            lname = tolower(name)
            group = (lname == q) ? 0 : (index(lname, q) == 1) ? 1 : (index(lname, q) > 0) ? 2 : 3
            print group "\t" lname "\t" $0
        }
    ' | sort -t "$tab" -k1,1n -k2,2 | cut -f3-
}

search_selection_index() {
    local number="$1"
    local maximum="$2"

    [[ "$number" =~ ^[0-9]+$ ]] || return 1
    while [[ "${#number}" -gt 1 && "${number:0:1}" == "0" ]]; do
        number="${number:1}"
    done

    if (( ${#number} > ${#maximum} )); then
        return 1
    fi
    if (( ${#number} == ${#maximum} )) && [[ "$number" > "$maximum" ]]; then
        return 1
    fi

    printf '%d\n' "$((10#$number))"
}

parse_search_selection() {
    local input="$1"
    local total_options="$2"
    local token start end selected idx
    local -a tokens=()
    local -a ordered_selection=()
    local -A seen=()
    local IFS=$' \t\n'

    [[ "$total_options" =~ ^[1-9][0-9]*$ ]] || return 2
    [[ -n "${input//[[:space:]]/}" ]] || return 2
    [[ ! "$input" =~ ^[[:space:]]*, && ! "$input" =~ ,[[:space:]]*$ &&
       ! "$input" =~ ,[[:space:]]*, ]] || return 2

    input="${input//,/ }"
    read -r -a tokens <<< "$input"
    (("${#tokens[@]}" > 0)) || return 2

    for token in "${tokens[@]}"; do
        if [[ "$token" =~ ^([0-9]+)-([0-9]+)$ ]]; then
            start=$(search_selection_index "${BASH_REMATCH[1]}" "$total_options") || return 2
            end=$(search_selection_index "${BASH_REMATCH[2]}" "$total_options") || return 2
            (( start >= 1 && end >= start )) || return 2

            for ((idx=start; idx<=end; idx++)); do
                if [[ -z "${seen[$idx]+present}" ]]; then
                    ordered_selection+=("$idx")
                    seen[$idx]=1
                fi
            done
        elif [[ "$token" =~ ^[0-9]+$ ]]; then
            selected=$(search_selection_index "$token" "$total_options") || return 2
            (( selected >= 1 )) || return 2
            if [[ -z "${seen[$selected]+present}" ]]; then
                ordered_selection+=("$selected")
                seen[$selected]=1
            fi
        else
            return 2
        fi
    done

    printf '%s\n' "${ordered_selection[@]}"
}
