# Changelog — Phalanx

Toutes les modifications notables de ce projet sont documentées dans ce fichier.
Le format est basé sur [Keep a Changelog](https://keepachangelog.com/fr/1.0.0/)
et ce projet respecte le [Versionnage Sémantique](https://semver.org/spec/v2.0.0.html).

---

## [2.1.0] - 2026-07-09

### Ajouté
- Implémentation du flag `--target ec2|linux` (M2) pour étendre Phalanx au durcissement de n'importe quel hôte Linux hors AWS.
- Implémentation du flag `--output text|json` (M4) pour inhiber `stdout` et émettre un document JSON structuré et auditable par API.
- Gestion transactionnelle des interruptions via le signal `trap` (SIGINT/SIGTERM) dans `harden.sh` avec rollback automatisé des fichiers système (`sshd_config`, `sysctl.conf`, `limits.conf`) et ré-application d'état en direct (M5).
- Création de la suite documentaire bilingue haute-définition : `README.md` et `README.en.md`.

### Modifié
- Durcissement de la sémantique Bash par l'ajout systématique de `set -euo pipefail` et `IFS=$'\n\t'` en tête de chaque module de commande (M1).
- Sécurisation du framework de test et de `core/logger.sh` par la substitution des structures arithmétiques `(( expr )) && cmd` instables par des gardes `if (( expr )); then cmd; fi` insensibles à la directive `set -e`.

### Corrigé
- Correction de la fonction `_harden_config_ensure` pour garantir l'idempotence stricte des mutations d'écriture sans altération multiple des fichiers de configuration.
