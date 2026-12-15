# Debup JSON API (schema version 1)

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
| Install / upgrade / remove / inspect / token / pin / unpin / clean / help | — | Refused with exit 2 and `{"error":"json_not_supported"}` until their JSON forms land; nothing is executed. |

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
  "protected": false,            // Essential/Protected in dpkg status
  "actions": ["remove"],         // install | update | remove
  "limitations": []
}
```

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
