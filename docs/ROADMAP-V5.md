# Debup 5.0 roadmap

> **Document status: historical** (record kept for the audit trail) — see [Document status](DOCUMENT-STATUS.md). It does not describe current behaviour.

Development happens on `feat/debup-5.0`; `main` stays the published
4.x line until 5.0 is released. DebAI-Launcher integration develops
in parallel on its own branch and may merge ahead of the 5.0 release
because it falls back to the 4.x text interface.

| Phase | Scope | State |
|---|---|---|
| 0 | Audit Debup 4.2.3, OMA, deb-get catalog; secure both repos | Done (AUDIT-OMA.md, catalog audit in 4.2.3) |
| 1 | Bash modularisation (auth/config/cache extraction), compat suites | In progress (`json.sh` extracted; module map in ARCHITECTURE-V5.md) |
| 2 | Versioned JSON API + first DebAI-Launcher integration | In progress (schema-1 read-only + plan/apply transactions + inspect; GUI two-step confirmation pending) |
| 3 | Multisource search quality: catalog priority, dedup, fork/404 handling, ranking | Mostly done in 4.2.3; search core unification text/JSON pending |
| 4 | Parallel probing (capped), ETag conditional requests, download retries/budgets, cache reuse | Planned |
| 5 | Transaction history, `doctor`, `undo --dry-run` proposal flow | Done on this branch (history log wired into all transaction paths; apply-mode undo pending) |
| 6 | CLI presentation polish + full GUI integration (inspect, simulate-before-confirm, history views) | Planned |
| 7 | Security review, cross-version contract tests, migration validation | Planned |
| 8 | Publish Debup 5.0; ship the matching DebAI-Launcher release | Planned |

Non-goals: Rust/Python/Node rewrites, new mandatory dependencies,
replacing the text CLI, telemetry, auto-upgrading a package from a
different source without explicit confirmation.
