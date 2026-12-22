# Debup JSON API (schema version 1)

> **Document status: current** (debup 5.0.0, commit `49e465e`) — see [Document status](DOCUMENT-STATUS.md).

Machine-readable mode for `--json`. It exists so front-ends (for
example DebAI-Launcher) never parse terminal text. Text mode without
`--json` is unchanged.

## Rules

- Exactly one compact JSON object is written to **stdout**. No ANSI
  colour, banners, tables or progress output ever appears there.
- Diagnostics go to **stderr** or into the envelope's `errors` field.
  Tokens and credentials are never emitted in any field.
- Exit codes: `0` complete success; `1` the command ran but
  verification was incomplete (partial data is still emitted and
  flagged); `2` usage error or JSON not supported for that command.
- Every envelope carries `"schema": 1`. Consumers must refuse unknown
  major schema versions and fall back to the text interface of 4.x.
- Additive fields may be added within schema 1; removing or renaming
  fields, or changing their types, requires schema 2.

## Commands in schema 1

| Command | JSON form | Notes |
|---|---|---|
| Search | `dbp --json search <query> [--source all\|apt\|github\|catalog]` | Default `all` = APT + catalog + GitHub. `github` = catalog + generic GitHub. |
| Info | `dbp --json info <owner/repo>` | Latest release + compatible assets. |
| List | `dbp --json list` | Tracked GitHub packages with latest-version probes. |
| Updates | `dbp --json update` (alias `-v`, empty command) | Only available updates; `-d` skips the APT refresh. |
| Stats | `dbp --json stats` | Counts, cache, catalog size, GitHub quota/network. |
| Inspect | `dbp --json inspect <owner/repo>` | Downloads the compatible `.deb` and returns metadata, maintainer scripts and file list. |
| Install (plan) | `dbp --json install <target>` | **Plans only, never applies.** `<target>` is an APT name (historical default), `apt:<name>`, `catalog:<catalog-package>`, or an `owner/repo`. See Transactions below. |
| Install (apply) | `dbp --json install --apply <transaction_id>` | Re-verifies fingerprint/state, then applies. |
| Update one (plan) | `dbp --json update <package>` | Plan for a tracked package's GitHub update. |
| Upgrade (plan/apply) | `dbp --json upgrade [--apply <id>]` | Global plan: APT dist-upgrade simulation + per-package subplans. |
| Remove (plan/apply) | `dbp --json remove <package> [--apply <id>]` | Purge plan with removals list; protected packages refused. |
| Catalog | `dbp --json catalog [--limit <n>]` | Network-free listing of the curated catalog entries (`name`, `repo`, `expected_package`). |
| History | `dbp --json history [show [<id>]] [--limit <n>]` | JSON-Lines journal written by every transaction path. |
| Doctor | `dbp --json doctor` | dpkg audit, locks, sources, catalog, quota, history checks. |
| Undo (dry-run) | `dbp --json undo --dry-run` | Proposal to reinstall the previous GitHub version; never applies. |
| Token / pin / unpin / clean / help | — | Refused with exit 2 and `{"error":"json_not_supported"}`; nothing is executed. |

## Transactions (plan → apply)

Plan commands emit NDJSON stage events on stdout
(`{"event":"stage","stage":"resolving|validating|simulating|plan_ready","transaction_id":…}`),
download and validate the selected `.deb`, run the real APT
simulation, refuse removal plans and protected removals, stage the
package under `/var/lib/debup/plans/<id>.deb`, and persist
`<id>.json` with versions, sources, SHA-256 of the staged file (when
a checksum/publisher file exists it is verified at plan time,
exactly as in text mode), the simulation fingerprint and
`version_from`. The final stdout line is the envelope
`{schema, command, action:"plan", plan:{…}, applied:false,
transaction_id, errors, complete}`.

Targets are resolved once, before planning, and the chosen source is
recorded in the plan as the additive `requested_source` field (`apt`,
`catalog` or `github`; `source_to` remains the execution mechanism,
`apt` or `github`). Without a prefix the historical APT priority is
kept: a plain name is never switched to the catalog. `apt:<name>`
selects APT, `catalog:<catalog-package>` selects exactly that catalog
entry and variant, and `owner/repo` selects GitHub. Any other
`word:` prefix is refused as `unknown_source_prefix`; these two
prefixes are the only additions to the closed B1-1 target validation.
If the requested source cannot satisfy the request, the plan is
refused with its own named cause and there is no fallback to the other
source. Apply executes the source recorded in the plan; it never
resolves the target again.

