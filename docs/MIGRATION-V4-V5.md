# Migration 4.x → 5.0

> **Document status: historical** (record kept for the audit trail) — see [Document status](DOCUMENT-STATUS.md). It does not describe current behaviour.

5.0 is an evolution of 4.2.3, not a rewrite. Upgrading is a normal
package upgrade (`dbp -u` once 5.0 is the latest release, or
`dpkg -i` of the published `.deb`); no data migration step runs.

Preserved unchanged:

- All historical commands and aliases (`-i/-a`, `-u/-U`, `-v`, `-l`,
  `-r`, `-p/-n`, `-t`, `-s`, `-f`, `-I`, `-S`, `-c`, `-h`, `-d`).
- `/etc/debup/sources.list` tracked-package records and their format.
- GitHub token files (`~/.config/debup/token`,
  `/etc/debup/debup.conf`, mode 0600) and the `dbp token` flow.
- API cache directory and TTL semantics; introducing ETag conditional
  requests (phase 4) only reduces revalidation cost.
- Text terminal output, except the 4.2.3 stability fixes (bare ANSI
  colours, intact descriptions, silent 404 for release-less repos).
- The curated catalog file format (`package|github|owner/repo[|
  expected-package]`), now with maintainer extras merged at sync
  time from `curated_extras.txt`.

New in 5.0 (additive):

- `--json` schema-1 envelopes for the read-only commands (see
  JSON-API.md); transaction JSON forms follow additively.
- `dbp search --source all|apt|github|catalog` filtering.
- Later phases: parallel probing with a concurrency cap, transaction
  history (`history`, `undo --dry-run`, `doctor`).

Downgrade: reinstalling the 4.2.3 `.deb` is safe — state files it
reads are the same ones 5.0 writes, and no 5.0-only state has been
introduced yet. When the history log lands (phase 5), downgrading
leaves it inert on disk; 4.x ignores unknown files under
`/var/lib/debup/`.
