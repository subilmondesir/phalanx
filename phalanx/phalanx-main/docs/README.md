# 🛡️ PHALANX v1.0.0

> **AWS EC2 Guardian Infrastructure Suite**

🇫🇷*Comme la formation militaire grecque impénétrable, un bouclier unifié où chaque composant protège les autres.*
🇬🇧*Like the impenetrable Greek military formation, a unified shield where each component protects the others.*

[![Bash](https://img.shields.io/badge/Bash-4.0+-green.svg)](https://www.gnu.org/software/bash/)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![ShellCheck](https://img.shields.io/badge/ShellCheck-passing-brightgreen.svg)](https://www.shellcheck.net/)


## 📋 Table des matières || Table of Contents

🇫🇷
- [Fonctionnalités](#-fonctionnalités)
- [Installation](#-installation)
- [Configuration](#-configuration)
- [Commandes](#-commandes)
- [Architecture](#-architecture)
- [Exemples d'utilisation](#-exemples-dutilisation)
- [Contribution](#-contribution)

🇬🇧
- [Features](#-features)
- [Installation](#-installation)
- [Configuration](#-configuration)
- [Commands](#-commands)
- [Architecture](#-architecture)
- [Usage Examples](#-usage-examples)
- [Contribution](#-contribution)


## ✨ Fonctionnalités || Features

🇫🇷
| Commande | Description |
|----------|-------------|
| `connect` | Connexion SSH avec autorisation automatique du Security Group |
| `disconnect` | Révocation des règles SSH du Security Group |
| `mount` | Montage SSHFS d'un répertoire EC2 distant |
| `discover` | Découverte et analyse de sécurité du système |
| `harden` | Durcissement sécurisé complet de l'instance |

🇬🇧
| Command | Description |
|---------|-------------|
| `connect` | SSH connection with automatic Security Group authorization |
| `disconnect` | Revocation of SSH rules from the Security Group |
| `mount` | SSHFS mount of a remote EC2 directory |
| `discover` | System security discovery and analysis |
| `harden` | Complete secure hardening of the instance |


### Points forts || Highlights

🇫🇷
- 🎨 **Interface unifiée** — Une seule CLI pour toutes les opérations
- 🔐 **Sécurité par défaut** — Validation robuste, permissions strictes
- ⚡ **Zero dépendances externes** — Bash 4.0+ et AWS CLI uniquement
- 📊 **Logging structuré** — Niveaux DEBUG à FATAL, sortie fichier optionnelle
- 🧩 **Architecture modulaire** — Core réutilisable, commandes indépendantes

🇬🇧
- 🎨 **Unified Interface** — A single CLI for all operations
- 🔐 **Secure by Default** — Robust validation, strict permissions
- ⚡ **Zero External Dependencies** — Bash 4.0+ and AWS CLI only
- 📊 **Structured Logging** — DEBUG to FATAL levels, optional file output
- 🧩 **Modular Architecture** — Reusable core, independent commands

## 📦 Installation

### Prérequis || Prerequisites

- Bash 4.0+
- AWS CLI configuré (`aws configure`)
- `curl`, `jq` (recommandé)

### Installation rapide || Quick Install

```bash
# Clone le repository || Clone the repository
git clone https://github.com/subilmondesir/phalanx.git
cd phalanx

# Rend le script exécutable || Make the script executable
chmod +x phalanx

# Optionnel: lien symbolique global || Optional: global symlink
sudo ln -s $(pwd)/phalanx /usr/local/bin/phalanx
```

### Vérification || Verification

```bash
phalanx --version
phalanx status
```

---

## ⚙️ Configuration

### Initialisation || Initialization

```bash
# Génère le fichier de configuration || Generates the configuration file
phalanx config --init

# Édite la configuration || Edits the configuration
phalanx config --edit
```

### Fichier de configuration || Configuration File

Le fichier `~/.phalanx.env` contient toutes les variables :

```bash
# AWS
export AWS_PROFILE="default"
export AWS_REGION="eu-west-1"
export AWS_INSTANCE_ID="i-0123456789abcdef0"
export AWS_SG_ID="sg-0123456789abcdef0"

# SSH
export AWS_SSH_USER="ec2-user"
export AWS_SSH_PORT="22"
export AWS_KEY_PATH="~/.ssh/my-key.pem"

# Hardening
export SSH_NEW_PORT="2222"
export F2B_BANTIME="7200"
export F2B_MAXRETRY="3"
```

### Ordre de priorité || Priority Order

1. `./.phalanx.env` (local au projet)
2. `~/.phalanx.env` (utilisateur)
3. `~/.config/phalanx/.env` (XDG)
4. `/etc/phalanx/.env` (système)

---

## 🎯 Commandes || Commands

### `phalanx connect`

Connexion SSH avec autorisation automatique de votre IP dans le Security Group.
SSH connection with automatic authorization of your IP in the Security Group.

```bash
phalanx connect

# Options
phalanx connect --instance i-xxxxx
phalanx connect --key ~/.ssh/other-key.pem
```

🇫🇷
**Workflow :**
1. Détecte votre IP publique
2. Autorise l'IP dans le Security Group
3. Établit la connexion SSH
4. À la déconnexion, révoque automatiquement l'IP

🇬🇧
**Workflow:**
1. Detects your public IP
2. Authorizes the IP in the Security Group
3. Establishes the SSH connection
4. Automatically revokes the IP upon disconnection


### `phalanx disconnect`

Révoque manuellement les règles SSH précédemment autorisées.
Manually revokes previously authorized SSH rules.

```bash
phalanx disconnect
```

### `phalanx mount`

Monte un répertoire distant via SSHFS.
Mounts a remote directory via SSHFS.

```bash
phalanx mount

# Options
phalanx mount --remote /home/ec2-user/data
phalanx mount --local ~/ec2-data
phalanx mount --unmount
```

### `phalanx discover`

Analyse le système et évalue la posture de sécurité.
Analyzes the system and evaluates its security posture.

```bash
phalanx discover

# Génère un rapport JSON || Generates a JSON report
phalanx discover --report /tmp/security-report.json
```

### `phalanx harden`

Applique un durcissement sécurisé complet.
Applies complete secure hardening.

```bash
phalanx harden

# Options
phalanx harden --ssh-port 2222
phalanx harden --enable-fail2ban
phalanx harden --firewall-only
phalanx harden --dry-run
```

🇫🇷
**Actions de durcissement :**
- Configuration SSH sécurisée
- Installation/configuration Fail2Ban
- Règles iptables strictes
- Optimisations sysctl
- Mises à jour automatiques

🇬🇧
**Hardening Actions:**
* Secure SSH configuration
* Fail2Ban installation/configuration
* Strict iptables rules
* Sysctl optimizations
* Automatic updates

### `phalanx config`

Gestion de la configuration.
Configuration management.

```bash
phalanx config          # Affiche la configuration || Displays the configuration
phalanx config --init   # Génère le template || Generates the template
phalanx config --edit   # Ouvre dans l'éditeur || Opens in editor
```

### `phalanx status`

Affiche le statut actuel du système.
Displays the current system status.

```bash
phalanx status
```

---

## 🏗️ Architecture

```
phalanx/
├── phalanx                     # 🎯 Point d'entrée CLI (executable) || CLI entry point (executable)
│
├── core/                       # 🧱 Fondations partagées || Shared foundations
│   ├── colors.sh               # Palette visuelle unifiée || Unified visual palette
│   ├── logger.sh               # Système de logging structuré || Structured logging system
│   ├── validators.sh           # Validation IP/CIDR/AWS || IP/CIDR/AWS validation
│   ├── aws.sh                  # Helpers AWS CLI || AWS CLI helpers
│   └── config.sh               # Gestion configuration || Configuration management
│
├── commands/                   # ⚔️ Commandes tactiques || Tactical commands
│   ├── connect.sh              # phalanx connect
│   ├── disconnect.sh           # phalanx disconnect
│   ├── mount.sh                # phalanx mount
│   ├── discover.sh             # phalanx discover
│   └── harden.sh               # phalanx harden
│
├── config/
│   └── .phalanx.env.example    # Template configuration || Configuration template
│
├── docs/
│   └── README.md               # Documentation complète || Complete documentation
│
└── tests/                      # 🧪 Tests unitaires || Unit tests
└── test_validators.sh

```

### Modules Core || Core Modules

| Module       | Responsabilité || Responsibility |
|--------------|----------------|----------------|
| `colors.sh`      | Palette PHALANX, icônes, formatage || PHALANX palette, icons, formatting |
| `logger.sh`      | Niveaux de log, timestamps, sortie fichier || Log levels, timestamps, file output |
| `validators.sh`  | Validation IP, CIDR, AWS IDs, fichiers || IP, CIDR, AWS IDs, file validation |
| `config.sh`      | Chargement .env, état persistant || .env loading, persistent state |
| `aws.sh`         | Wrappers AWS CLI, gestion EC2/SG || AWS CLI wrappers, EC2/SG management |

---

## 💡 Exemples d'utilisation || Usage Examples

### Workflow complet de connexion || Complete Connect Workflow

```bash
# 1. Configuration initiale (une seule fois) || Initial setup (one-time)
phalanx config --init
nano ~/.phalanx.env

# 2. Vérification || Verification
phalanx status

# 3. Connexion
phalanx connect
# ... travail sur l'instance ... || ... work on the instance ...
# exit (révocation automatique) || (automatic revocation)
```

### Montage de développement || Development Mounting

```bash
# Monte le répertoire de travail || Mounts the working directory
phalanx mount --remote /home/ec2-user/myproject --local ~/dev/myproject

# Travaille localement avec ton éditeur favori || Work locally with your favorite editor
code ~/dev/myproject

# Démonte || Unmounts
phalanx mount --unmount
```

### Durcissement d'une nouvelle instance || Hardening a New Instance

```bash
# 1. Analyse initiale || Initial discovery
phalanx discover

# 2. Durcissement (mode dry-run d'abord) || Hardening (dry-run first)
phalanx harden --dry-run

# 3. Application
phalanx harden --ssh-port 2222

# 4. Mise à jour de la configuration || Update configuration
export AWS_SSH_PORT=2222
phalanx connect
```

## 🔧 Options globales || Global Options

| Option        | Description || Description |
|---------------|-------------|-------------|
| `-h, --help`      | Affiche l'aide || Displays help |
| `-v, --version`   | Affiche la version || Displays version |
| `--debug`         | Active le logging DEBUG || Enables DEBUG logging |
| `--no-color`      | Désactive les couleurs || Disables colors |

---

## 🤝 Contribution

🇫🇷 Les contributions sont les bienvenues ! Voir [CONTRIBUTING.md](CONTRIBUTING.md).
🇬🇧 Contributions are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md).

### 🇫🇷 Standards de code

- **ShellCheck** : Tous les scripts doivent passer shellcheck
- **Style** : Google Shell Style Guide
- **Tests** : Chaque nouvelle fonctionnalité doit être testée

### 🇬🇧 Code Standards

* **ShellCheck**: All scripts must pass ShellCheck
* **Style**: Google Shell Style Guide
* **Tests**: Every new feature must be tested


```bash
# Vérification || Verification
shellcheck phalanx core/*.sh commands/*.sh

# Tests
./tests/run_tests.sh
```

---

## 📄 Licence

MIT License - Voir [LICENSE](LICENSE)

---

## 🙏 Crédits || Credits

Développé avec ❤️ par **XarKEzion**
Developed with ❤️ by **XarKEzion**

🇫🇷 *"Avec précision chirurgicale, orchestrons l'invisible en œuvres vivantes"*
🇬🇧 *"With surgical precision, we orchestrate the invisible into living works"*

---

<p align="center">
  <img src="https://img.shields.io/badge/Made%20with-Bash-1f425f.svg" alt="Made with Bash">
  <img src="https://img.shields.io/badge/AWS-EC2-orange.svg" alt="AWS EC2">
  <img src="https://img.shields.io/badge/Security-First-red.svg" alt="Security First">
</p>
