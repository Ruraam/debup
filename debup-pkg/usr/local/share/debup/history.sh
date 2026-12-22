#!/usr/bin/env bash
#
# Transaction history journal, diagnostics (doctor) and undo for debup.
# Sourced by dbp; functions resolve HISTORY_FILE/PLAN_DIR globals at call time.
#

if [[ -n "${SCRIPT_DIR:-}" && -r "${SCRIPT_DIR}/../share/debup/history_append.sh" ]]; then
    HISTORY_APPEND_HELPER="${SCRIPT_DIR}/../share/debup/history_append.sh"
else
    HISTORY_APPEND_HELPER="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd -P)/history_append.sh"
fi
HISTORY_LAST_ERROR=""
HISTORY_ANY_ERROR=""
HISTORY_ENTRIES_JSON="[]"
HISTORY_CORRUPT_COUNT=0
HISTORY_FIRST_CORRUPT_LINE=""
HISTORY_SCAN_ERROR=""

# The history lives next to the transaction plans and gets the same
# protection: root-owned (or owned by the effective user), mode 0700 for the
# directory, mode 0600 for the file and its id counter, never a symlink. An
# existing broader mode is tightened, never kept; an unsafe owner or a
# symlink is refused with a named cause.
debup_history_secure_dir() {
    local dir="$1" owner="" mode=""

    if [[ ! -d "$dir" ]]; then
        $ELEVATE install -d -m 0700 "$dir" >/dev/null 2>&1 || return 1
    fi
    [[ -d "$dir" && ! -L "$dir" ]] || return 1
    owner="$(stat -c %u "$dir" 2>/dev/null)" || return 1
    [[ "$owner" == "0" || "$owner" == "$EUID" ]] || return 1
    mode="$(stat -c %a "$dir" 2>/dev/null)" || return 1
    if [[ "$mode" != "700" ]]; then
        $ELEVATE chmod 0700 "$dir" >/dev/null 2>&1 || return 1
    fi
    return 0
}

debup_history_secure_file() {
    local file="$1" owner="" mode=""

    [[ ! -L "$file" ]] || return 1
    if [[ ! -e "$file" ]]; then
        $ELEVATE install -m 0600 /dev/null "$file" >/dev/null 2>&1 || return 1
    fi
    [[ -f "$file" && ! -L "$file" ]] || return 1
    owner="$(stat -c %u "$file" 2>/dev/null)" || return 1
    [[ "$owner" == "0" || "$owner" == "$EUID" ]] || return 1
    mode="$(stat -c %a "$file" 2>/dev/null)" || return 1
    if [[ "$mode" != "600" ]]; then
        $ELEVATE chmod 0600 "$file" >/dev/null 2>&1 || return 1
    fi
    return 0
}

debup_history_append_line() {
    local line="$1"

    if [[ -w "$HISTORY_FILE" ]]; then
        printf '%s\n' "$line" | bash "$HISTORY_APPEND_HELPER" "$HISTORY_FILE"
    else
        printf '%s\n' "$line" | $ELEVATE bash "$HISTORY_APPEND_HELPER" "$HISTORY_FILE"
    fi
}

debup_history_record_error() {
    HISTORY_LAST_ERROR="$1"
    [[ -n "$HISTORY_ANY_ERROR" ]] || HISTORY_ANY_ERROR="$1"
    printf '⚠ History entry was not recorded: %s\n' "$1" >&2
    return 1
}

