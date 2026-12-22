#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
umask 022

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORKFLOW_DIR="${ROOT_DIR}/.github/workflows"

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

workflows=(
    "${WORKFLOW_DIR}/apt-repo.yml"
    "${WORKFLOW_DIR}/installer-validation.yml"
    "${WORKFLOW_DIR}/release-deb.yml"
    "${WORKFLOW_DIR}/sync-catalog.yml"
)

for workflow in "${workflows[@]}"; do
    name="$(basename "$workflow")"
    [[ -f "$workflow" ]] || fail "missing workflow $name"
    if grep -Eq '^permissions:' "$workflow"; then
        fail "$name declares workflow-level permissions instead of per-job permissions"
    fi
    while IFS= read -r line; do
        [[ "$line" =~ uses: ]] || continue
        [[ "$line" =~ uses:[[:space:]]*([^[:space:]]+)([[:space:]]*#[[:space:]]*(.*))?$ ]] ||
            fail "$name has an unparseable uses line: $line"
        ref="${BASH_REMATCH[1]}"
        comment="${BASH_REMATCH[3]:-}"
        [[ "$ref" == ./* ]] && continue
        [[ "$ref" == *@* ]] || fail "$name uses an action without a ref: $ref"
        sha="${ref##*@}"
        [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || fail "$name uses a mutable action ref: $ref"
        [[ "$comment" =~ ^v[0-9]+(\.[0-9]+)*([[:space:]].*)?$ ]] ||
            fail "$name does not document the readable version next to $sha"
    done < "$workflow"

    awk '
        /^jobs:/ { in_jobs = 1; next }
        !in_jobs { next }
        /^  [A-Za-z0-9_-]+:$/ {
            if (job != "" && !perm) { printf "%s\n", job; bad = 1 }
            job = $1
            sub(/:$/, "", job)
            perm = 0
            next
        }
        /^    permissions:/ { perm = 1 }
        END {
            if (job != "" && !perm) { printf "%s\n", job; bad = 1 }
            exit bad
        }
    ' "$workflow" > "${workflow}.unpermitted" || {
        fail "$name has a job without its own permissions: $(cat "${workflow}.unpermitted")"
    }
    rm -f -- "${workflow}.unpermitted"
done

if grep -q 'contents: write' "${WORKFLOW_DIR}/installer-validation.yml"; then
    fail "a test job still has contents: write"
fi
grep -q 'contents: write' "${WORKFLOW_DIR}/release-deb.yml" ||
    fail "the release job lost the contents: write it needs to publish"
awk '
    /^  publish-apt-repo:/ { job = 1 }
    job && /^    permissions:/ { perm = 1 }
    job && /^    if:/ { exit }
    END { exit !(job && perm) }
' "${WORKFLOW_DIR}/release-deb.yml" || fail "the APT publishing job has no permissions block"
awk '
    /^  build-and-deploy:/ { job = 1 }
    job && /^    permissions:/ { perm = 1 }
    job && /^    environment:/ { exit }
    END { exit !(job && perm) }
' "${WORKFLOW_DIR}/apt-repo.yml" || fail "the APT repository job has no permissions block"

grep -Fq '## Updating an action pin' "${ROOT_DIR}/docs/SUPPLY-CHAIN.md" ||
    fail "the action pin update procedure is not documented"

printf 'PASS: every action is pinned by SHA with a readable version, permissions are per job, and the pin procedure is documented\n'
