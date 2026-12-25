<div align="center">

<img src="assets/debup-animated.svg" alt="debup" width="560">

# debup

> **Document status: current** (debup 5.0.0, commit `49e465e`) — see [Document status](docs/DOCUMENT-STATUS.md).

### The bridge between GitHub Releases and APT.

**Discover · Inspect · Install · Track · Update**

A lightweight, open-source package manager for Debian and Ubuntu that connects APT with compatible `.deb` packages from GitHub Releases, with a stable JSON API (schema 1) for scripts and graphical frontends.

<p>
<a href="https://github.com/Ruraam/debup/releases"><img src="https://img.shields.io/github/v/release/Ruraam/debup?style=for-the-badge&color=16a34a" alt="Latest release"></a>
<a href="https://github.com/Ruraam/debup/actions"><img src="https://img.shields.io/github/actions/workflow/status/Ruraam/debup/installer-validation.yml?branch=main&style=for-the-badge&label=CI" alt="CI"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-2563eb?style=for-the-badge" alt="GPL-3.0"></a>
<a href="https://www.gnu.org/software/bash/"><img src="https://img.shields.io/badge/shell-Bash-4EAA25?style=for-the-badge&logo=gnubash&logoColor=white" alt="Bash"></a>
</p>

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md)

**[📘 User guide](docs/USER_GUIDE.md)** · **[🇫🇷 Guide français](docs/GUIDE_FR.md)** · [Releases](https://github.com/Ruraam/debup/releases) · [Issues](https://github.com/Ruraam/debup/issues) · **[Guía en español](docs/GUIA_ES.md)**

**[Download latest release](https://github.com/Ruraam/debup/releases/latest) · [Install](#-install) · [Quick start](#-quick-start)**

</div>

---

## Why debup?

Debian's package ecosystem is dependable. GitHub Releases host thousands of upstream projects. debup brings both worlds into one APT-oriented workflow: discover compatible packages, inspect them, install them natively and track their updates.

> **Not a sandbox:** GitHub `.deb` packages are installed as native system packages. Their maintainer scripts may run with root privileges.

## 🆕 New in 5.0

- **JSON API (schema 1):** `dbp --json` for search (including streamed NDJSON), catalog, inspect, stats, config, doctor, history and transactions — pure JSON on stdout, tokens never emitted. See [docs/JSON-API.md](docs/JSON-API.md).
- **Transactional plans:** installs, removals and updates simulate first, preview their plan, and apply only after explicit confirmation and re-verification; plans can be cancelled and expire after 24 hours.
- **Curated catalog:** deb-get-synchronized entries with descriptions, categories and declared architectures.
- **History, doctor, undo:** every transaction is journaled, `dbp doctor` diagnoses the system, and `dbp undo` reinstalls a verified previous GitHub release after a dry run.

## APT and GitHub in one workflow

| Your goal | Command |
|---|---|
| Discover packages | `dbp search terminal` |
| Inspect an upstream package | `dbp inspect Ruraam/Uraam` |
| Install and track a GitHub release | `dbp install Ruraam/Uraam` |
| Preview updates | `dbp upgrade --dry-run` |
| Automate it | `dbp --json search terminal` |

## ✨ Highlights

| Feature | Description |
|---|---|
| 🔎 **Unified search** | Search APT and compatible GitHub Release assets together. |
| 📦 **Direct install** | Install from APT or a GitHub repository (`owner/repo`). |
| 🎯 **Release selection** | Pin an install to a specific tag with `owner/repo@tag`. |
| 🔍 **Package inspection** | Review release metadata, package contents and maintainer scripts. |
| 🔐 **Integrity checks** | Verify published SHA-256 checksums before installing downloaded packages. |
| 🛡️ **APT safeguards** | Simulate relevant transactions, reject removal plans and use `--no-remove` where applicable. |
| 🔄 **Update tracking** | Check tracked GitHub applications alongside native APT updates. |
| 🧪 **Dry-run** | Preview supported operations before applying changes. |
| 🧾 **JSON API** | Schema-1 `--json` output and streamed `--jsonl` search for automation and GUIs. |
| 📚 **Curated catalog** | synchronized entries with descriptions, categories and declared architectures. |
| 🩺 **Diagnostics & history** | `dbp doctor` health checks and a journal of every transaction. |
| 📌 **Package holds** | Use native `apt-mark hold/unhold`. |
| 🌍 **Localization** | CLI translations: EN, FR, DE, ES, IT and PT. |

## 🚀 Install

**Interactive installer (recommended):**

The installer must come from an immutable release tag, never from the moving `main` branch. Download it, verify its published SHA-256 **before** running it, and inspect it:

```bash
TAG=<release-tag>                 # for example v5.0.0
EXPECTED_SHA256=<published-sha256> # from the release notes / installer.sh.sha256
curl -fsSLO "https://raw.githubusercontent.com/Ruraam/debup/${TAG}/installer.sh"
printf '%s  installer.sh\n' "$EXPECTED_SHA256" | sha256sum -c -
less installer.sh
bash installer.sh
```

**Non-interactive installer:**

```bash
bash installer.sh --yes
```

The installer targets the same pinned release, refuses a release whose tag does not match, and verifies the `.deb` SHA-256 checksum before installing it. It also pins the APT repository key fingerprint `0F43E2925658EB3CAC8BA4B6B3C2F87E36A62AE2` before trusting the repository. A SHA-256 checksum proves **integrity** (the received file is the published one); it is not a signature and does not by itself prove **authenticity** — that comes from the pinned GPG fingerprint or the signed APT repository. Review the installer and its trust prompts before running it.

**Alternative installation via deb-get:**

If you already use [deb-get](https://github.com/wimpysworld/deb-get), debup is available in its official catalogue ([integration PR #2209](https://github.com/wimpysworld/deb-get/pull/2209)).

```bash
deb-get install debup
```

**Upgrade via APT:**

```bash
sudo apt update
sudo apt upgrade debup
```

For release/source installations:

```bash
dbp upgrade
```

## 🖥️ Installer preview

The interactive installer offers three installation paths: the official APT repository, the latest GitHub release, or a local build from source.

<div align="center">
  <img src="assets/installer_menu1.jpg" alt="debup interactive installer showing the three installation methods" width="560">
  <p><em>Choose the installation method that best fits your system.</em></p>
</div>

## ⚡ Quick start

```bash
# Search both package sources
dbp search terminal

# Inspect a project before installation
dbp info Ruraam/Uraam
dbp inspect Ruraam/Uraam

# Install and track a GitHub package
dbp install Ruraam/Uraam

# Install a native APT package
dbp install ripgrep

# Check for updates (also the default action)
dbp

# Apply available updates
dbp upgrade

# Preview without applying changes
dbp upgrade --dry-run

# List tracked GitHub sources
dbp list

# Machine-readable JSON (schema 1)
dbp --json search terminal
dbp --json install Ruraam/Uraam        # plan only: previews, never applies
dbp --json install --apply <transaction_id>
dbp --json plan --cancel <transaction_id>
dbp doctor
dbp history
```

Install a specific upstream release with `dbp install owner/repository@tag`.

## 🧭 Command reference

| Command | Alias | Action |
|---|---|---|
| `install <repo/package>` | `-i`, `-a` | Install a GitHub or APT package |
| `search <query>` | `-s` | Search APT and GitHub |
| `info <owner/repo>` | `-f` | Show release metadata and assets |
| `inspect <owner/repo>` | `-I` | Inspect package files and scripts |
| `update` | `-v`, no argument | Check for updates |
| `upgrade` | `-u` | Apply updates |
| `list` | `-l` | List tracked sources |
| `remove <package>` | `-r` | Purge (simulated and guarded) and untrack a package |
| `pin <package>` / `unpin <package>` | `-p` / `-n` | Hold or unhold a package |
| `stats` | `-S` | Show package, cache and API status |
| `history` | — | Show past transactions |
| `doctor` | — | Diagnose dpkg, sources, cache and quota |
| `token [PAT]` | `-t` | Configure a GitHub token |
| `clean` | `-c` | Clean supported caches |
| `help` | `-h` | Display help |

Global options are command-specific: `--dry-run` / `-d` previews supported operations; `--yes` / `-y` accepts supported prompts; `--json` selects the schema-1 JSON API (add `--jsonl` to `search` to stream NDJSON results). Run `dbp help` for the exact CLI help of your installed version.

## 🔐 Security model

- The APT installer pins the expected primary GPG fingerprint before trusting the repository key.
- The Debup APT archive is pinned below Debian's priority (`Pin-Priority: 100`, `990` for `debup` itself) so a same-name Debian package is never shadowed; repository metadata carries a bounded `Valid-Until`.
- GitHub Release downloads are checked against published SHA-256 checksums when supported.
- A checksum proves consistency with the published checksum file; it does not independently authenticate the publisher.
- Debian maintainer scripts may execute as root. Inspect unfamiliar packages with `dbp inspect`.
- debup simulates relevant APT transactions and refuses unsafe plans (unexpected removals, essential/protected packages); `--no-remove` is also used where applicable.
- Transaction plans are re-verified (staged-file checksum, installed version, fresh APT simulation fingerprint) before applying; stale plans are refused, and abandoned plans can be cancelled or expire after 24 hours.
- Installed packages are native system packages. **debup does not sandbox applications.**

See **[Security, verification and limitations](docs/USER_GUIDE.md#package-inspection-and-integrity)** before installing software from an unfamiliar publisher.

## 📚 Documentation

- **[Complete user & administrator guide (EN)](docs/USER_GUIDE.md)**
- [JSON API reference (EN)](docs/JSON-API.md)
- **[Guide utilisateur et administrateur (FR)](docs/GUIDE_FR.md)**
- **[Guía completa en español](docs/GUIA_ES.md)**
- [Release history](https://github.com/Ruraam/debup/releases)
- [GitHub Actions](https://github.com/Ruraam/debup/actions)
- [Issue tracker](https://github.com/Ruraam/debup/issues)

## 📡 APT repository publishing

Stable GitHub Releases are configured to trigger the reusable APT publisher after the Debian package build. Prereleases are excluded. Publishing requires the repository secret `GPG_PRIVATE_KEY`, whose primary fingerprint must match the value pinned in the installer.

Debup 5.0.0 was published through this path and validated end to end: release build, signed GitHub Pages repository serving 5.0.0, and a client upgrade from the experimental series preserving sources, tokens and tracked packages.

## 🧩 Compatibility

debup targets Debian and Ubuntu-based systems using APT and dpkg. The debup package itself is architecture-independent; GitHub binary selection checks the host architecture and supported asset-name aliases. Compatibility with other Debian-derived environments can vary.

## 🤝 Contributing

Focused pull requests, reproducible bug reports and test cases are welcome. Include your distribution, architecture, debup version and exact command/output when reporting a problem.

## Support debup

If debup is useful, consider starring the repository or sharing it with Debian and Ubuntu users.

## 📄 License

[GNU General Public License v3.0](LICENSE).

<div align="center">

**Built for Debian. Connected to upstream.** 🐧

</div>

## Related projects

- [URAAM](https://github.com/Ruraam/Uraam) — Android ADB application management and debloating toolkit.
- [Omnish](https://github.com/Ruraam/Omnish) — Lightweight terminal file manager and system console.
- [ULPM](https://github.com/Ruraam/ulpm) — Rootless, sandboxed Linux application runtime and LPK package format.
- [BubbleOS](https://github.com/Ruraam/Bubbleos) — Experimental immutable, atomic Linux operating system.
- [BubbleWM](https://github.com/Ruraam/BubbleWM) — Native, lightweight Wayland compositor written in Rust.
- [BubbleTerm](https://github.com/Ruraam/BubbleTerm) — Native Wayland terminal emulator written in Rust.

**Project showcase:** [Ruraam Technologies](https://ruraam.github.io/?v=2) — discover the other projects in the ecosystem.

## Zyq port (experimental)

A Zyq rewrite of debup is available in [`zyq/debup.zyq`](zyq/debup.zyq).

### What is Zyq?

[Zyq](https://github.com/Ruraam/Zyq) is a small, fast interpreted language for scripting/CLI tools (Rust-based runtime, `.zyq` scripts). This port keeps the debup workflow/CLI in Zyq while calling system tools (`apt`, `dpkg`, `curl`, `sha256sum`, etc.) through `run()`.

### Install

1. Install Zyq (see the Zyq project for builds/releases): https://github.com/Ruraam/Zyq
2. Install the port with Zyq:

```sh
git clone https://github.com/Ruraam/debup.git
cd debup
sudo zyq install zyq/debup.zyq debup-zyq --allow-all
```

Then run it like a normal command:

```sh
debup-zyq --help
debup-zyq search ripgrep
debup-zyq --json stats
```

> `zyq install` copies the script to `/usr/local/share/zyq/apps/` and creates the `debup-zyq` command in `/usr/local/bin/` (no manual path/chmod needed). To update, pull the repo and rerun the install command.

### Benchmark (Bash vs Zyq)

Measured on the same machine with `hyperfine --warmup 2 -r 10` (output redirected to `/dev/null`):

| Command | Bash (`debup`) | Zyq (`debup-zyq`) | Result |
|---|---:|---:|---:|
| `help` | 47.4 ms ± 0.9 (5.9 MiB) | 7.2 ms ± 0.6 (6.3 MiB) | Zyq ~6.6x faster |
| `--json stats` | 783.8 ms ± 31.1 (72.8 MiB) | 93.8 ms ± 1.9 (6.5 MiB) | Zyq ~8.4x faster, ~11x less RAM |
| `--json search ripgrep` | 739.2 ms ± 6.6 (86.2 MiB) | 864.8 ms ± 74.4 (86.2 MiB) | Bash ~17% faster (Zyq more variable) |

*Practical CLI benchmark (not a microbenchmark). Both implementations do not perform identical internal work on every command; on `search`, system/catalog cost dominates.*

> Note: this is an experimental port of the core debup CLI/workflow; the original Bash version remains the reference implementation.
