[ 🇫🇷 **Français** ]&nbsp;&nbsp;•&nbsp;&nbsp;[ [🇬🇧 English](README.en.md) ]

# Phalanx

[![Shell](https://img.shields.io/badge/Shell-Bash%204.4%2B-4EAA25?style=flat-square&logo=gnubash)](https://www.gnu.org/software/bash/)
[![ShellCheck](https://img.shields.io/badge/ShellCheck-gate%20bloquant-10B981?style=flat-square)](https://www.shellcheck.net/)
[![CI](https://img.shields.io/badge/CI-ubuntu%2022.04%20·%20bash%204.4→5.2-2563EB?style=flat-square)](.github/workflows/ci.yml)
[![Cible](https://img.shields.io/badge/Cible-EC2%20·%20Linux-F59E0B?style=flat-square)](commands/harden.sh)
[![Licence](https://img.shields.io/badge/Licence-MIT-6B7280?style=flat-square)](LICENSE)

Outil de hardening et d'audit de sécurité Linux écrit en **Bash pur**. Phalanx durcit les instances EC2 et les serveurs Linux génériques via cinq modules indépendants : SSH, pare-feu, fail2ban, paramètres sysctl et audit de l'état de sécurité. Chaque module est idempotent, annulable et auditable.

---

## Architecture

```
phalanx                     ← Entrée : résolution de PHALANX_ROOT, dispatch de commandes
install.sh                  ← Installateur local et remote
                              INSTALL_DIR=/usr/local/share/phalanx
                              BIN_DIR=/usr/local/bin  (symlink → phalanx)

core/
├── colors.sh               ← Palette ANSI (variables déclarées -gr)
├── logger.sh               ← Log structuré (niveaux, timestamps, sortie fichier, spinner)
├── utils.sh                ← Fonctions communes (version, OS, EC2 IMDS, réseau)
└── config.sh               ← Chargement de configuration + valeurs par défaut

commands/
├── discover.sh             ← Audit de l'état de sécurité (--output text|json)
└── harden.sh               ← Application des règles de durcissement (--output text|json)

tests/
└── *.sh                    ← Suite de tests interne (framework Bash maison)
```

**Règle d'or** : chaque fichier source `set -euo pipefail` en première ligne. Les expressions arithmétiques en test booléen utilisent `if (( expr )); then` — jamais `(( expr )) && cmd` en statement standalone (exit code 1 déclenche `set -e`).

---

## Prérequis

| Composant | Version | Rôle |
|---|---|---|
| Bash | 4.4 minimum | Tableaux associatifs, `declare -gA`, `nameref` |
| ShellCheck | toute | Lint (gate CI bloquant) |
| `iptables` / `ufw` | — | Pare-feu (optionnel selon cible) |
| `fail2ban` | — | Protection brute-force (optionnel) |
| `systemctl` | — | Rechargement de services |

---

## Installation

### Locale

```bash
git clone https://github.com/subilmondesir/phalanx.git
cd phalanx
sudo bash install.sh
```

Le script positionne les fichiers dans `/usr/local/share/phalanx/` et crée un symlink `/usr/local/bin/phalanx`. Les fichiers de configuration sont installés avec `chmod 600`.

### Remote (one-liner)

```bash
curl -fsSL https://raw.githubusercontent.com/subilmondesir/phalanx/main/install.sh | sudo bash
```

---

## Commandes

### Vue d'ensemble

```bash
phalanx <commande> [flags]
```

| Commande | Rôle |
|---|---|
| `discover` | Audite l'état de sécurité courant sans modifier le système |
| `harden` | Applique les règles de durcissement |
| `version` | Affiche la version |
| `help` | Affiche l'aide |

---

### `discover` — Audit de sécurité

```bash
phalanx discover [--target ec2|linux] [--output text|json] [--remote HOST]
```

| Flag | Défaut | Description |
|---|---|---|
| `--target`, `-t` | `ec2` | Mode de découverte : `ec2` (avec IMDS) ou `linux` (sans IMDS) |
| `--output`, `-o` | `text` | Format de sortie : `text` ou `json` |
| `--remote` | — | Hôte SSH distant à auditer |

En mode `--target ec2`, Phalanx interroge le service IMDS AWS (`169.254.169.254`) pour récupérer les métadonnées d'instance. En mode `--target linux`, le court-circuit IMDS est actif — aucune tentative de connexion réseau vers l'endpoint AWS.

En mode `--output json`, **tout affichage sur stdout est inhibé** via redirection sur fd 3 (`exec 3>&1 1>/dev/null`) et restauré juste avant l'émission du JSON final (`exec 1>&3 3>&-`). Les messages d'erreur et de progression passent par stderr.

#### Exemples

```bash
# Audit interactif sur une instance EC2
phalanx discover

# Audit serveur Linux générique, sortie JSON
phalanx discover --target linux --output json

# Audit JSON exploitable par CI
phalanx discover --output json | jq '.security.score'

# Audit distant
phalanx discover --remote user@10.0.0.42
```

#### Schéma JSON — `discover`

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
    "SSH port 22 expose au brute-force",
    "fail2ban non installé"
  ],
  "recommendations": [
    "Changer le port SSH (--ssh-port 2222)",
    "Installer fail2ban"
  ]
}
```

Niveaux de score : `critical` (< 30) · `poor` (30–49) · `average` (50–69) · `good` (70–89) · `excellent` (≥ 90).

---

### `harden` — Durcissement

```bash
phalanx harden [--target ec2|linux] [--output text|json] [--dry-run]
               [--skip-ssh] [--skip-firewall] [--skip-fail2ban] [--skip-sysctl]
               [--ssh-port PORT] [--force] [--restore]
```

| Flag | Défaut | Description |
|---|---|---|
| `--target`, `-t` | `ec2` | Profil de durcissement : `ec2` ou `linux` |
| `--output`, `-o` | `text` | Format de sortie : `text` ou `json` |
| `--dry-run` | `false` | Simule les modifications sans les appliquer |
| `--ssh-port` | `2222` | Port SSH cible |
| `--force` | `false` | Passe les confirmations interactives |
| `--restore` | — | Restaure depuis le dernier backup |
| `--skip-*` | — | Exclut un module spécifique |

Les modules SSH, pare-feu, fail2ban et sysctl sont activés par défaut. Chaque module est exécuté de manière indépendante ; l'échec de l'un n'interrompt pas les suivants.

#### Exemples

```bash
# Durcissement interactif EC2 (mode par défaut)
sudo phalanx harden

# Dry-run complet avec rapport JSON
sudo phalanx harden --dry-run --output json

# Appliquer uniquement SSH sur port 2222
sudo phalanx harden --skip-firewall --skip-fail2ban --skip-sysctl --ssh-port 2222

# Restaurer la configuration d'avant le dernier harden
sudo phalanx harden --restore
```

#### Schéma JSON — `harden`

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

Valeurs de statut par module : `applied` · `skipped` · `failed`.

---

## M5 — Mécanisme transactionnel (trap + rollback)

Le durcissement modifie des fichiers système critiques. Toute interruption (`SIGINT`, `SIGTERM`) pendant les mutations peut laisser le système dans un état incohérent. Le mécanisme transactionnel de Phalanx l'en protège.

### Séquence

```
phalanx_cmd_harden()
    │
    ├─ _harden_backup()          ← Copie sshd_config, sysctl.conf, limits.conf, iptables
    │                               dans _HARDEN_BACKUP_DIR (horodatage unique)
    │
    ├─ trap '_harden_cleanup INT' SIGINT
    ├─ trap '_harden_cleanup TERM' SIGTERM
    │                            ← TRAP POSÉ — début de la zone de mutations
    │
    ├─ _harden_ssh()
    ├─ _harden_firewall()
    ├─ _harden_fail2ban()
    ├─ _harden_sysctl()
    │                            ← FIN de la zone de mutations
    ├─ trap - SIGINT SIGTERM     ← TRAP LIBÉRÉ
    └─ sortie nominale
```

### Comportement sur interruption

Lors de la réception de `SIGINT` ou `SIGTERM`, `_harden_cleanup()` exécute dans l'ordre :

1. **Restauration des fichiers** — copie chaque backup vers sa destination d'origine, fichier par fichier. Opération idempotente : no-op si le backup est absent (interruption pré-mutations).
2. **Rechargement des services** — `systemctl reload sshd` si `sshd_config` a été modifié, `sysctl -p` si `sysctl.conf` a été modifié, `iptables-restore` si les règles pare-feu ont été modifiées.
3. **Restauration stdout** (mode JSON uniquement) — `exec 1>&3 3>&-` pour récupérer stdout avant d'émettre le JSON d'interruption.
4. **Émission du rapport** — JSON avec `"status": "interrupted"` et `"signal": "SIGINT"`, ou message console sur stderr.
5. **Exit 130** — convention POSIX (128 + signal 2) pour SIGINT, indiquant une interruption volontaire.

En mode `--dry-run`, `_harden_cleanup()` saute la restauration des fichiers (rien n'a été modifié).

---

## Framework de tests

```bash
cd tests/
bash run_all.sh
```

Résultats attendus : **5/5 PASS**.

Les tests couvrent : chargement des modules core, détection d'OS, score de sécurité, génération JSON (discover + harden), comportement du trap sur interruption simulée.

---

## Intégration continue

Le pipeline CI (`.github/workflows/ci.yml`) exécute les étapes suivantes sur chaque push :

| Job | Étapes |
|---|---|
| `shellcheck` | `shellcheck commands/*.sh` — **gate bloquant** |
| `tests` | Suite interne sur `ubuntu-latest` et `ubuntu-22.04` |
| `security` | Scan de sécurité statique |
| `compatibility` | Bash **4.4 · 5.0 · 5.1 · 5.2** via Docker |
| `release` | Archive `tar.gz` + `sha256` (sur tag) |

ShellCheck est le seul gate bloquant : aucune PR ne passe sans un score zero-warning.

---

## Arithmétique robuste — règle interne

Toute expression arithmétique utilisée à des fins de contrôle de flux doit utiliser la syntaxe `if` :

```bash
# INCORRECT — (( expr )) retourne exit 1 si faux, déclenche set -e
(( score >= 30 )) && level="poor"

# CORRECT
if (( score >= 30 )); then level="poor"; fi
```

Ce point est validé par la suite de tests (test de régression sur `logger.sh` et `discover.sh`).

---

## Licence

MIT — voir [LICENSE](LICENSE).
