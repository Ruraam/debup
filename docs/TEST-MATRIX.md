# Test matrix — Debup

> **Document status: partially stale** (written before the 2026-12-20 audit closed at `49e465e`) — see [Document status](DOCUMENT-STATUS.md). Do not quote version-specific claims as current.

| Area | Where | How |
|---|---|---|
| Bash syntax + ShellCheck (error severity) | CI static job | `bash -n` + `shellcheck --severity=error` on all scripts incl. `json.sh` |
| Package validation (assets, checksums, atomic download, connect budget) | `tests/test_package_validation.sh` | CI + local |
| API cache + HTTP 404/403 semantics | `tests/test_api_cache.sh` | CI + local, fake curl |
| Search catalog, ranking, output rendering, arch aliases, fork guard | `tests/test_search.sh` | CI + local |
| Catalog sync (quotes, extras, failure preservation) | `tests/test_sync_catalog.sh` | CI + local, mock git |
| JSON API schema 1 (search/info/list/updates/stats, errors, token non-exposure) | `tests/test_debup_json.sh` | CI + local, fake curl/apt/dpkg-query |
| Maintainer scripts, CLI scope/arguments | `tests/test_package_scripts.sh`, `test_cli_function_scope.sh`, `test_cli_arguments.sh` | CI + local |
| Package build/install/purge on Debian 12/13, Ubuntu 22.04/24.04 | CI compatibility matrix | Real `dpkg -i`/purge in containers |
| Real catalog/APT transaction (install, upgrade, remove, identity refusal, history) | `tests/container/test_real_transaction.sh` | CI container job (Debian 13), real dpkg/APT with fixture packages |
| Emulated arm64/armhf (Debian 12/13) | CI emulated matrix (QEMU) | Same suites under emulation |
| Live search/install/update on Debian 13 arm64 (PRoot, S24+) | Maintainer device | Authenticated + anonymous runs; quota exhaustion; release-less repos |
| DebAI-Launcher JSON contract | DebAI repo `DebupJsonTest` fixtures captured from real output | Cross-repo contract |

Planned: JSON contract CI job shared between repos (fixture exchange),
parallel-probe determinism tests (phase 4), interruption tests
(kill mid-download/mid-dpkg with `dpkg --audit` assertions).
