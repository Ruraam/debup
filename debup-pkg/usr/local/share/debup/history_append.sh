#!/usr/bin/env bash
#
# Atomic, monotonic append to the JSON-Lines transaction history.
#
# Invoked as: history_append.sh <history-file> (one compact JSON object on
# stdin). The append serializes on the history file itself; it never touches
# the Debup mutation lock, so callers that already hold that lock cannot
# deadlock. The last issued identifier is kept in <history-file>.id so ids
# stay strictly monotonic even when trailing lines are deleted or corrupted.
#

set -u

HISTORY_FILE="${1:-}"
if [[ -z "$HISTORY_FILE" ]]; then
    printf 'history_append: missing history file\n' >&2
    exit 2
fi

entry=""
IFS= read -r entry || [[ -n "$entry" ]] || {
    printf 'history_append: empty history entry\n' >&2
    exit 2
}
# Refuse to smuggle a second line or raw control bytes into the journal.
if [[ "$entry" == *$'\n'* || "$entry" == *$'\r'* ]]; then
    printf 'history_append: history entry must be one line\n' >&2
    exit 2
fi
if ! jq -e 'type == "object"' >/dev/null 2>&1 <<< "$entry"; then
    printf 'history_append: history entry is not a JSON object\n' >&2
    exit 2
fi

umask 077

exec 9>>"$HISTORY_FILE" || {
    printf 'history_append: cannot open %s\n' "$HISTORY_FILE" >&2
    exit 1
}
flock -x 9 || {
    printf 'history_append: cannot lock %s\n' "$HISTORY_FILE" >&2
    exit 1
}

# A previous writer may have been interrupted without its final newline.
if [[ -s "$HISTORY_FILE" ]]; then
    last_byte="$(tail -c 1 -- "$HISTORY_FILE" | od -An -tx1 | tr -d ' \n')"
    if [[ "$last_byte" != "0a" ]]; then
        printf '\n' >&9 || exit 1
    fi
fi

max_id="$(jq -R -s '
    split("\n")
    | map(select(length > 0) | try fromjson catch empty)
    | map(.id? // empty)
    | map(select(type == "number" and . >= 0))
    | max // 0
' "$HISTORY_FILE" 2>/dev/null)" || max_id=0
[[ "$max_id" =~ ^[0-9]+$ ]] || max_id=0

counter_file="${HISTORY_FILE}.id"
counter=0
if [[ -f "$counter_file" && ! -L "$counter_file" ]]; then
    counter="$(head -n 1 "$counter_file" 2>/dev/null | tr -d ' \r')" || counter=0
    [[ "$counter" =~ ^[0-9]+$ ]] || counter=0
fi
if [[ "$counter" -lt "$max_id" ]]; then
    counter="$max_id"
fi
next_id=$((counter + 1))

printf '%s\n' "$next_id" > "$counter_file" || {
    printf 'history_append: cannot persist the history id counter\n' >&2
    exit 1
}
chmod 0600 -- "$counter_file" 2>/dev/null || true

entry_with_id="$(jq -c --argjson id "$next_id" '.id = $id' <<< "$entry")" || {
    printf 'history_append: cannot stamp the history id\n' >&2
    exit 1
}
printf '%s\n' "$entry_with_id" >&9 || {
    printf 'history_append: cannot append to %s\n' "$HISTORY_FILE" >&2
    exit 1
}

flock -u 9
exec 9>&-
exit 0
