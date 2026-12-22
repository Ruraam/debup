# Transactions, history and recovery — design

> **Document status: partially stale** (written before the 2026-12-20 audit closed at `49e465e`) — see [Document status](DOCUMENT-STATUS.md). Do not quote version-specific claims as current.

Current state (4.2.3, unchanged in 5.0-dev): every Debup transaction
goes through the same guarded paths. This is a design record: the
history/plan sections were implemented and hardened by lots B–D, and
their current contract lives in `docs/JSON-API.md` and
`docs/SUPPLY-CHAIN.md`.

- **Install/upgrade a GitHub package** (`check_and_update`): fetch
  release → select the single compatible asset → validate selection →
  download atomically → validate `.deb` metadata and version floor →
  verify publisher checksum when present → refuse held packages →
  APT simulation (`apt-get --simulate install`) → refuse if the plan
  removes/purges anything → `apt-get --no-remove install` → record
  tracking in `/etc/debup/sources.list` atomically.
- **APT packages** use the same simulation-first pattern.
- **Remove** purges through APT and removes the tracking record
  atomically; Debup-tracked packages are untracked via `dbp -r`.

## Phase 5 design (planned, not yet implemented)

- **History log**: append-only JSON-lines at
  `/var/lib/debup/history.jsonl`, one object per Debup-initiated
  transaction outcome: `{id, time, command, package, repo, source,
  old_version, new_version, action, success, error}`. Written only
  after the transaction's final APT result is known; failed
  transactions are logged too. No sqlite dependency (keeps the
  Bash-only footprint); rotation is the administrator's `logrotate`
  concern. Inspiration: OMA's transaction history (see
  AUDIT-OMA.md), adapted to a flat log Debup's own paths can write.
  The journal and its `.id` counter are 0600 inside a 0700 directory
  (an existing broader mode is tightened; a symlink or foreign owner
  is refused with a named cause). Appends are serialized with `flock`
  on the journal itself, repair a missing final newline, and take their
  id from `max(last valid id, persisted counter) + 1`, so ids stay
  strictly monotonic even after trailing lines are deleted or
  corrupted. The append never takes the Debup mutation lock again: it
  is safe to call while that lock is already held. A failed write is
  reported (text warning, `history_recorded:false` plus a
  `history_write_failed` error in JSON) and never rolled back a
  completed transaction. Corrupted lines are counted and reported by
  `history` and `doctor`, never silently dropped.
- **`dbp history [--json]`**: tail/read the log — text mode prints a
  compact table; JSON mode emits schema-1 `{entries:[...]}`.
- **`dbp undo --dry-run`**: propose inverse operations for the last
  successful transaction (reinstall previous versions when the exact
  `.deb` is still available from its release, or remove newly
  installed packages) and print the APT simulation for confirmation.
  Undo is transactional advice, never a filesystem or data restore,
  and it re-runs every guard above before applying anything.
- **`dbp doctor [--json]`**: read-only diagnostics — `dpkg --audit`
  output, half-configured/unpacked packages, APT lock holders,
  sources.list validity, cache size/health, quota state, catalog
  entry count, and the last history entries with failures.
- **Interrupted transactions**: detection is `dpkg --audit` plus
  Debup's own staging leftovers; recovery stays with APT/dpkg
  (`dpkg --configure -a`, `apt-get -f install`) — Debup reports the
  state and the safe next command, it does not force-repair.
