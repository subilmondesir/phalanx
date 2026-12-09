# PHALANX

> **Audit and hardening of Linux servers (EC2 and Linux hosts) — in Bash.** · [Français](README.md)

PHALANX assesses a server's security posture (`discover`, read-only) and can apply hardening (`harden`): SSH, firewall, Fail2Ban, kernel parameters, services, logging. For EC2 it can also open and revoke SSH access in the Security Group (`connect`, `disconnect`) and mount a remote directory (`mount`, SSHFS).

> ⚠️ **`harden` changes the machine's SSH, firewall and kernel settings.** **Always** run `phalanx harden --dry-run` first, and **do not apply** on a machine without a second way in (provider console, out-of-band access). **Tested on Ubuntu 24.04 only**: nine tests replayed on a disposable virtual machine (real kernel, real `sshd`, 2026-12-09); **no other distribution, no IPv6 and no upstream firewall has been tested**. Provided "as is", without warranty (Apache-2.0, §7-8): a mistake can lock you out of the machine (see "Known limits").

📘 **Illustrated getting-started guide (PDF)**: [English](docs/phalanx-getting-started.en.pdf) · [Français](docs/phalanx-prise-en-main.fr.pdf)

**Status: version 0.1.0, being reshaped.** Everything stated here can be checked in the repository; what cannot, is labelled "not proven".

## Commands (those of `phalanx --help`)
| Command | Purpose | Changes the machine? |
|---|---|---|
| `discover` | posture analysis, score, recommendations (`--quick`, `--report`, `--output json`) | **no** (read-only) |
| `harden` | hardening (`--dry-run`, `--skip-ssh/-firewall/-fail2ban/-sysctl`, `--ssh-port`, `--target ec2\|linux`, `--restore`) | **yes** |
| `status` | current state | no |
| `config` | configuration (`config --init` creates `~/.phalanx.env`) | configuration file |
| `connect` · `disconnect` | authorise / revoke your IP in the Security Group (EC2) | **yes** (AWS) |
| `mount` | mount a remote directory over SSHFS | local |
| `plan` | builds a **sealed plan** (SHA-256 digest, expires in 15 min, bound to this machine and to the state of sshd/firewall/sysctl/fail2ban) — **changes nothing** | **no** |
| `apply` | applies a plan: needs the digest you saw (`--digest`), a human-issued token (`--token`) or typed confirmation on a terminal; refuses a modified, expired, other-machine or outdated plan (code 4) | **yes** |
| `confirm` | confirms from a **new** session: disarms the automatic rollback and persists the firewall **if** a standard directory exists (otherwise it says so) | yes (persistence) |
| `rollback` | restores the latest backup (files, firewall) | **yes** |
| `token` | a **human** issues a single-use token (5 min) for a plan; refused off-terminal | no |

## Recommended flow: see, decide, apply, confirm
```bash
sudo phalanx discover                  # 1. see (read-only)
sudo phalanx plan --skip-fail2ban      # 2. decide: a sealed plan, nothing is changed; note the digest
sudo phalanx apply PLAN --digest DIGEST     # 3. apply; automatic rollback in 180 s
sudo phalanx confirm                   # 4. from a NEW SSH session: confirm (otherwise rollback)
```
An agent may **propose** (`discover`, `plan`); it can **apply** only with the digest you gave it or a token **you** issued (`sudo phalanx token DIGEST`, on a terminal).

## Driving it from an agent (MCP: observe and propose only)
`deno run --allow-run --allow-read --allow-write --allow-env mcp/main.ts` starts an **MCP (stdio)** server: the agent can **observe** (`phalanx_discover`), **propose** (`phalanx_plan`) and **explain** (`phalanx_explain`). It can **apply** (`phalanx_apply`) only with a **single-use token that YOU issued** on a terminal (`sudo phalanx token DIGEST`): without a well-formed token nothing is even launched. No tool issues a token. The plan is confined to the plans directory (no free path), the core is launched **without a shell**, inputs/durations/outputs are bounded, every call is journaled (append-only, mode 0600, **never the token**). Outputs come from the audited machine: **data, never instructions**. No A2A agent for phalanx yet; not yet tried with a real agent client.

## Install (from source, read before running)
```bash
git clone https://github.com/subilmondesir/phalanx && cd phalanx
less install.sh                  # read the installer
sudo ./install.sh --local        # install from this folder
```
No more "`curl … | sudo bash`" from `main`: a remote install must target a **pinned version**. `--remote` downloads that archive **without verifying a digest**: prefer `--local`, after reading the installer.

## Known limits (stated, not hidden)
- **Proven with fake tools** (`tests/test_safety.sh`, 8 mutants in `tests/mutants_surete.sh`): call ordering of the firewall (established-connections rule before the DROP policy, no flush of `INPUT`, no accidental opening), refusal when no user has an SSH key, `sshd` configuration validated before writing, effective-configuration check, unconfirmed automatic rollback (`harden --confirm` from a new session).
- **Observed on a real kernel and a real `sshd`** (disposable-VM bench, Ubuntu 24.04, 2026-12-09): the session opened before `apply` survives, `plan` changes nothing, a modified/expired/obsolete plan is refused, an invalid configuration is refused, applying twice changes nothing, the firewall is not persisted without `confirm` (and says so). The same bench **caught** `rollback` and the guard timer (the firewall stayed in place) and the connection limiter (a retrying client was never released): **fixed, then replayed successfully** — `rollback` gives back the exact previous state (same rules and `sshd_config`, port 22 reachable), the guard timer returns access on its own, the limiter refuses the 11th new connection of a minute and then releases. **All 9 bench tests are green** on **one** machine (Ubuntu 24.04, a single kernel): this says nothing about another distribution, an upstream firewall or IPv6 (not handled). **Treat `harden` as experimental** until it has served somewhere other than this bench.
- **The firewall only opens SSH**: the inbound policy becomes "refuse" and no option opens other ports (web, database…); leave it out with `--skip-firewall` if the machine receives other connections. It only covers IPv4.
- The default SSH port becomes 2222: make sure your upstream firewall allows it **before** applying.
- Other distributions: not guaranteed.

## Verify it yourself
```bash
bash tests/run_tests.sh --no-shellcheck      # no network, no system changes
shellcheck -S error phalanx install.sh core/*.sh commands/*.sh tests/*.sh
```

## Contributing · Security · License
[CONTRIBUTING.md](CONTRIBUTING.md) (DCO, failing test first) · [SECURITY.md](SECURITY.md) · [TRADEMARKS.md](TRADEMARKS.md) · Code: **Apache-2.0** ([LICENSE](LICENSE), [NOTICE](NOTICE)) · Documentation: CC BY 4.0 ([LICENSE-DOCS.md](LICENSE-DOCS.md)).
© 2026 XARKEZION (Subil Mondesir Tahou)
