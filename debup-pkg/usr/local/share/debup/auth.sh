#!/usr/bin/env bash
#
# GitHub authentication loading for debup.
#
# Reads the token from the environment, then the per-user file, then the
# system config file (in that order, exactly as dbp 4.x always did).
# Populates AUTH_HEADER for curl callers. The token itself is never
# printed by any code path.
#

USER_TOKEN_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/debup/token"
if [ -z "${GITHUB_TOKEN:-}" ]; then
    if [ -f "$USER_TOKEN_FILE" ]; then
        GITHUB_TOKEN=$(tr -d '[:space:]' < "$USER_TOKEN_FILE")
    elif [ -f "$CONF_DIR/debup.conf" ]; then
        GITHUB_TOKEN=$(grep -E '^GITHUB_TOKEN=' "$CONF_DIR/debup.conf" | cut -d'=' -f2- | tr -d '"'\''[:space:]')
    fi
fi

AUTH_HEADER=()
if [ -n "${GITHUB_TOKEN:-}" ]; then
    AUTH_HEADER=(-H "Authorization: Bearer $GITHUB_TOKEN")
fi
