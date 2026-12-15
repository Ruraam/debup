#!/usr/bin/env bash
#
# JSON emission helpers for dbp's versioned machine-readable mode.
# Everything here writes only JSON values to stdout; diagnostics belong
# on stderr or in the envelope's errors array. No tokens are ever emitted.
#

# Schema version of the JSON API (see docs/JSON-API.md).
DEBUP_JSON_SCHEMA=1

json_string() {
    jq -cn --arg v "${1-}" '$v' 2>/dev/null || printf 'null'
}

json_string_or_null() {
    if [[ -z "${1-}" ]]; then
        printf 'null'
    else
        json_string "$1"
    fi
}

json_number_or_null() {
    case "${1-}" in
        ''|*[!0-9]*)
            printf 'null'
            ;;
        *)
            printf '%s' "$1"
            ;;
    esac
}

json_bool() {
    if [[ "${1:-false}" == "true" ]]; then
        printf 'true'
    else
        printf 'false'
    fi
}