Apply re-verifies everything before touching the system: plan file
exists, staged file checksum and metadata still match, the installed
version is still `version_from`, and a fresh APT simulation hashes
to the planned fingerprint. Protected/denylisted targets and victims
and APT holds are checked again at apply time. Any drift is refused
with `code:"plan_stale"` and no changes. APT simulations never run
through the elevation helper. Before reporting success, apply checks
its postconditions: an install must end at the plan's `version_to`, a
remove must leave the package absent, and an upgrade relies on each
subplan's install postcondition. A mismatch is
`code:"postcondition_failed"` with `applied:false`, `complete:false`,
a failed history entry and the plan kept for inspection. Applied plans are consumed
(deleted); failed applies keep the plan for inspection. Plans expire
after 24 hours (pruned when a new plan is written and by `doctor`;
loading an expired plan refuses with `code:"plan_expired"`), and a
prepared plan the user abandons can be deleted explicitly with
`dbp --json plan --cancel <transaction_id>`, which removes the plan and
its staged file and answers `{command:"plan", action:"cancel",
cancelled:true, complete:true}` (idempotent). Global
upgrade plans reference per-package subplan ids and apply them
sequentially after the APT phase, each re-verified the same way.
Held packages are listed in the plan's `held_skipped` array, get no
subplan and are counted neither as up to date nor as failures (the
text upgrade prints the same list). The install apply envelope also
carries `repo_from`, `repo_to` and `repo_updated` when reinstalling a
tracked package moves its tracking entry to another repository.
Every applied or failed transaction appends one JSON-Lines entry to
`/var/lib/debup/history.jsonl` (`id, time, action, package, repo,
source, old_version, new_version, success, error`). The journal and its
id counter are 0600 in a 0700 directory; entries are appended atomically
with strictly monotonic ids. `history` envelopes carry `corrupt_lines`
and report corrupted lines in `errors` (`history_corrupt_lines`) with
`complete:false`. A transaction whose history write failed is still
reported as applied (`applied:true`) but carries `history_recorded:false`,
a `history_write_failed` error and `complete:false`: success is never
presented as journaled.

`--dry-run` never applies: on `install|remove|upgrade --apply <id>` it
only loads the plan to validate the id, emits the apply envelope with
`applied:false` and `dry_run:true`, runs no APT re-simulation, makes no
system change and keeps the plan applicable. An unknown id is refused
with `code:"plan_not_found"` and exit 1. On `config set` it validates
the value exactly like a real set but writes nothing; the envelope
reports `applied:false`, `dry_run:true` and the requested `value`.

Plans are validated strictly when loaded, before any APT call: the
action must match the command being applied, the transaction id must
match both the file name and its format, package/repository/source
fields, dpkg versions, SHA-256 fields, removals and upgrade subplans
must all be coherent. GitHub install plans also carry
`expected_package` (the catalog Debian identity) and
`allow_downgrade` (only true for an explicit undo); a tag that is not a
valid dpkg version, or a `version_to` below the release tag, is
refused as `plan_invalid`. Any mismatch is refused with
`code:"plan_invalid"` and the plan is kept for inspection. Plan ids
carry at least 128 bits of randomness. `/var/lib/debup/plans` is
root-owned mode 0700 (a broader existing directory is tightened), and
plan files and staged packages are 0600; `DEBUP_PLAN_DIR` is honoured
only with `DEBUP_TEST_MODE=1`. Plans written by older releases can be
refused as `plan_invalid` after upgrading; they expire after 24 hours
in any case.

## Named refusal codes

Codes are additive within schema 1 and appear in `errors[].code` (the
message carries the human-readable cause):

- `package_identity_mismatch`: the staged `.deb` declares another
  `Package:` than the catalog identity the user selected.
- `package_identity_ambiguous`: a repository has several catalog
  variants and none was named (`catalog:<package>`).
- `variant_asset_missing` / `variant_asset_ambiguous`: no asset, or
  several assets, can be attributed unambiguously to the requested
  variant and architecture.
- `invalid_release_version`: the release tag or target version cannot
  be converted to a valid dpkg version.
- `downgrade_refused`: applying the plan would lower the installed
  version without an explicit undo plan.
- `history_write_failed`: the transaction was applied but its history
  entry could not be written (`history_recorded:false`).

## Search result fields

```json
{
  "name": "fastfetch",
  "description": "neofetch-like tool for fetching system information",
  "source": "apt",               // "apt" | "catalog" | "github"
  "repo": null,                  // "owner/repo" for catalog/github
  "version_available": "2.40.4+dfsg-1",
  "version_installed": "2.40.4+dfsg-1",
  "architecture": "arm64",       // asset architecture, "all", or null
  "compatible": true,
  "size_bytes": 506000,          // asset size when the source exposes it
  "state": "installed",          // available | installed | update_available | incompatible
  "protected": false,            // Essential/Protected in dpkg status; null when the status database is unavailable
  "actions": ["remove"],         // install | update | remove
  "limitations": [],
  "expected_package": null,      // Debian Package: identity announced by the catalog
  "catalog_package": null       // catalog entry this result came from
}
```