debup_history_log() {
    local action="$1" package_name="$2" repo="$3" source="$4" old_version="$5" new_version="$6" success="$7" error="$8"
    HISTORY_LAST_ERROR=""
    if [[ -z "$source" ]]; then
        if [[ -n "$repo" ]]; then
            source="github"
        else
            source="apt"
        fi
    fi
    local dir=""
    dir="$(dirname "$HISTORY_FILE")"
    if ! debup_history_secure_dir "$dir"; then
        debup_history_record_error "history directory $dir is not a secure 0700 directory"
        return 1
    fi
    if ! debup_history_secure_file "$HISTORY_FILE"; then
        debup_history_record_error "history file $HISTORY_FILE is a symlink or has unsafe owner/permissions"
        return 1
    fi
    local ts=""
    ts="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)"
    local line=""
    line="$(jq -cn --arg time "$ts" --arg action "$action" --arg package "$package_name" \
        --arg repo "$repo" --arg source "$source" --arg old "$old_version" --arg new "$new_version" \
        --argjson success "$(json_bool "$success")" --arg error "$error" \
        '{time: $time, action: $action, package: $package,
          repo: (if $repo == "" then null else $repo end), source: $source,
          old_version: (if $old == "" then null else $old end),
          new_version: (if $new == "" then null else $new end),
          success: $success, error: (if $error == "" then null else $error end)}')" || {
        debup_history_record_error "history entry could not be encoded as JSON"
        return 1
    }
    if ! debup_history_append_line "$line"; then
        debup_history_record_error "history append to $HISTORY_FILE failed"
        return 1
    fi
    return 0
}

# Parse the journal once, separating valid object entries from corrupted
# lines. Corrupted lines are counted and located, never silently discarded.
debup_history_scan() {
    HISTORY_ENTRIES_JSON="[]"
    HISTORY_CORRUPT_COUNT=0
    HISTORY_FIRST_CORRUPT_LINE=""
    HISTORY_SCAN_ERROR=""

    [[ -e "$HISTORY_FILE" ]] || return 0
    [[ -f "$HISTORY_FILE" && -r "$HISTORY_FILE" ]] || {
        HISTORY_SCAN_ERROR="history file $HISTORY_FILE is unreadable"
        return 1
    }
    local scan=""
    scan="$(jq -R -s -c '
        def valid_entry:
            try fromjson catch null
            | (type == "object" and (.id | type == "number"));
        split("\n") | map(select(length > 0)) | to_entries
        | {entries: [ .[] | select(.value | valid_entry) | (.value | fromjson) ],
           corrupt: [ .[] | select((.value | valid_entry) | not) | (.key + 1) ]}
    ' "$HISTORY_FILE" 2>/dev/null)" || {
        HISTORY_SCAN_ERROR="history file $HISTORY_FILE could not be parsed"
        return 1
    }
    HISTORY_ENTRIES_JSON="$(jq -c '.entries' <<< "$scan")" || {
        HISTORY_SCAN_ERROR="history entries could not be decoded"
        return 1
    }
    HISTORY_CORRUPT_COUNT="$(jq -r '.corrupt | length' <<< "$scan")" || HISTORY_CORRUPT_COUNT=0
    HISTORY_FIRST_CORRUPT_LINE="$(jq -r '.corrupt[0] // empty' <<< "$scan")"
    return 0
}

debup_history_entries_json() {
    debup_history_scan || return 1
    printf '%s' "$HISTORY_ENTRIES_JSON"
}

debup_history_parse_args() {
    HISTORY_MODE="list"
    HISTORY_LIMIT=20
    HISTORY_ID=""
    local prev=""
    local arg
    for arg in "$@"; do
        if [[ "$prev" == "--limit" ]]; then
            HISTORY_LIMIT="$arg"
            prev=""
            continue
        fi
        case "$arg" in
            show) HISTORY_MODE="show" ;;
            --limit) prev="--limit" ;;
            --limit=*) HISTORY_LIMIT="${arg#--limit=}" ;;
            ''|*[!0-9]*)
                HISTORY_MODE="invalid"
                ;;
            *)
                HISTORY_MODE="show"
                HISTORY_ID="$arg"
                ;;
        esac
    done
    [[ "$HISTORY_LIMIT" =~ ^[0-9]+$ ]] || HISTORY_MODE="invalid"
    [[ "$prev" != "--limit" ]] || HISTORY_MODE="invalid"
    [[ -z "$HISTORY_ID" ]] || HISTORY_ID="$(decimal_normalize "$HISTORY_ID")"
    [[ -z "$HISTORY_LIMIT" ]] || HISTORY_LIMIT="$(decimal_normalize "$HISTORY_LIMIT")"
}

