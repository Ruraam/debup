# Security model

> **Document status: current** (debup 5.0.0, commit `49e465e`) — see [Document status](DOCUMENT-STATUS.md).

Debup's protections are unchanged by 5.0 and were not weakened for
the JSON API. Summary of the mechanisms in force (see the user
guides for operational detail):

- **Downloads**: HTTPS only (`--proto '=https'`, redirect proto
  pinned), atomic staging files, bounded connect/total timeouts with
  limited retries, empty-download rejection.
- **Asset selection**: release JSON is validated structurally;
  exactly one compatible `.deb` asset must exist for the selected
  release; asset names are restricted to a safe filename pattern;
  architecture must match the dpkg architecture or be `all`.
- **Package validation**: downloaded `.deb` metadata (package,
  version, architecture) is checked against expectations when known;
  version floors from the release tag are fail-closed (an
  unconvertible tag or target version is refused before download or
  before apply, never treated as "no floor"); publisher SHA-256
  checksum assets are verified when present, and their absence is
  reported (`publisher_checksum_unavailable`) rather than hidden. As
  the guides note, a checksum from the same publisher detects
  corruption/mismatch, it does not independently authenticate the
  publisher. Planned downgrades are refused unless the plan was built
  explicitly for an undo.
- **Transactions**: every install/upgrade/remove plan is first
  simulated with APT; install/upgrade plans that would remove or purge
  installed packages are refused, and a remove plan is refused when it
  would purge an essential/protected package, directly or through its
  dependencies. Remove applies run exactly the simulated purge
  (`--auto-remove`, without a free-standing autoremove); real installs
  use `--no-remove`. Held (`apt-mark hold`) packages are refused.
  Debup never passes force options to dpkg (no `--force-*`, no
  `--allow-downgrade` bypasses).
- **Mutation lock**: every state mutation serializes on
  `/run/lock/debup.lock`. The lock directory is root-owned (sticky
  when world-writable) and the lock file is 0666: any legitimate local
  user or the GUI can open it, but cannot replace it. The first
  non-root launch creates the file in that shared directory. The wait
  is bounded to 30 seconds. A local user can deliberately hold the
  lock and cause that bounded `lock_timeout`; this is the accepted
  price of cross-user serialization.
- **Secrets**: GitHub tokens are stored 0600, never printed, and
  never appear in JSON output (covered by a dedicated test). Token
  files must be non-symlinks owned by the effective user with no
  group/other bits; an unsafe source is refused with a named cause,
  and anonymous fallback requires an explicit
  `DEBUP_ALLOW_ANONYMOUS=1`. The token is passed to curl through a
  stdin config file, never through a process argument list (nor an
  xtrace), including the rate-limit and API-cache paths. curl does not
  forward the Authorization header across a cross-host redirect; this
  is verified against real curl and a local redirect server in the
  test suite.
- **Filesystem**: temp work happens in a private mktemp directory,
  cache writes are atomic (temp file + rename) with 0700/0600
  permissions, configuration writes are atomic, and API failures are
  fail-closed — stale cached data is never substituted for a failed
  request. The transaction history and its id counter are 0600 in a
  0700 directory, appended under a file lock with monotonic ids; a
  symlink or foreign owner is refused.
- **JSON mode**: stdout carries only the envelope; a command whose
  JSON form does not exist yet refuses to run (exit 2) instead of
  mixing text into a machine-readable stream.
- **Source changes**: installing a GitHub build of a package that APT
  also provides is an explicit user action in both UIs. Debup
  presents the candidate (version, repository, limitations) and runs
  the full validation/simulation path; recency alone never triggers
  an automatic swap.