- `protected` is a boolean when the dpkg status database was read,
  and `null` when it was missing, unreadable or empty. Consumers must
  treat `null` as unknown, never as unprotected. Remove plans and the
  text remove command refuse to run in that case.
- `state` is computed against the **installed dpkg version of that
  name**: newer available → `update_available` with action `update`
  (also for `protected` packages — upgrading is allowed, removing is
  not); installed and not newer → `installed` (action `remove` unless
  `protected`); not installed → `available` (action `install`).
- A GitHub/catelog candidate newer than an APT-installed package is
  reported as `update_available` from its own source. It is never
  hidden because an APT package of the same name exists.
- Only candidates with an architecture-compatible `.deb` are emitted
  (same selection as the text UI); the envelope counts the rest in
  `skipped_incompatible`. A repository with no releases is skipped
  silently (HTTP 404 is a definitive answer, not an API failure).
- `limitations` codes: `publisher_checksum_unavailable` (release has
  no checksum asset), `package_name_unverified` (generic GitHub
  result: the package name is taken from the repository name, the
  real name is only known after downloading the asset),
  `candidate_unavailable` (APT entry without a candidate version).
- Catalog results are deduplicated by `(repo, catalog package)`, never
  by repository alone: all variants of one repository are emitted,
  each with its own `name` (the catalog package), `expected_package`
  (the real Debian `Package:` identity) and `catalog_package`.
  `install catalog:<catalog-package>` selects exactly that variant;
  a bare variant name keeps the historical APT priority and is never
  silently redirected to the catalog.
  When a release carries assets for several variants, only assets
  carrying that variant's name token are eligible; an asset that
  cannot be attributed unambiguously is refused (`variant_asset_missing`
  or `variant_asset_ambiguous`) instead of taking the first compatible
  one. A repository with several catalog variants is likewise refused
  as `package_identity_ambiguous` unless the variant is named.
- APT entries are ranked exactly like the text UI (exact, prefix,
  substring, description) and capped at 50; catalog candidates come
  next (catalog order), then generic GitHub candidates in stars
  order, capped at 5 additional valid results. Forks are skipped
  before probing. Genuine API failures are deduplicated into one
  `errors` entry and set `complete: false` (exit 1).

## Other envelopes

- `info`: `{schema, command:"info", repo, data:{repo, description,
  stars, license, latest_tag, latest_version, published_at,
  system_architecture, compatible_debs:[{name, architecture,
  size_bytes}], limitations}, errors:[], complete}`. A repository
  without releases yields `latest_*: null`, limitation
  `no_releases`, `complete: true`. `data` is `null` only when the
  repository itself cannot be fetched.
- `list`: `{schema, command:"list", packages:[{package, repo,
  status:"active"|"pinned", installed_version, latest_version,
  latest_tag, state:"up_to_date"|"update_available"|"not_installed"|
  "unknown", protected, limitations}], errors, complete}`.
- `updates`: `{schema, command:"updates", apt:[{name,
  installed_version, available_version}], github:[{name, repo,
  installed_version, available_version}], errors:{apt, github},
  complete}`. Network/API failure is `complete: false` with the
  message set — never reported as "no updates available".
- `stats`: `{schema, command:"stats", apt_packages,
  github_tracked:{count, names}, pinned, cache_size_bytes,
  catalog:{entries}, quota:{remaining, limit, reset_at} | null,
  network_ok, complete:true}`.
- `doctor`: `{schema, command:"doctor", checks:[{name, status,
  code, detail}], errors, complete}`. `status` is `ok`, `warn`,
  `fail` or `skipped`; `code` names the cause (`null` when the check
  succeeded). `complete` is `false` when any check failed or could not
  be executed, and `errors` then carries the same named causes. A
  skipped check is never presented as `ok`.
- Numbers in JSON output are always valid JSON numbers: leading zeros
  are normalized (`007` → `7`), so `history show 007` selects entry 7.

## Example

```console
$ dbp --json search fastfetch --source catalog | jq '.results[0]'
{
  "name": "fastfetch",
  "description": "",
  "source": "catalog",
  "repo": "fastfetch-cli/fastfetch",
  "version_available": "2.72.0",
  "version_installed": "2.40.4+dfsg-1",
  "architecture": "arm64",
  "compatible": true,
  "size_bytes": 1556270,
  "state": "update_available",
  "protected": false,
  "actions": ["update"],
  "limitations": ["publisher_checksum_unavailable"]
}
```