debup_history_text() {
    debup_history_parse_args "$@"
    if [[ "$HISTORY_MODE" == "invalid" ]]; then
        echo -e "${RED}Usage: dbp history [show [<id>]] [--limit <n>]${NC}" >&2
        return 2
    fi
    if [[ ! -e "$HISTORY_FILE" ]]; then
        echo -e "${YELLOW}No transaction history yet.${NC}"
        return 0
    fi
    if ! debup_history_scan; then
        printf "${RED}✖ %s${NC}\n" "$HISTORY_SCAN_ERROR" >&2
        return 1
    fi
    if [[ "$HISTORY_CORRUPT_COUNT" -gt 0 ]]; then
        printf "${YELLOW}⚠ %s corrupted history line(s) ignored (first at line %s).${NC}\n" \
            "$HISTORY_CORRUPT_COUNT" "${HISTORY_FIRST_CORRUPT_LINE:-?}" >&2
    fi
    if [[ "$HISTORY_MODE" == "show" ]]; then
        local entry=""
        if [[ -n "$HISTORY_ID" ]]; then
            entry="$(jq -c --argjson want "$HISTORY_ID" 'map(select(.id == $want)) | last // empty' <<< "$HISTORY_ENTRIES_JSON" 2>/dev/null)"
        else
            entry="$(jq -c 'last // empty' <<< "$HISTORY_ENTRIES_JSON" 2>/dev/null)"
        fi
        if [[ -z "$entry" ]]; then
            echo -e "${RED}No history entry found.${NC}" >&2
            return 1
        fi
        printf '%s\n' "$entry" | jq '.'
        return 0
    fi
    echo -e "${BLUE}---------------------------------------${NC}"
    printf "${BLUE}::${NC} ${BOLD}Transaction history${NC}\n"
    jq -r --argjson limit "$HISTORY_LIMIT" '
        .[-$limit:][] |
        "#\(.id) \(.time // "?") \(.action) \(.package) \(.old_version // "-") -> \(.new_version // "-") [\(if .success then "ok" else "FAILED" end)]"
    ' <<< "$HISTORY_ENTRIES_JSON" 2>/dev/null || echo "History file is unreadable."
    echo -e "${BLUE}---------------------------------------${NC}"
}

debup_history_json() {
    debup_history_parse_args "$@"
    if [[ "$HISTORY_MODE" == "invalid" ]]; then
        jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" \
            '{schema: $schema, command: "history", entries: [], entry: null, corrupt_lines: 0, errors: [{source: "usage", message: "usage: history [show [<id>]] [--limit <n>]"}], complete: false}'
        return 2
    fi
    local all_entries="[]"
    if ! debup_history_scan; then
        jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" --arg message "$HISTORY_SCAN_ERROR" \
            '{schema: $schema, command: "history", entries: [], entry: null, corrupt_lines: 0,
              errors: [{source: "history", message: $message, code: "history_unreadable"}], complete: false}'
        return 1
    fi
    all_entries="$HISTORY_ENTRIES_JSON"
    local corrupt_json='[]'
    local complete_json=true
    if [[ "$HISTORY_CORRUPT_COUNT" -gt 0 ]]; then
        complete_json=false
        corrupt_json="$(jq -cn --argjson count "$HISTORY_CORRUPT_COUNT" --arg first "$HISTORY_FIRST_CORRUPT_LINE" \
            '[{source: "history", code: "history_corrupt_lines",
               message: "\($count) corrupted history line(s) ignored (first at line \($first))"}]')"
    fi
    if [[ "$HISTORY_MODE" == "show" ]]; then
        local entry_json="null"
        if [[ -n "$HISTORY_ID" ]]; then
            entry_json="$(jq -c --argjson want "$HISTORY_ID" 'map(select(.id == $want)) | last // null' <<< "$all_entries")"
        else
            entry_json="$(jq -c 'last // null' <<< "$all_entries")"
        fi
        jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" --argjson entry "$entry_json" \
            --argjson corrupt "$HISTORY_CORRUPT_COUNT" --argjson errors "$corrupt_json" --argjson complete "$complete_json" \
            '{schema: $schema, command: "history", entry: $entry, entries: [], corrupt_lines: $corrupt, errors: $errors, complete: $complete}'
        if [[ "$entry_json" == "null" ]]; then
            return 1
        fi
        return 0
    fi
    local entry_count=0 start_index=0
    entry_count="$(jq 'length' <<< "$all_entries")"
    if [[ "$entry_count" =~ ^[0-9]+$ ]] && [[ "$entry_count" -gt "$HISTORY_LIMIT" ]]; then
        start_index=$((entry_count - HISTORY_LIMIT))
    fi
    jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" --argjson all "$all_entries" --argjson start "$start_index" \
        --argjson corrupt "$HISTORY_CORRUPT_COUNT" --argjson errors "$corrupt_json" --argjson complete "$complete_json" \
        '{schema: $schema, command: "history", entry: null, entries: ($all | to_entries | map(select(.key >= $start) | .value)), corrupt_lines: $corrupt, errors: $errors, complete: $complete}'
    [[ "$complete_json" == "true" ]]
}

