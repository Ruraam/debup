#!/usr/bin/env bash
#
# GitHub authentication loading for debup.
#
# Reads the token from the environment, then the per-user file, then the
# system config file (in that order, exactly as dbp 4.x always did).
# Token files must be non-symlinks owned by the effective user with no
# group/other permission bits; an unsafe source is refused with a named
# cause. Anonymous use after such a refusal requires an explicit
# DEBUP_ALLOW_ANONYMOUS=1.
#
# The token is never put in a process argument list: debup_curl feeds the
# Authorization header to curl through --config on stdin.
#

USER_TOKEN_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/debup/token"
DEBUP_AUTH_ERROR=""
DEBUP_AUTH_ERROR_CODE=""

debup_auth_fail() {
    DEBUP_AUTH_ERROR_CODE="$1"
    DEBUP_AUTH_ERROR="$2"
    printf "${MSG_TOKEN_REFUSED:-✖ GitHub token refused (%s): %s}\n" "$1" "$2" >&2
    return 1
}

debup_auth_validate_token() {
    local xtrace=false ok=true
    case $- in *x*) xtrace=true; set +x ;; esac
    [[ -n "${GITHUB_TOKEN:-}" && "$GITHUB_TOKEN" =~ ^[A-Za-z0-9_]+$ ]] || ok=false
    [[ "$xtrace" == "false" ]] || set -x
    [[ "$ok" == "true" ]]
}

# A token source must be a regular file, not a symlink, owned by the
# effective user, with no group/other bits (0600 or stricter).
debup_auth_check_file() {
    local file="$1" owner="" mode=""

    [[ ! -L "$file" ]] || { debup_auth_fail "token_file_symlink" "$file is a symlink"; return 1; }
    [[ -f "$file" ]] || { debup_auth_fail "token_file_invalid" "$file is not a regular file"; return 1; }
    owner="$(stat -c %u "$file" 2>/dev/null)" ||
        { debup_auth_fail "token_file_unreadable" "cannot stat $file"; return 1; }
    [[ "$owner" == "$EUID" ]] ||
        { debup_auth_fail "token_file_owner" "$file is owned by uid $owner, not the effective uid $EUID"; return 1; }
    mode="$(stat -c %a "$file" 2>/dev/null)" ||
        { debup_auth_fail "token_file_unreadable" "cannot stat $file"; return 1; }
    (( (8#$mode & 077) == 0 )) ||
        { debup_auth_fail "token_file_permissions" "$file has mode $mode; 0600 or stricter is required"; return 1; }
    [[ -r "$file" ]] || { debup_auth_fail "token_file_unreadable" "$file is not readable"; return 1; }
    return 0
}

debup_auth_load() {
    GITHUB_TOKEN="${GITHUB_TOKEN:-}"
    if [[ -n "$GITHUB_TOKEN" ]]; then
        debup_auth_validate_token ||
            { debup_auth_fail "token_invalid_format" "GITHUB_TOKEN contains characters outside [A-Za-z0-9_]"; return 1; }
        return 0
    fi
    if [[ -e "$USER_TOKEN_FILE" || -L "$USER_TOKEN_FILE" ]]; then
        debup_auth_check_file "$USER_TOKEN_FILE" || return 1
        GITHUB_TOKEN=$(tr -d '[:space:]' < "$USER_TOKEN_FILE")
    elif [[ -f "$CONF_DIR/debup.conf" && -r "$CONF_DIR/debup.conf" ]]; then
        debup_auth_check_file "$CONF_DIR/debup.conf" || return 1
        GITHUB_TOKEN=$(grep -E '^GITHUB_TOKEN=' "$CONF_DIR/debup.conf" | cut -d'=' -f2- | tr -d '"'\''[:space:]')
    fi
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        debup_auth_validate_token ||
            { debup_auth_fail "token_invalid_format" "stored token contains characters outside [A-Za-z0-9_]"; return 1; }
    fi
    return 0
}

debup_auth_configured() {
    [[ -n "${GITHUB_TOKEN:-}" ]]
}

debup_auth_bootstrap() {
    local xtrace=false rc=0
    case $- in *x*) xtrace=true; set +x ;; esac
    if ! debup_auth_load; then
        if [[ "${DEBUP_ALLOW_ANONYMOUS:-0}" == "1" ]]; then
            printf "${MSG_TOKEN_ANONYMOUS:-⚠ Continuing anonymously because DEBUP_ALLOW_ANONYMOUS=1; the refused token is ignored.}\n" >&2
            GITHUB_TOKEN=""
        else
            rc=1
        fi
    fi
    [[ "$xtrace" == "false" ]] || set -x
    return "$rc"
}

if ! debup_auth_bootstrap; then
    return 1 2>/dev/null || exit 1
fi

# Run curl with the token supplied through a stdin config file. The token
# never appears in argv, and xtrace is suspended around the pipeline so it
# cannot appear in a shell trace either.
debup_curl() {
    local xtrace=false rc=0
    case $- in *x*) xtrace=true; set +x ;; esac
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        printf 'header = "Authorization: Bearer %s"\n' "$GITHUB_TOKEN" | curl --config - "$@" || rc=$?
    else
        curl "$@" || rc=$?
    fi
    [[ "$xtrace" == "false" ]] || set -x
    return "$rc"
}
