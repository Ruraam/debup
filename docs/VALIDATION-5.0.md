# Debup 5.0 experimental validation (on-device procedure)

For the maintainer's S24+ (Debian 13 arm64 under PRoot) and any
Debian/Ubuntu machine. Nothing here publishes to the stable APT
repository: the experimental `.deb` is sideloaded with dpkg.

## Install the experimental build (non-destructive)

1. Back up state (no secrets needed beyond your existing token):

   ```bash
   cp -a /etc/debup/sources.list ~/sources.list.pre5.bak
   ls -l ~/.config/debup/token /etc/debup/debup.conf  # keep both files
   ```

2. Install the experimental package (same package name `debup`,
   version `5.0.0~exp1` sorts before the future 5.0.0 release):

   ```bash
   sudo dpkg -i debup_5.0.0~exp1_all.deb
   ```

   The postinst preserves `/etc/debup/sources.list` and both token
   files. Tracked packages and the API cache are untouched.

## Smoke matrix (tick off on device)

- [ ] `dbp --json stats` → schema 1, quota present (authenticated
      shows limit 5000), catalog entries = 591+.
- [ ] `dbp --json search fastfetch` → APT entry shows the Debian
      candidate (2.40.4+dfsg-1 on trixie) separately from the
      installed version; catalog entry shows the GitHub version.
- [ ] `dbp --jsonl search fastfetch` → stage/entry NDJSON lines,
      final `streamed:true` envelope, every line valid JSON.
- [ ] `dbp search firefox` (text) → APT section + GitHub section,
      no `=` artifacts, no 404 spam; repeat partially offline
      (airplane mode) → quota/network errors reported, never masked
      as "no results" when the network fails.
- [ ] `dbp --json catalog --limit 3` → entries without any network.
- [ ] `dbp --json inspect sharkdp/hyperfine` → scripts + files.
- [ ] Plan/apply round-trip on a throwaway package (e.g. hyperfine):
      `dbp --json install sharkdp/hyperfine` (plan only; APT marker:
      nothing installed yet), then
      `dbp --json install --apply <id>` → installed, history entry.
- [ ] Stale plan: make a plan, change system state (install/remove
      the same package by hand), apply → refused `plan_stale`.
- [ ] `dbp --json remove hyperfine` → plan lists removals →
      `--apply` purges + untracks; `dbp history` shows install and
      remove entries.
- [ ] `dbp undo --dry-run` after an update → proposal for the
      previous version; run it in a terminal with fresh eyes before
      ever using `dbp undo --apply`.
- [ ] `dbp doctor` and `dbp --json doctor` → all checks ok; break
      something deliberately (corrupt a sources.list line in a copy,
      restore after) and confirm the check reports it.
- [ ] Kill a transaction mid-download if you can (Ctrl-C during a
      plan download): next `dbp doctor` shows interrupted state via
      `dpkg --audit`/pending plans, and a fresh plan still works.
- [ ] GUI (experimental APK): tabs All/APT/Debup with counts, state
      filters, fastfetch rows showing APT candidate vs installed
      2.72.0 (GitHub), detail sheet plan preview → Apply, catalog
      browsing from the Debup tab with an empty search, history
      section, quota line after checking updates.

## Rollback to 4.2.3 (non-destructive)

1. Download the official 4.2.3 `.deb` from the GitHub release.
2. `sudo dpkg -i debup_4.2.3_all.deb` — sources.list, tokens and
   tracked packages are preserved; `/var/lib/debup/history.jsonl`
   and `plans/` are simply ignored by 4.2.3.
3. Verify: `dbp -l` lists the same tracked packages, `dbp -v` works,
   GUI falls back to the text parsers automatically.

## KNOWN limitations of the experimental build

- JSON transaction commands are the only way to apply via JSON;
  text mode remains the reference implementation.
- Undo apply only reinstalls previous GitHub versions (APT
  downgrades are refused by design).
- Search streaming emits APT entries first, then GitHub entries
  after the parallel probe batch — not in completion order.
