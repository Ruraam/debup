# Debup 5.0 architecture

> **Document status: partially stale** (written before the 2026-12-20 audit closed at `49e465e`) — see [Document status](DOCUMENT-STATUS.md). Do not quote version-specific claims as current.

Debup 5.0 is an evolution of 4.2.3, still a single Bash program with
sourced helper libraries. No Rust, no Python/Node dependency, no
telemetry. Development happened on `feat/debup-5.0`; 5.0 is now the
released line on `main`. The sections below predate the 2026-12-20 audit
in part; the transaction and JSON sections were extended by lots B–D.

## Current shape (4.2.3 + JSON slice)

- `usr/local/bin/dbp` (= `debup`, byte-identical): CLI dispatch,
  interactive text UI, transaction flows, GitHub probing, and the
  `--json` command implementations.
- Sourced helpers under `usr/local/share/debup/`:
  - `api_cache.sh` — GitHub API cache (atomic, fail-closed) and the
    HTTP-status-aware `fetch_github_api` (404 ≠ failure).
  - `search.sh` — curated catalog lookup, APT ranking, selection
    parsing.
  - `package_validation.sh` — release/asset validation, atomic
    downloads with connect-budget handling, `.deb` metadata and
    checksum verification.
  - `json.sh` — JSON emission primitives for schema 1.
  - `locales/*.sh` — UI text.
- State: `/etc/debup/sources.list` (tracked packages; canonical
  record format is exactly `package|owner/repo`, with no architecture
  column), `/etc/debup/debup.conf` and `~/.config/debup/token` (0600),
  `~/.cache/debup/api` (0700/0600, ETag-less TTL cache today).
- Existing three-field records `package|owner/repo|arch` are read
  compatibly as legacy entries; the architecture suffix is ignored because
  asset compatibility is selected from the current system architecture.
  Doctor reports these entries as a non-blocking normalization warning.
  The next atomic source-list write normalizes valid entries to two fields;
  malformed records are refused rather than silently discarded. Bash and
  the experimental ZYQ port share this two-field write contract.

## Target modules (incremental, compatibility-first)

Extraction order is by risk, one module at a time, each with the
existing suites green and the text UI byte-identical outside `--json`:

| Module | Contents (from today's dbp) | Phase |
|---|---|---|
| `json.sh` | schema-1 emission helpers (done) | 2 |
| `auth.sh` | token loading/storage, `debup_curl` (token via stdin config) | 1 |
| `config.sh` | paths, locale loading, elevate detection | 1 |
| `cache.sh` | API cache + conditional requests (ETag) | 4 |
| `github.sh` | `fetch_github_api` callers, release probing | 4 |
| `catalog.sh` | curated lookup + extras merge support | 3 |
| `search.sh` | multisource search (text + JSON share one core) | 3 |
| `resolver.sh` | asset/arch selection, version normalisation | 3 |
| `download.sh` | atomic downloads, retries, connect budgets | 4 |
| `security.sh` | validation helpers (from package_validation) | 1 |
| `apt.sh` | APT wrappers, styled runner, transaction simulation | 6 |
| `transaction.sh` | install/remove/upgrade flows + history log | 5 |
| `history.sh` | history read/undo proposal, `doctor` | 5 |
| `ui.sh` | banners, tables, colours, progress | 6 |
| `core.sh` | dispatch, dry-run/json flag plumbing | 1 |

Rules for every extraction: same public helper names where they
exist, helpers sourced from `../share/debup/` next to the binary
(required helpers fail closed like today), no behaviour change
without a suite covering it, and the 4.x configuration/cache/tracked
formats are read unchanged (see MIGRATION-V4-V5.md).

## Invariants

- APT/dpkg remains the only transaction backend; Debup never calls
  dpkg with force options and never parallelses transactions.
- The curated catalog is a hint ordered first, never a filter: a
  search always also queries APT and dynamic GitHub results unless
  the user passes `--source`.
- JSON mode never changes what a transaction would do; it only
  changes presentation (and refuses transaction commands explicitly
  until their JSON forms exist).
