# Audit closure — 2026-12-20

> **Document status: current** (debup 5.0.0, audit closed after lot E) — see [Document status](DOCUMENT-STATUS.md).

This document relates each audit lot A–E to its pull requests, merge commits,
test evidence and remaining limitations. It does not claim more than what was
actually executed.

## Evidence scale

- **Declared**: stated in a PR body or report, not re-executed while writing this closure.
- **Demonstrated**: an acceptance test reproduced the defect on the base and passed after the fix.
- **Runtime-controlled**: a CI/head run was observed green, or the merged `main` suite was run.
- **Merely tested**: exercised with mocks/unit fixtures, not against a real external service.

## Lot A — transaction and removal guards

| PR | Title | Merge commit |
|---|---|---|
| #12 | dry-run never applies JSON plans or writes config | `28f2365af98654f600b6679dddb675cb872687bf` |
| #13 | remove applies exactly the simulated purge | `ddb50b416efd9f05a517afd93e805b4cd72f09dd` |
| #14 | text remove guarded exactly like the JSON plan | `9972303eaa60e9bbbd33302e815f57d7446ecb8e` |

- Counters: **8 suites, 0 failure, 0 skipped** per PR, with `umask 022` (declared in each PR body).
- Evidence: demonstrated by the new acceptance tests quoted in the PR bodies; the full suite was green at each head (declared).
- Known limitation at the time: the P2 umask issue (`test_package_validation.sh` under a restrictive umask) was outside lot A. It is closed in lot E5.

## Lot B — transaction hardening

| PR | Title | Merge commit |
|---|---|---|
| #15 | validate targets before external calls | `fe01e4fd155d8b460084a36af96681ef0398fc4b` |
| #16 | protected set fails closed | `47defcf33c96de0410654f1eb3388c4467293d71` |
| #17 | plan schema and private plan store | `9ed858588e8ae9785a40061ea42cd0c146450457` |
| #18 | holds everywhere, tracking follows the repo | `ec45d1d0093e9b1a750a561916a662de9c332548` |
| #19 | upgrade honesty, resume and cancel subplans | `38a61d55577c3e572507cb1c89ceafbc5b8b4cac` |
| #20 | one bounded mutation lock | `3e2b4f4e3034d23c56fee4ceb5c1b5b44e643e44` |
| #21 | startup hardening | `1206f8b942bec9a46a1a8483f8556cb356c2d4dd` |
| #22 | honest text exit codes and summaries | `971b984734e07c760e694188e908d6e20caecc58` |
| #23 | unelevated simulations and apply postconditions | `0ec5008b3f23e2ec77a4158ebf5a11a9adbd9ce7` |

- Counters: **8 suites, 0 failure, 0 skipped** at each head (`umask 022`, declared in the PR bodies).
- Evidence: demonstrated per PR by its acceptance test; runtime-controlled by green CI before each merge (declared in the PR bodies). The final B head is the `main` commit this closure started from.
- Remaining limitations carried forward: a local user can hold the mutation lock and cause a bounded `lock_timeout` (accepted trade-off); unavailable protected-set data refuses removal instead of assuming an empty set; plans from older releases may be refused as `plan_invalid`; history rotation is an administrator concern.

## Lot C — identity, variants, history, honesty, token/version

| PR | Subject | Merge commit |
|---|---|---|
| #24 | catalog identity bound to the installed package | `a808472a5b9cde4d6e60b320a2a6e75796ca7676` |
| #25 | all repository variants exposed and selectable | `7bc857c5f79d1935e1b457bc2693f63773a7fb90` |
| #26 | protected, serialized transaction history | `5e5e32c92b49078e10b27e2d4e0053c5b228a994` |
| #27 | honest doctor/history and exact JSON numbers | `a7e3d80fef58f0bd2d1b6ec708cec647241dabdc` |
| #28 | token out of argv, fail-closed version floor | `5f196faf24f3824eb5d633de767d2b586df86668` |

- Counters re-run per head: C1 4 suites, C2 2, C3 2, C4 2, C5 3; all **0 failure, 0 skipped**. Full stack at C5: **10 suites, 0 failure, 0 skipped** (`umask 022`).
- Evidence: demonstrated (each PR reproduced its defect on its parent: missing default identity, masked variant, unprotected history directory, `007` not normalized, unconvertible tag disabling the floor); runtime-controlled by green CI on all five PRs and by the merged `main` suite.
- Limitations: **the 591 catalog identities were not all checked against upstream.**
  Eleven identities were checked against their real `.deb`: espanso/wayland,
  veracrypt/console, icy-draw/term/view, episteme/oss, uraam, ulpm.
  Variant asset discrimination is conservative; a failed apply keeps its plan
  for inspection; the history id counter is authoritative; cross-host curl
  redirect is verified with the runner's curl; history rotation is out of scope.

## Lot D — supply chain

| PR | Subject | Merge commit |
|---|---|---|
| #29 | catalog refresh through a reviewed PR | `c240537ede538f24f0314a2f210894353fb58080` |
| #30 | actions pinned by SHA, per-job permissions | `26a9171a7902565e17a28d3ec99fef6c33513444` |
| #31 | APT provenance, freshness, client pinning | `82338abc9625827538ea9d2c91236e7b354fce37` |
| #32 | verified installer | `dd7906186ec277e1c2bd055ea923377572bf9eae` |
| #33 | tests gate the release | `49e465ed38a102e4ec88de4c01e78d13a5abc4fe` |

- Counters re-run per head: D1 2 suites, D2 1, D3 4, D4 4, D5 1 (the release-gate test); full stack at D5: **17 suites, 17 passed, 0 failure, 0 skipped**.
- Evidence: demonstrated for provenance/pinning/installer/release-gate tests; runtime-controlled by green CI on every PR and on `main` after each merge. Secrets were checked by reading the workflows: only `apt-repo.yml` references `GPG_PRIVATE_KEY`/`GITHUB_TOKEN`, and it has no PR/fork trigger.
- Limitations: catalog PRs need an explicit CI dispatch because `GITHUB_TOKEN`-created PRs do not trigger workflows; stale sync PRs are not auto-closed; action pins need periodic review; the client pin depends on `Origin: debup`; `PINNED_RELEASE_TAG` must be bumped per release and v5.0.0 does not retroactively carry `installer.sh.sha256`; the installer itself has no separate signature (checksum + pinned APT key); release-note editing needs `contents: write`.

## Lot E — documentation and tests

| PR | Subject | Branch head (at authoring) |
|---|---|---|
| #34 | document status per document | `d1`-series branch `e1-document-status` |
| #35 | exact JSON contract | `e2-json-contract` |
| #36 | validation provenance (this document) | `e3-audit-closure` |
| #37 | real transaction in a container | pending |
| #38 | text/plan lifecycle and P2 umask | pending |

The exact PR numbers and merge commits of lot E are assigned when the lot is
opened/merged; the final lot E report carries the heads and CI results. At the
time of writing, E1 and E2 are demonstrated locally (document-status test and
JSON-contract test) and E3 is this document. E4 and E5 are not yet closed and
must not be quoted as done.

## What is not proven

- Lot A/B per-PR counters are declared from their PR bodies, not re-executed here.
- Real external GitHub releases were not used in the transaction tests; curl and
  the GitHub API are mocked except where a test uses the real local APT tooling.
- A real end-to-end transaction in a clean container is the subject of E4; until
  it is green, this document does not claim it.
- The audit does not prove upstream package identities beyond the 11 checked
  entries.