debup_doctor_add() {
    local name="$1" status="$2" code="$3" detail="$4"
    jq -cn --arg name "$name" --arg status "$status" --arg code "$code" --arg detail "$detail" \
        '{name: $name, status: $status, code: (if $code == "" then null else $code end), detail: $detail}' \
        >> "$DEBUP_DOCTOR_FILE"
}

debup_doctor_collect() {
    DEBUP_DOCTOR_FILE="$(mktemp "${TEMP_DIR}/debup-doctor.XXXXXX")" || return 1
    : > "$DEBUP_DOCTOR_FILE"

    local audit_out="" audit_rc=0
    audit_out="$(dpkg --audit 2>&1)" || audit_rc=$?
    if [[ "$audit_rc" -ne 0 ]]; then
        debup_doctor_add "dpkg_audit" "fail" "dpkg_audit_failed" \
            "dpkg --audit failed (exit $audit_rc): $(printf '%s\n' "$audit_out" | head -n 1)"
    elif [[ -n "$audit_out" ]]; then
        debup_doctor_add "dpkg_audit" "fail" "dpkg_audit_problems" \
            "$(printf '%s\n' "$audit_out" | head -n 1)"
    else
        debup_doctor_add "dpkg_audit" "ok" "" "no problems reported by dpkg --audit"
    fi

    local half_raw="" half_rc=0 half_count=0
    half_raw="$(dpkg-query -W -f='${Status}\n' 2>/dev/null)" || half_rc=$?
    if [[ "$half_rc" -ne 0 ]]; then
        debup_doctor_add "half_configured" "fail" "dpkg_query_failed" \
            "dpkg-query failed (exit $half_rc); package states are unknown"
    else
        half_count="$(printf '%s\n' "$half_raw" | grep -cE 'half-configured|unpacked' || true)"
        [[ "$half_count" =~ ^[0-9]+$ ]] || half_count=0
        if [[ "$half_count" -gt 0 ]]; then
            debup_doctor_add "half_configured" "fail" "dpkg_half_configured" \
                "$half_count package(s) half-configured or unpacked"
        else
            debup_doctor_add "half_configured" "ok" "" "no half-configured packages"
        fi
    fi

    if command -v flock >/dev/null 2>&1; then
        if flock -n /var/lib/dpkg/lock-frontend true 2>/dev/null; then
            debup_doctor_add "apt_lock" "ok" "" "dpkg frontend lock is free"
        else
            debup_doctor_add "apt_lock" "warn" "apt_lock_held" "another package manager holds the dpkg lock"
        fi
    else
        debup_doctor_add "apt_lock" "skipped" "apt_lock_unverified" "flock unavailable; lock state could not be checked"
    fi

    if [[ ! -e "$SOURCES_FILE" ]]; then
        debup_doctor_add "sources_list" "ok" "" "no tracked packages file yet"
    elif [[ ! -f "$SOURCES_FILE" || ! -r "$SOURCES_FILE" ]]; then
        debup_doctor_add "sources_list" "fail" "sources_unreadable" \
            "$SOURCES_FILE exists but is not a readable regular file"
    else
        local malformed="" valid_lines=""
        malformed="$(awk -F'|' '
            /^[[:space:]]*#/ { next }
            NF == 0 { next }
            NF != 2 || $1 !~ /^[a-z0-9][a-z0-9+.-]*$/ || $2 !~ /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/ { bad++ }
            END { print bad + 0 }
        ' "$SOURCES_FILE")" || malformed=""
        valid_lines="$(awk -F'|' '
            /^[[:space:]]*#/ { next }
            NF == 0 { next }
            NF == 2 && $1 ~ /^[a-z0-9][a-z0-9+.-]*$/ && $2 ~ /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/ { n++ }
            END { print n + 0 }
        ' "$SOURCES_FILE")" || valid_lines=0
        if [[ ! "$malformed" =~ ^[0-9]+$ ]]; then
            debup_doctor_add "sources_list" "fail" "sources_unreadable" "$SOURCES_FILE could not be parsed"
        elif [[ "$malformed" -gt 0 ]]; then
            debup_doctor_add "sources_list" "fail" "sources_invalid" \
                "$malformed malformed line(s) in $SOURCES_FILE"
        else
            debup_doctor_add "sources_list" "ok" "" "$valid_lines tracked package(s), all lines valid"
        fi
    fi

    local catalog_path="${SCRIPT_DIR}/../share/debup/curated_db.txt"
    if [[ ! -r "$catalog_path" ]]; then
        debup_doctor_add "catalog" "fail" "catalog_unreadable" "curated catalog file is missing or unreadable"
    else
        local catalog_out="" catalog_err="" catalog_err_file="" catalog_rc=0
        catalog_out="$(mktemp "${TEMP_DIR}/debup-doctor-catalog.XXXXXX")"
        catalog_err_file="$(mktemp "${TEMP_DIR}/debup-doctor-catalog-err.XXXXXX")"
        catalog_scan "$catalog_path" "" > "$catalog_out" 2> "$catalog_err_file" || catalog_rc=$?
        if [[ "$catalog_rc" -eq 2 ]]; then
            debup_doctor_add "catalog" "fail" "catalog_unreadable" "curated catalog file could not be read"
        elif [[ "$catalog_rc" -ne 0 ]]; then
            local catalog_count=""
            catalog_count="$(wc -l < "$catalog_err_file" | tr -d ' ')"
            catalog_err="$(head -n 1 "$catalog_err_file")"
            debup_doctor_add "catalog" "fail" "catalog_invalid" \
                "$catalog_count invalid catalog line(s); first: $catalog_err"
        else
            local catalog_count=""
            catalog_count="$(wc -l < "$catalog_out" | tr -d ' ')"
            debup_doctor_add "catalog" "ok" "" "$catalog_count curated entries, all valid"
        fi
        rm -f -- "$catalog_out" "$catalog_err_file"
    fi

    if debup_quota_fetch; then
        debup_doctor_add "github_api" "ok" "" "quota remaining $GH_REM/$GH_LIMIT"
    else
        debup_doctor_add "github_api" "skipped" "github_api_unavailable" \
            "quota endpoint unreachable (offline or API error); quota was not verified"
    fi

    if [[ ! -e "$HISTORY_FILE" ]]; then
        debup_doctor_add "history" "ok" "" "no history recorded yet"
    elif [[ -L "$HISTORY_FILE" ]]; then
        debup_doctor_add "history" "fail" "history_unreadable" "$HISTORY_FILE is a symlink"
    elif ! debup_history_scan; then
        debup_doctor_add "history" "fail" "history_unreadable" "$HISTORY_SCAN_ERROR"
    elif [[ "$HISTORY_CORRUPT_COUNT" -gt 0 ]]; then
        debup_doctor_add "history" "fail" "history_corrupt_lines" \
            "$HISTORY_CORRUPT_COUNT corrupted line(s) (first at line $HISTORY_FIRST_CORRUPT_LINE)"
    else
        local hist_count="" last_fail=""
        hist_count="$(jq 'length' <<< "$HISTORY_ENTRIES_JSON")"
        last_fail="$(jq -r 'map(select(.success == false)) | last // empty | "\(.action) \(.package) (\(.error // "failed"))"' <<< "$HISTORY_ENTRIES_JSON")"
        if [[ -n "$last_fail" ]]; then
            debup_doctor_add "history" "warn" "" "$hist_count entries; last failure: $last_fail"
        else
            debup_doctor_add "history" "ok" "" "$hist_count entries, no failures"
        fi
        local hist_mode=""
        hist_mode="$(stat -c %a "$HISTORY_FILE" 2>/dev/null || true)"
        if [[ -n "$hist_mode" && "$hist_mode" != "600" ]]; then
            debup_doctor_add "history_permissions" "warn" "history_permissions" \
                "history mode is $hist_mode; the next write tightens it to 0600"
        fi
    fi

    debup_plan_prune_expired
    if [[ -e "$PLAN_DIR" && ( ! -d "$PLAN_DIR" || ! -r "$PLAN_DIR" || ! -x "$PLAN_DIR" ) ]]; then
        debup_doctor_add "transaction_plans" "fail" "plans_unreadable" "$PLAN_DIR is not an accessible directory"
    else
        local plan_count=0
        if [[ -d "$PLAN_DIR" ]]; then
            plan_count="$(find "$PLAN_DIR" -maxdepth 1 -name '*.json' 2>/dev/null | wc -l | tr -d ' ')"
        fi
        debup_doctor_add "transaction_plans" "ok" "" "$plan_count pending plan(s)"
    fi
}

debup_doctor_errors_json() {
    jq -s -c '
        [ .[]
          | select(.status == "fail" or .status == "skipped")
          | {source: "doctor", code: (.code // ("check_" + .name)), message: (.name + ": " + .detail)} ]
    ' "$DEBUP_DOCTOR_FILE"
}

debup_doctor_return_code() {
    if jq -s -e 'all(.[]; .status != "fail" and .status != "skipped")' "$DEBUP_DOCTOR_FILE" >/dev/null 2>&1; then
        return 0
    fi
    return 1
}

debup_doctor_text() {
    debup_doctor_collect || return 1
    echo -e "${BLUE}---------------------------------------${NC}"
    printf "${BLUE}::${NC} ${BOLD}Debup doctor${NC}\n"
    local line_name="" line_status="" line_code="" line_detail=""
    while IFS=$'\t' read -r line_name line_status line_code line_detail; do
        case "$line_status" in
            ok) printf '  %s %s: %s\n' "${GREEN}[OK]${NC}" "$line_name" "$line_detail" ;;
            warn) printf '  %s %s: %s\n' "${YELLOW}[WARN]${NC}" "$line_name" "$line_detail" ;;
            skipped) printf '  %s %s [%s]: %s\n' "${GRAY}[SKIP]${NC}" "$line_name" "$line_code" "$line_detail" ;;
            *) printf '  %s %s [%s]: %s\n' "${RED}[FAIL]${NC}" "$line_name" "$line_code" "$line_detail" ;;
        esac
    done < <(jq -r '[.name, .status, (.code // ""), .detail] | @tsv' "$DEBUP_DOCTOR_FILE")
    echo -e "${BLUE}---------------------------------------${NC}"
    local failed=0
    debup_doctor_return_code || failed=1
    rm -f -- "$DEBUP_DOCTOR_FILE"
    return "$failed"
}

debup_doctor_json() {
    debup_doctor_collect || return 1
    local checks_json="[]" errors_json="[]" complete_json=false
    checks_json="$(jq -s -c '.' "$DEBUP_DOCTOR_FILE")"
    errors_json="$(debup_doctor_errors_json)"
    if debup_doctor_return_code; then
        complete_json=true
    fi
    rm -f -- "$DEBUP_DOCTOR_FILE"
    jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" --argjson checks "$checks_json" \
        --argjson errors "$errors_json" --argjson complete "$complete_json" \
        '{schema: $schema, command: "doctor", checks: $checks, errors: $errors, complete: $complete}'
    [[ "$complete_json" == "true" ]]
}

debup_undo_proposal() {
    UNDO_ENTRY_JSON=""
    UNDO_TAG=""
    [[ -f "$HISTORY_FILE" ]] || return 1
    UNDO_ENTRY_JSON="$(jq -R -s -c 'split("\n") | map(select(length > 0) | try fromjson catch empty) | map(select(.success == true and .old_version != null)) | last // empty' "$HISTORY_FILE" 2>/dev/null)"
    [[ -n "$UNDO_ENTRY_JSON" ]] || return 1
    local repo="" old_version="" package_name=""
    repo="$(jq -r '.repo // empty' <<< "$UNDO_ENTRY_JSON")"
    old_version="$(jq -r '.old_version // empty' <<< "$UNDO_ENTRY_JSON")"
    package_name="$(jq -r '.package // empty' <<< "$UNDO_ENTRY_JSON")"
    [[ -n "$repo" && -n "$old_version" ]] || return 2
    local candidate=""
    for candidate in "v$old_version" "$old_version"; do
        local encoded="" fetch_status=0 probe=""
        encoded="$(printf '%s' "$candidate" | jq -sRr @uri 2>/dev/null)" || encoded=""
        [[ -n "$encoded" ]] || continue
        probe="$(fetch_github_api "repos/${repo}/releases/tags/${encoded}" 15 2>/dev/null)" || fetch_status=$?
        if [[ "$fetch_status" -eq 0 && -n "$probe" ]]; then
            UNDO_TAG="$candidate"
            return 0
        fi
    done
    return 3
}

debup_undo_apply_common() {
    local package_name="" repo=""
    package_name="$(jq -r '.package' <<< "$UNDO_ENTRY_JSON")"
    repo="$(jq -r '.repo' <<< "$UNDO_ENTRY_JSON")"
    debup_tx_build_github_install_plan "${repo}@${UNDO_TAG}" "$package_name" "true" || return 1
    local plan_id="$TXN_ID"
    debup_tx_apply_install_plan "$plan_id"
}

debup_undo_text() {
    local mode="none" arg
    [[ "$DRY_RUN" == "true" ]] && mode="dry"
    for arg in "$@"; do
        case "$arg" in
            --dry-run|-d) mode="dry" ;;
            --apply) mode="apply" ;;
            *)
                echo -e "${RED}Usage: dbp undo [--dry-run|--apply]${NC}" >&2
                return 2
                ;;
        esac
    done
    if [[ "$mode" == "none" ]]; then
        echo -e "${RED}Undo needs --dry-run to propose or --apply to confirm; run dbp history to review past transactions.${NC}" >&2
        return 2
    fi
    debup_undo_proposal
    local rc=$?
    if [[ "$rc" -eq 1 ]]; then
        echo -e "${YELLOW}No successful transaction with a previous version to undo.${NC}"
        return 1
    fi
    if [[ "$rc" -eq 2 ]]; then
        echo -e "${YELLOW}The last successful transaction has no GitHub release to reinstall (APT downgrades are not supported).${NC}"
        return 1
    fi
    if [[ "$rc" -ne 0 ]]; then
        echo -e "${RED}Could not verify a previous release for undo.${NC}" >&2
        return 1
    fi
    local package_name="" repo="" old_version="" current_version=""
    package_name="$(jq -r '.package' <<< "$UNDO_ENTRY_JSON")"
    repo="$(jq -r '.repo' <<< "$UNDO_ENTRY_JSON")"
    old_version="$(jq -r '.old_version' <<< "$UNDO_ENTRY_JSON")"
    current_version="$(debup_json_installed_version "$package_name")"
    echo -e "${BLUE}---------------------------------------${NC}"
    if [[ "$mode" == "dry" ]]; then
        printf "${BLUE}::${NC} ${BOLD}Undo proposal (dry-run, nothing applied)${NC}\n"
    else
        printf "${BLUE}::${NC} ${BOLD}Undo proposal${NC}\n"
    fi
    printf '  Reinstall %s %s from %s (tag %s)\n' "$package_name" "$old_version" "$repo" "$UNDO_TAG"
    printf '  Currently installed: %s\n' "${current_version:-not installed}"
    if [[ "$mode" == "dry" ]]; then
        echo -e "  Apply it later with: dbp undo --apply"
    else
        local confirm=""
        prompt_read confirm "  Apply this undo? [y/N]: " || confirm="n"
        if [[ ! "$confirm" =~ ^[oOyY]$ ]]; then
            echo -e "${RED}${MSG_OP_CANCELED}${NC}"
            return 3
        fi
        if debup_undo_apply_common; then
            echo -e "${GREEN}✔ Undo applied: ${package_name} ${old_version} restored.${NC}"
            return 0
        fi
        echo -e "${RED}✖ Undo failed: ${TXN_ERROR:-apply failed}${NC}" >&2
        return 1
    fi
    echo -e "${BLUE}---------------------------------------${NC}"
}

