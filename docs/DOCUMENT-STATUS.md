# Document status

> **Document status: current** (F1 working branch `fix/f1-sources-list-format`, based on `08e6c5b`; pending CI) — see [Document status](DOCUMENT-STATUS.md).

Inventory updated for the F1 working branch on 2026-12-28. Historical entries
still refer to the audit baseline **debup 5.0.0 at commit `49e465e`**
unless the row explicitly identifies the F1 branch; the F1 changes remain
unmerged and pending CI.

| Document | Status | Version / commit | Notes |
|---|---|---|---|
| `README.md` | current | 5.0.0, `49e465e` | Installer, APT pinning and JSON summary reflect lots C/D. |
| `README.fr.md` | current | 5.0.0, `49e465e` | Same content as the English README. |
| `README.es.md` | current | 5.0.0, `49e465e` | Same content as the English README. |
| `docs/README.md` | current | 5.0.0, `49e465e` | Documentation index. |
| `docs/SECURITY.md` | current | 5.0.0, `49e465e` | Security model after lots C/D. |
| `docs/JSON-API.md` | updated for F1 | `fix/f1-sources-list-format` | Adds the shared `sources.list` format and legacy compatibility contract; schema-1 envelope remains unchanged. |
| `docs/SUPPLY-CHAIN.md` | current | 5.0.0, `49e465e` | Catalog PR, action pins, APT provenance, installer, release gate. |
| `docs/AUDIT-CLOSURE-2026-12-20.md` | current | 5.0.0, audit closed after lot E | Per-lot PRs, merge commits, evidence level and limitations. |
| `docs/COMPATIBILITY-MATRIX.md` | partially stale | written for 4.x/early 5.0 | The 4.x fallback and JSON rows predate lots B–D; re-check before quoting a specific field. |
| `docs/ARCHITECTURE-V5.md` | updated for F1 | `fix/f1-sources-list-format` | Defines canonical two-field `sources.list`, legacy read compatibility and write normalization; older architecture sections remain partially stale. |
| `zyq/debup.zyq` | updated for F1 | `fix/f1-sources-list-format` | ZYQ writes canonical two-field source rows; runtime validation remains unavailable in CI. |
| `docs/TRANSACTIONS.md` | partially stale | written for 4.2.3 / early 5.0 | The history and plan design is now implemented; the “Phase 5 design (planned)” section is a design record, not a statement that nothing exists. |
| `docs/USER_GUIDE.md` | partially stale | written for 5.0.0 before lots B–D | Installer command updated; source selection, pins and plan details are superseded by `README.md`, `docs/JSON-API.md` and `docs/SUPPLY-CHAIN.md`. |
| `docs/GUIDE_FR.md` | partially stale | written for 5.0.0 before lots B–D | Same scope as the English user guide. |
| `docs/GUIA_ES.md` | partially stale | written for 5.0.0 before lots B–D | Same scope as the English user guide. |
| `docs/TEST-MATRIX.md` | partially stale | written before lots C/D | The suite has grown; the authoritative list is `tests/test_*.sh` (see the release test summary). |
| `docs/MIGRATION-V4-V5.md` | historical | 4.x → 5.0 migration | Kept as the migration record; not a description of the current code. |
| `docs/AUDIT-OMA.md` | historical | audit input, 2026-12-15 | Inspiration analysis for OMA; not Debup behaviour. |
| `docs/ROADMAP-V5.md` | historical | 5.0 development roadmap | Superseded by the shipped 5.0 code and the audit closure. |
| `docs/VALIDATION-5.0.md` | historical | 5.0 experimental validation | On-device procedure from the experimental series; not a current test report. |
| `docs/DOCUMENT-STATUS.md` | current | 5.0.0, `49e465e` | This inventory. |

## Rules

- A document marked **current** is expected to match the code; a contradiction
  is a bug in the document.
- A document marked **partially stale** is still useful but may contain claims
  from an earlier version. Its status block names the scope that must not be
  quoted as current.
- A document marked **historical** is kept for the record. It never describes
  current behaviour, even when its commands still work.

Behaviour that changed across the audit and supersedes older text:
`apt:`/`catalog:` explicit sources with APT priority and no fallback,
catalog-based install identity, protected transaction history, honest
`doctor`/JSON completeness, token handling without argv, fail-closed version
floors, catalog synchronization through a reviewed pull request, pinned
actions, APT provenance/pinning, and the verified installer.
