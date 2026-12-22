# Compatibility matrix — Debup ↔ DebAI-Launcher

> **Document status: partially stale** (written before the 2026-12-20 audit closed at `49e465e`) — see [Document status](DOCUMENT-STATUS.md). Do not quote version-specific claims as current.

Debup is independent software for any Debian/Ubuntu system. DebAI-Launcher
is one consumer; the contract between them is the CLI text output of
4.x and the JSON API of 5.0. Neither side may break the other:

| Debup | Interface | DebAI-Launcher consumer | Fallback |
|---|---|---|---|
| 4.2.3 (published) | Text CLI (`dbp -s`, `dbp -d -u`, `dbp -l`, `debup-updates` TSV in the guest) | 1.21.x parsers accept the clean 4.2.3 lines and the decorated ≤4.2.2 lines | — (text is the 4.x contract) |
| 5.0-dev (`feat/debup-5.0`) | `--json` schema 1 for search/info/list/updates/stats | Integration branch tries JSON first; on schema ≠ 1, parse failure or non-zero exit from an old binary it falls back to the text parsers | Text parsers above |
| 5.0 (future) | JSON for transactions/inspect/history added additively in schema 1 or 2 | GUI reads new fields when present; 4.x guests keep working through fallback | Text parsers until the guest's Debup is upgraded |

Rules:

- The launcher never parses text output of a binary that answered
  valid schema-1 JSON, and never requires 5.0: a stock 4.2.3 guest
  (no `--json` support in `search` dispatch — it would be treated as
  a query word) must still produce full GUI search results through
  the fallback. The integration probes JSON by exit behaviour and
  schema value, not by guessing versions.
- The launcher never reads the GitHub token. `dbp` reads its own
  config (`~/.config/debup/token`, `/etc/debup/debup.conf`) inside
  the guest, exactly as in a terminal, with or without auth.
- Paths and formats are frozen across 4.x → 5.0:
  `/etc/debup/sources.list` (`package|owner/repo` lines),
  `~/.cache/debup/api/*.json` TTL cache, token files (0600).
  A 5.0 binary must read a 4.2.3 guest's state unchanged, and a
  downgrade to 4.2.3 must too (see MIGRATION-V4-V5.md).
- Architectures: catalog/runtime filtering is per-machine
  (amd64/arm64/armhf asset aliases in `get_arch_regex`); a catalog
  entry is never presented as installable on an architecture it does
  not ship for.
- Contract tests live in both repos: `tests/test_debup_json.sh`
  (Debup) emits the shapes that DebAI-Launcher's `DebupJsonTest`
  fixtures (captured from real 5.0-dev output) must keep parsing.