debup_undo_json() {
    local mode="none" arg
    [[ "$DRY_RUN" == "true" ]] && mode="dry"
    for arg in "$@"; do
        case "$arg" in
            --dry-run|-d) mode="dry" ;;
            --apply) mode="apply" ;;
            *)
                debup_json_unsupported "undo"
                return 2
                ;;
        esac
    done
    if [[ "$mode" == "none" ]]; then
        debup_json_unsupported "undo"
        return 2
    fi
    debup_undo_proposal
    local rc=$?
    if [[ "$rc" -eq 1 ]]; then
        jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" \
            '{schema: $schema, command: "undo", proposal: null, limitations: ["no_previous_transaction"], errors: [], complete: true}'
        return 1
    fi
    if [[ "$rc" -eq 2 ]]; then
        jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" \
            '{schema: $schema, command: "undo", proposal: null, limitations: ["apt_downgrade_not_supported"], errors: [], complete: true}'
        return 1
    fi
    if [[ "$rc" -ne 0 ]]; then
        jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" \
            '{schema: $schema, command: "undo", proposal: null, limitations: ["previous_release_not_found"], errors: [{source: "github", message: "no GitHub release tag matches the previous version"}], complete: false}'
        return 1
    fi
    local package_name="" repo="" old_version="" current_version=""
    package_name="$(jq -r '.package' <<< "$UNDO_ENTRY_JSON")"
    repo="$(jq -r '.repo' <<< "$UNDO_ENTRY_JSON")"
    old_version="$(jq -r '.old_version' <<< "$UNDO_ENTRY_JSON")"
    current_version="$(debup_json_installed_version "$package_name")"
    if [[ "$mode" == "apply" ]]; then
        if ! debup_undo_apply_common; then
            jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" --arg message "${TXN_ERROR:-undo apply failed}" --arg code "${TXN_ERROR_CODE:-internal}" \
                --arg package "$package_name" --arg repo "$repo" --arg tag "$UNDO_TAG" --arg old "$old_version" \
                '{schema: $schema, command: "undo", action: "apply", applied: false,
                  proposal: {action: "reinstall", package: $package, repo: $repo, tag: $tag, from_version: $old},
                  errors: [{source: "debup", message: $message, code: $code}], complete: false}'
            return 1
        fi
        jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" --arg package "$package_name" --arg repo "$repo" \
            --arg tag "$UNDO_TAG" --arg old "$old_version" --arg current "$current_version" --arg transaction_id "$TXN_ID" \
            '{schema: $schema, command: "undo", action: "apply", applied: true, transaction_id: $transaction_id,
              proposal: {action: "reinstall", package: $package, repo: $repo, tag: $tag,
                         from_version: $old, current_version: (if $current == "" then null else $current end)},
              limitations: [], errors: [], complete: true}'
        return 0
    fi
    jq -cn --argjson schema "$DEBUP_JSON_SCHEMA" --arg package "$package_name" --arg repo "$repo" \
        --arg tag "$UNDO_TAG" --arg old "$old_version" --arg current "$current_version" \
        '{schema: $schema, command: "undo",
          proposal: {action: "reinstall", package: $package, repo: $repo, tag: $tag,
                     from_version: $old, current_version: (if $current == "" then null else $current end)},
          limitations: [], errors: [], complete: true}'
}


