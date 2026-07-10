[ [🇫🇷 Français](README.md) ]&nbsp;&nbsp;•&nbsp;&nbsp;[ 🇬🇧 **English** ]

# Phalanx

[![Shell](https://img.shields.io/badge/Shell-Bash%204.4%2B-4EAA25?style=flat-square&logo=gnubash)](https://www.gnu.org/software/bash/)
[![ShellCheck](https://img.shields.io/badge/ShellCheck-blocking%20gate-10B981?style=flat-square)](https://www.shellcheck.net/)
[![CI](https://img.shields.io/badge/CI-ubuntu%2022.04%20·%20bash%204.4→5.2-2563EB?style=flat-square)](.github/workflows/ci.yml)
[![Target](https://img.shields.io/badge/Target-EC2%20·%20Linux-F59E0B?style=flat-square)](commands/harden.sh)
[![Licence](https://img.shields.io/badge/Licence-MIT-6B7280?style=flat-square)](LICENSE)

Linux hardening and security audit tool written in **pure Bash**. Phalanx hardens EC2 instances and generic Linux servers through five independent modules: SSH, firewall, fail2ban, sysctl parameters, and security state audit. Each module is idempotent, reversible, and auditable.

---

## Architecture

```
phalanx                     ← Entry point: PHALANX_ROOT resolution, command dispatch
install.sh                  ← Local and remote installer
                              INSTALL_DIR=/usr/local/share/phalanx
                              BIN_DIR=/usr/local/bin  (symlink → phalanx)

core/
├── colors.sh               ← ANSI palette (variables declared -gr)
├── logger.sh               ← Structured logging (levels, timestamps, file output, spinner)
├── utils.sh                ← Common functions (version, OS, EC2 IMDS, network)
└── config.sh               ← Configuration loading + default values

commands/
├── discover.sh             ← Security state audit (--output text|json)
└── harden.sh               ← Hardening rule application (--output text|json)

tests/
└── *.sh                    ← Internal test suite (custom Bash framework)
```

**Golden rule**: every source file sets `set -euo pipefail` on the first line. Arithmetic expressions used as boolean tests use `if (( expr )); then` — never `(( expr )) && cmd` as a standalone statement (exit code 1 triggers `set -e`).

---

## Requirements

| Component | Version | Role |
|---|---|---|
| Bash | 4.4 minimum | Associative arrays, `declare -gA`, `nameref` |
| ShellCheck | any | Lint (blocking CI gate) |
| `iptables` / `ufw` | — | Firewall (optional, target-dependent) |
| `fail2ban` | — | Brute-force protection (optional) |
| `systemctl` | — | Service reloading |

---

## Installation

### Local

```bash
git clone https://github.com/subilmondesir/phalanx.git
cd phalanx
sudo bash install.sh
```

The script places files in `/usr/local/share/phalanx/` and creates a symlink at `/usr/local/bin/phalanx`. Configuration files are installed with `chmod 600`.

### Remote (one-liner)

```bash
curl -fsSL https://raw.githubusercontent.com/subilmondesir/phalanx/main/install.sh | sudo bash
```

---

## Commands

### Overview

```bash
phalanx <command> [flags]
```

| Command | Role |
|---|---|
| `discover` | Audits the current security state without modifying the system |
| `harden` | Applies hardening rules |
| `version` | Displays the version |
| `help` | Displays help |

---

### `discover` — Security audit

```bash
phalanx discover [--target ec2|linux] [--output text|json] [--remote HOST]
```

| Flag | Default | Description |
|---|---|---|
| `--target`, `-t` | `ec2` | Discovery mode: `ec2` (with IMDS) or `linux` (without IMDS) |
| `--output`, `-o` | `text` | Output format: `text` or `json` |
| `--remote` | — | Remote SSH host to audit |

In `--target ec2` mode, Phalanx queries the AWS IMDS service (`169.254.169.254`) to retrieve instance metadata. In `--target linux` mode, IMDS is short-circuited — no network attempt is made toward the AWS endpoint.

In `--output json` mode, **all stdout output is suppressed** via fd 3 redirection (`exec 3>&1 1>/dev/null`) and restored just before the JSON is emitted (`exec 1>&3 3>&-`). Error and progress messages go through stderr.

#### Examples

```bash
# Interactive audit on an EC2 instance
phalanx discover

# Generic Linux server audit, JSON output
phalanx discover --target linux --output json

# JSON output for CI consumption
phalanx discover --output json | jq '.security.score'

# Remote audit
phalanx discover --remote user@10.0.0.42
```

#### JSON schema — `discover`

```json
{
  "report": {
    "version": "1.2.0",
    "timestamp": "2026-07-09T14:30:00+00:00",
    "type": "security_analysis"
  },
  "system": {
    "os": "Ubuntu 22.04 LTS",
    "hostname": "web-prod-01",
    "is_ec2": true,
    "local_ip": "10.0.1.42",
    "public_ip": "52.47.123.45",
    "ssh_port": "22"
  },
  "security": {
    "score": 65,
    "max_score": 100,
    "percentage": 65,
    "level": "average",
    "firewall_active": true,
    "firewall_type": "iptables"
  },
  "issues": [
    "SSH port 22 exposed to brute-force",
    "fail2ban not installed"
  ],
  "recommendations": [
    "Change SSH port (--ssh-port 2222)",
    "Install fail2ban"
  ]
}
```

Score levels: `critical` (< 30) · `poor` (30–49) · `average` (50–69) · `good` (70–89) · `excellent` (≥ 90).

---

### `harden` — Hardening

```bash
phalanx harden [--target ec2|linux] [--output text|json] [--dry-run]
               [--skip-ssh] [--skip-firewall] [--skip-fail2ban] [--skip-sysctl]
               [--ssh-port PORT] [--force] [--restore]
```

| Flag | Default | Description |
|---|---|---|
| `--target`, `-t` | `ec2` | Hardening profile: `ec2` or `linux` |
| `--output`, `-o` | `text` | Output format: `text` or `json` |
| `--dry-run` | `false` | Simulate changes without applying them |
| `--ssh-port` | `2222` | Target SSH port |
| `--force` | `false` | Skip interactive confirmations |
| `--restore` | — | Restore from the last backup |
| `--skip-*` | — | Exclude a specific module |

SSH, firewall, fail2ban, and sysctl modules are all enabled by default. Each module runs independently; the failure of one does not abort the others.

#### Examples

```bash
# Interactive EC2 hardening (default mode)
sudo phalanx harden

# Full dry-run with JSON report
sudo phalanx harden --dry-run --output json

# Apply SSH only on port 2222
sudo phalanx harden --skip-firewall --skip-fail2ban --skip-sysctl --ssh-port 2222

# Restore the configuration from before the last harden
sudo phalanx harden --restore
```

#### JSON schema — `harden`

```json
{
  "report": {
    "version": "1.2.0",
    "timestamp": "2026-07-09T14:35:22+00:00",
    "type": "hardening_run",
    "status": "completed",
    "signal": ""
  },
  "config": {
    "dry_run": false,
    "target": "ec2",
    "ssh_port": "2222",
    "backup_dir": "/var/backups/phalanx/20260709_143500"
  },
  "modules": {
    "ssh": "applied",
    "firewall": "applied",
    "fail2ban": "skipped",
    "sysctl": "applied"
  }
}
```

Per-module status values: `applied` · `skipped` · `failed`.

On interruption, `"status"` becomes `"interrupted"` and `"signal"` is populated with `"SIGINT"` or `"SIGTERM"`.

---

## M5 — Transactional mechanism (trap + rollback)

Hardening modifies critical system files. Any interruption (`SIGINT`, `SIGTERM`) during mutations can leave the system in an inconsistent state. Phalanx's transactional mechanism prevents this.

### Sequence

```
phalanx_cmd_harden()
    │
    ├─ _harden_backup()          ← Copies sshd_config, sysctl.conf, limits.conf, iptables
    │                               into _HARDEN_BACKUP_DIR (unique timestamp)
    │
    ├─ trap '_harden_cleanup INT' SIGINT
    ├─ trap '_harden_cleanup TERM' SIGTERM
    │                            ← TRAP SET — beginning of the mutation zone
    │
    ├─ _harden_ssh()
    ├─ _harden_firewall()
    ├─ _harden_fail2ban()
    ├─ _harden_sysctl()
    │                            ← END of the mutation zone
    ├─ trap - SIGINT SIGTERM     ← TRAP CLEARED
    └─ nominal exit
```

### Behaviour on interruption

When `SIGINT` or `SIGTERM` is received, `_harden_cleanup()` executes in order:

1. **File restoration** — copies each backup to its original destination, file by file. Idempotent: no-op if the backup is absent (interruption before mutations started).
2. **Service reload** — `systemctl reload sshd` if `sshd_config` was modified, `sysctl -p` if `sysctl.conf` was modified, `iptables-restore` if firewall rules were modified.
3. **stdout restoration** (JSON mode only) — `exec 1>&3 3>&-` to recover stdout before emitting the interruption JSON.
4. **Report emission** — JSON with `"status": "interrupted"` and `"signal": "SIGINT"`, or console message on stderr.
5. **Exit 130** — POSIX convention (128 + signal 2) for SIGINT, signalling a deliberate interruption.

In `--dry-run` mode, `_harden_cleanup()` skips file restoration (nothing was modified).

---

## Test suite

```bash
cd tests/
bash run_all.sh
```

Expected result: **5/5 PASS**.

Tests cover: core module loading, OS detection, security scoring, JSON generation (discover + harden), trap behaviour on simulated interruption.

---

## Continuous integration

The CI pipeline (`.github/workflows/ci.yml`) runs the following steps on every push:

| Job | Steps |
|---|---|
| `shellcheck` | `shellcheck commands/*.sh` — **blocking gate** |
| `tests` | Internal suite on `ubuntu-latest` and `ubuntu-22.04` |
| `security` | Static security scan |
| `compatibility` | Bash **4.4 · 5.0 · 5.1 · 5.2** via Docker |
| `release` | `tar.gz` archive + `sha256` (on tag) |

ShellCheck is the only blocking gate: no PR merges with any warning.

---

## Robust arithmetic — internal rule

Any arithmetic expression used for control flow must use `if` syntax:

```bash
# INCORRECT — (( expr )) returns exit 1 when false, triggers set -e
(( score >= 30 )) && level="poor"

# CORRECT
if (( score >= 30 )); then level="poor"; fi
```

This is enforced by the test suite (regression test on `logger.sh` and `discover.sh`).

---

## Licence

MIT — see [LICENSE](LICENSE).
