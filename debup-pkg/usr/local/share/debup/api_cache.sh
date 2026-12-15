#!/usr/bin/env bash
#
# GitHub API cache with atomic writes and fail-closed network handling.
#

# Exit code returned by fetch_github_api when GitHub answers HTTP 404.
# Callers capture the function through $(...) (a subshell), so this status
# cannot travel through a global variable: it is recovered from the exit
# code. A 404 on repos/<owner>/<repo>/releases/latest simply means that
# the repository has no releases; it is not an API failure and callers
# that probe many repositories (search) must not report it as one.
DEBUP_GITHUB_NOT_FOUND_RC=44

fetch_github_api() {
    local endpoint="${1:-}"
    local ttl="${2:-30}"
    local cache_key cache_file cache_root tmp_file cache_enabled=false
    local tmp_err_file http_code="" curl_status=0 curl_error="" api_message=""
    local -a curl_args=()

    [[ -n "$endpoint" ]] || {
        printf 'GitHub API endpoint is empty.\n' >&2
        return 1
    }
    [[ "$ttl" =~ ^[0-9]+$ ]] || {
        printf 'GitHub API cache TTL must be a non-negative integer.\n' >&2
        return 1
    }

    endpoint="${endpoint#https://api.github.com/}"
    endpoint="${endpoint#/}"
    local endpoint_pattern="^[A-Za-z0-9._~/?=&%+-]+$"
    [[ "$endpoint" =~ $endpoint_pattern && "$endpoint" != ../* && "$endpoint" != */../* && "$endpoint" != */.. ]] || {
        printf 'GitHub API endpoint contains unsupported characters.\n' >&2
        return 1
    }

    cache_root="${CACHE_API_DIR:-}"
    if [[ "${DRY_RUN:-false}" != "true" && -n "$cache_root" ]]; then
        if [[ -d "$cache_root" && ! -L "$cache_root" && -O "$cache_root" ]]; then
            if chmod 700 -- "$cache_root"; then
                cache_enabled=true
            fi
        elif [[ ! -e "$cache_root" ]] && install -d -m 700 -- "$cache_root" &&
             [[ -d "$cache_root" && ! -L "$cache_root" && -O "$cache_root" ]]; then
            cache_enabled=true
        fi
        if [[ "$cache_enabled" == true ]]; then
            cache_key=$(printf '%s' "$endpoint" | sha256sum) || return 1
            cache_key="${cache_key%% *}"
            cache_file="${cache_root}/${cache_key}.json"
        fi
    fi

    if [[ "$cache_enabled" == true && -f "$cache_file" && ! -L "$cache_file" && -s "$cache_file" ]] &&
       find "$cache_file" -mmin "-$ttl" -print -quit 2>/dev/null | grep -q .; then
        if jq -e 'type == "object"' "$cache_file" >/dev/null 2>&1; then
            cat -- "$cache_file"
            return $?
        fi
    fi

    if [[ "$cache_enabled" == true ]]; then
        tmp_file=$(mktemp "${cache_root}/.api.XXXXXX") || {
            printf 'Unable to create a temporary GitHub API cache file.\n' >&2
            return 1
        }
    else
        tmp_file=$(mktemp "${TEMP_DIR:-/tmp}/debup-api.XXXXXX") || return 1
    fi

    tmp_err_file="${tmp_file}.err"
    # No curl -f: the HTTP status is captured with -w and judged below, so a
    # plain 404 (repository without releases) stays distinguishable from a
    # genuine API failure. --retry still retries transient errors (timeouts,
    # 408/429/5xx) exactly as before. curl's own diagnostics go to a scratch
    # file so they are reported once, concisely, and never leak into the
    # JSON captured on stdout by callers.
    curl_args=(-sSL --proto '=https' --proto-redir '=https' --max-redirs 10 --connect-timeout 10 --max-time 25 --retry 2 --retry-delay 1)
    http_code=$(curl "${curl_args[@]}" "${AUTH_HEADER[@]}" \
        -H "Accept: application/vnd.github+json" \
        -H "User-Agent: debup-tool" \
        -o "$tmp_file" -w '%{http_code}' "https://api.github.com/${endpoint}" 2>"$tmp_err_file") || curl_status=$?

    if [ "$curl_status" -ne 0 ]; then
        curl_error=$(head -n 1 "$tmp_err_file" 2>/dev/null) || curl_error=""
        rm -f -- "$tmp_err_file" "$tmp_file"
        printf 'GitHub API request failed (%s); stale cached data will not be used.\n' "${curl_error:-curl error $curl_status}" >&2
        return 1
    fi
    rm -f -- "$tmp_err_file"

    if [ "$http_code" = "404" ]; then
        rm -f -- "$tmp_file"
        return "$DEBUP_GITHUB_NOT_FOUND_RC"
    fi

    if [ "$http_code" != "200" ]; then
        api_message=$(jq -r '.message // empty' "$tmp_file" 2>/dev/null) || api_message=""
        rm -f -- "$tmp_file"
        if [ -n "$api_message" ]; then
            printf 'GitHub API request failed (HTTP %s: %s); stale cached data will not be used.\n' "$http_code" "$api_message" >&2
        else
            printf 'GitHub API request failed (HTTP %s); stale cached data will not be used.\n' "$http_code" >&2
        fi
        return 1
    fi

    if ! jq -e 'type == "object"' "$tmp_file" >/dev/null 2>&1; then
        rm -f -- "$tmp_file"
        printf 'GitHub API returned an invalid JSON object.\n' >&2
        return 1
    fi

    if [[ "$cache_enabled" == true ]]; then
        if ! mv -f -- "$tmp_file" "$cache_file"; then
            rm -f -- "$tmp_file"
            printf 'Unable to atomically update the GitHub API cache.\n' >&2
            return 1
        fi
        chmod 600 -- "$cache_file" || {
            printf 'Unable to secure the GitHub API cache file permissions.\n' >&2
            return 1
        }
        cat -- "$cache_file"
    else
        cat -- "$tmp_file"
        local output_status=$?
        rm -f -- "$tmp_file"
        return "$output_status"
    fi
}
