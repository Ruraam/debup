# Audit of OMA (AOSC-Dev/oma) — inspiration, not dependency

> **Document status: historical** (record kept for the audit trail) — see [Document status](DOCUMENT-STATUS.md). It does not describe current behaviour.

Date: 2026-12-15. Source: `main` of https://github.com/AOSC-Dev/oma
(shallow audit of README, workspace layout and the search/list/show/
history subcommands). OMA is GPL-3.0, written in Rust as a workspace
(`oma-pm`, `oma-history`, `oma-apt-pkg`, `oma-apt-sources`, plus TUI
crates). Nothing from OMA is copied into Debup; this document records
concepts worth adapting to Bash and concepts deliberately rejected.

## What OMA does well

- **Machine-readable output**: `oma search|list|show --json` emit
  serde_json to stdout, suppress progress bars and the pager in JSON
  mode. This validates Debup's schema-1 envelope rules (stdout pure,
  diagnostics elsewhere). Debup adds an explicit `schema` field and
  an `errors` array, which OMA does not version.
- **Search quality**: the APT metadata is indexed locally
  (`indicium` inverted index; `strsim` fuzzy and plain-text fallbacks
  are configurable). Debup cannot index all of APT in Bash sanely;
  the adapted equivalent is the group ranking Debup already has
  (exact → prefix → substring → description) for APT, catalog-first
  ordering, and never hiding a GitHub candidate behind an APT name.
- **Downloads**: reqwest with multi-threaded parallel downloads.
  Bash equivalent (phase 4): parallelise the *probe* requests
  (`releases/latest`, background jobs with a concurrency cap) and keep
  `dpkg` transactions strictly serial under the APT/dpkg locks.
- **Transaction history and undo**: `oma-history` stores transactions
  in SQLite (`/var/lib/oma/history.db`): command, time, success,
  install/remove rows with old and new versions and sizes, plus
  "undo" transactions that invert a previous operation through the
  resolver. Debup's Bash equivalent (phase 5, see TRANSACTIONS.md):
  an append-only JSON-lines log written by Debup's own transaction
  paths (no new mandatory dependency such as sqlite3), and an
  `undo --dry-run` that *proposes* the inverse install/remove set
  through the existing simulation guards — never a filesystem
  restore, never presented as full system rollback.
- **Fool-proofing**: refusal to remove essential packages, clear
  marking of dangerous operations, battery/inhibit integration.
  Debup already refuses removal plans that would remove packages
  (APT simulation) and the GUI marks essential/protected packages;
  battery/DBus integration is out of scope for a portable Bash tool.

## Deliberately not adopted

- Rust, libapt-pkg bindings, reqwest, indicium, rusqlite: Debup stays
  pure Bash + curl + jq + dpkg/apt CLIs. No new mandatory dependency.
- TUI/pager interfaces: Debup's CLI stays line-oriented text plus the
  JSON mode; front-ends render their own UI.
- AOSC-specific machinery: topic repositories, mirror management,
  System Feature Markers, Ubuntu Pro integration. Debup's equivalent
  protection signal is dpkg `Essential:`/`Protected:` plus its own
  refusal to execute removal plans.
- OMA's package-manager replacement ambitions for APT itself. Debup
  remains a hybrid APT + GitHub-release frontend; APT/dpkg stays the
  transaction backend.
