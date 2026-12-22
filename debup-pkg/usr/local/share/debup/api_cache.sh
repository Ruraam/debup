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

# auth.sh replaces this with the token-safe implementation; tests and early
# startup paths that source the cache helper alone still get a plain curl.
if ! declare -F debup_curl >/dev/null 2>&1; then
    debup_curl() { curl "$@"; }
fi

fetch_github_api() {
    local endpoint="${1:-}"
    local ttl="${2:-30}"
    local cache_key cache_file cache_root tmp_file cache_enabled=false
    local tmp_err_file headers_file="" etag_file="" etag_value="" http_code="" curl_status=0 curl_error="" api_message=""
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
    headers_file="${tmp_file}.headers"
    # No curl -f: the HTTP status is captured with -w and judged below, so a
    # plain 404 (repository without releases) stays distinguishable from a
    # genuine API failure. --retry still retries transient errors (timeouts,
    # 408/429/5xx) exactly as before. curl's own diagnostics go to a scratch
    # file so they are reported once, concisely, and never leak into the
    # JSON captured on stdout by callers. When a stale cached response has
    # a stored ETag, the request is conditional: a 304 answer (which GitHub
    # does not charge against the rate limit) revalidates the cache
    # without downloading the body again.
    curl_args=(-sSL --proto '=https' --proto-redir '=https' --max-redirs 10 --connect-timeout 10 --max-time 25 --retry 2 --retry-delay 1)
    if [[ "$cache_enabled" == true ]]; then
        etag_file="${cache_file}.etag"
        if [[ -f "$etag_file" && ! -L "$etag_file" && -s "$etag_file" ]]; then
            etag_value="$(head -n 1 "$etag_file" | tr -d '\r')"
            if [[ "$etag_value" =~ ^(W/)?\"[^\"]*\"$ ]]; then
                curl_args+=(-H "If-None-Match: $etag_value")
            else
                etag_value=""
            fi
        fi
    fi
    http_code=$(debup_curl "${curl_args[@]}" \
        -H "Accept: application/vnd.github+json" \
        -H "User-Agent: debup-tool" \
        -D "$headers_file" \
        -o "$tmp_file" -w '%{http_code}' "https://api.github.com/${endpoint}" 2>"$tmp_err_file") || curl_status=$?

    if [ "$curl_status" -ne 0 ]; then
        curl_error=$(head -n 1 "$tmp_err_file" 2>/dev/null) || curl_error=""
        rm -f -- "$tmp_err_file" "$tmp_file" "$headers_file"
        printf 'GitHub API request failed (%s); stale cached data will not be used.\n' "${curl_error:-curl error $curl_status}" >&2
        return 1
    fi
    rm -f -- "$tmp_err_file"

    if [ "$http_code" = "404" ]; then
        if [[ "$cache_enabled" == true && -n "$etag_file" ]]; then
            rm -f -- "$etag_file"
        fi
        rm -f -- "$tmp_file" "$headers_file"
        return "$DEBUP_GITHUB_NOT_FOUND_RC"
    fi

    if [ "$http_code" = "304" ]; then
        rm -f -- "$tmp_file" "$headers_file"
        if [[ "$cache_enabled" == true && -f "$cache_file" && ! -L "$cache_file" && -s "$cache_file" ]] &&
           jq -e 'type == "object"' "$cache_file" >/dev/null 2>&1; then
            touch -- "$cache_file" 2>/dev/null || true
            cat -- "$cache_file"
            return $?
        fi
        printf 'GitHub API returned 304 without a cached response.\n' >&2
        return 1
    fi

    if [ "$http_code" != "200" ]; then
        api_message=$(jq -r '.message // empty' "$tmp_file" 2>/dev/null) || api_message=""
        rm -f -- "$tmp_file" "$headers_file"
        if [ -n "$api_message" ]; then
            printf 'GitHub API request failed (HTTP %s: %s); stale cached data will not be used.\n' "$http_code" "$api_message" >&2
        else
            printf 'GitHub API request failed (HTTP %s); stale cached data will not be used.\n' "$http_code" >&2
        fi
        return 1
    fi

    if ! jq -e 'type == "object"' "$tmp_file" >/dev/null 2>&1; then
        rm -f -- "$tmp_file" "$headers_file"
        printf 'GitHub API returned an invalid JSON object.\n' >&2
        return 1
    fi

    if [[ "$cache_enabled" == true ]]; then
        if ! mv -f -- "$tmp_file" "$cache_file"; then
            rm -f -- "$tmp_file" "$headers_file"
            printf 'Unable to atomically update the GitHub API cache.\n' >&2
            return 1
        fi
        chmod 600 -- "$cache_file" || {
            rm -f -- "$headers_file"
            printf 'Unable to secure the GitHub API cache file permissions.\n' >&2
            return 1
        }
        local new_etag=""
        new_etag="$(grep -i '^etag:' "$headers_file" 2>/dev/null | tail -n 1 | cut -d' ' -f2- | tr -d '\r')" || new_etag=""
        if [[ "$new_etag" =~ ^(W/)?\"[^\"]*\"$ ]]; then
            local etag_tmp=""
            etag_tmp="$(mktemp "${cache_root}/.etag.XXXXXX")" && printf '%s\n' "$new_etag" > "$etag_tmp" &&
                chmod 600 -- "$etag_tmp" && mv -f -- "$etag_tmp" "$etag_file" || true
        else
            rm -f -- "$etag_file"
        fi
        rm -f -- "$headers_file"
        cat -- "$cache_file"
    else
        cat -- "$tmp_file"
        local output_status=$?
        rm -f -- "$tmp_file" "$headers_file"
        return "$output_status"
    fi
}
