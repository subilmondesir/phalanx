# Changelog — Phalanx

Toutes les modifications notables de ce projet sont documentées dans ce fichier.
Le format est basé sur [Keep a Changelog](https://keepachangelog.com/fr/1.0.0/)
et ce projet respecte le [Versionnage Sémantique](https://semver.org/spec/v2.0.0.html).

---

## [Non publié]
### Ajouté
- Guide de prise en main illustré, en français et en anglais (`docs/*.pdf`) : parcours voir-décider-appliquer-confirmer, ce qui est prouvé et ce qui ne l'est pas.
### Documenté
- Le pare-feu n'ouvre que SSH (aucune option pour d'autres ports) et ne couvre que IPv4 : dit dans les limites connues.
### Modifié (revue de licences, 2026-12-09)
- Le sous-titre qui présentait PHALANX comme une « suite » d'un fournisseur de nuage est retiré partout (bandeaux, aide, configuration, tests) : aucune suggestion d'affiliation ; AWS/EC2 ne sont nommés que pour dire ce que l'outil pilote (usage nominatif).
- `docs/README.md` (page périmée d'une « v1.0.0 », options disparues, aucune réserve de sûreté) remplacé par un renvoi vers les README à jour.
- README : « éprouvé sur Ubuntu 24.04 seulement » dit en tête, absence de garantie (Apache-2.0 §7-8) dite ; `--remote` dit qu'il **ne vérifie aucune empreinte** (la mention « avec empreinte » était fausse). Garde : `tests/test_verite.sh` (marque, page périmée, promesses).
### Corrigé (banc d'hôte du 2026-12-09, vrai noyau)
- **`rollback` et le délai de garde laissaient le durcissement en place** tout en disant « iptables restauré » : la sauvegarde d'un pare-feu **vide** est un fichier vide, qu'`iptables-restore` n'applique pas. Le retour arrière **démonte** désormais ce que PHALANX a posé (chaîne `PHALANX_IN`, saut dans `INPUT`), rend la politique **d'origine** de `INPUT` (notée à la sauvegarde), dit un échec au lieu d'un faux « restauré » (code non nul), et sait se limiter au pare-feu (`restore.sh --firewall-only`). Même démontage sur interruption (SIGINT/SIGTERM).
- **le limiteur de connexions neuves enfermait dehors** : 4 par minute, et chaque tentative refusée **renouvelait** le délai (un client qui réessaie n'était jamais libéré). Désormais : seules les connexions **acceptées** sont comptées, le test précède l'enregistrement, 10 par minute et par source ; il se libère seul.
- Épreuves : `tests/test_retour_arriere.sh` (outils factices à état calqués sur le comportement observé, 7 mutants tués). **Rejoué sur le banc d'hôte (4ᵉ passage, 2026-12-09) : T1 à T9 vertes sur un vrai noyau Ubuntu 24.04** (T5 : état exact rendu ; T2 : l'accès est rendu seul après le délai de garde ; T9 : 10 connexions neuves passent, la 11ᵉ est refusée, reprise après silence). Une seule machine, un seul noyau.

## [0.1.0] - 2026-12-08 — remise en forme (version honnête)

### Modifié
- **Numérotation** : le code annonçait 1.0.0, ce journal 2.1.0 : les deux ne s'accordaient pas. La série **redémarre à 0.x** jusqu'à ce que la sûreté du geste (pare-feu, `sshd`, retour arrière) soit prouvée sur un banc d'hôte. Les entrées plus bas sont conservées pour l'historique.
- Licence : **Apache-2.0** (était MIT) ; ajout de `NOTICE`, `TRADEMARKS.md`, `SECURITY.md`, `CONTRIBUTING.md` (DCO), en-têtes SPDX. Les copies déjà obtenues sous MIT le restent.
- Installation : plus de `curl | sudo bash` depuis `main` ; voir le README.

### Sûreté du geste (prouvée avec outils factices, puis sur un vrai noyau)
- **Pare-feu** : chaîne dédiée `PHALANX_IN` construite en entier, branchée en tête de `INPUT`, **politique DROP en dernier** (la règle « connexions établies » d'abord : une session SSH ouverte ne se coupe plus) ; plus de vidage de `INPUT` ; plus de règle qui acceptait **tout SYN sur n'importe quel port** ; ports SSH = nouveau port **et** ports où `sshd` écoute déjà ; `FORWARD` non touché ; persistance seulement après `--confirm`.
- **Pré-vol anti-verrouillage** : refus de couper mots de passe et connexion root sans utilisateur non-root disposant d'une clé SSH.
- **`sshd`** : configuration candidate validée par `sshd -t` **avant** écriture ; configuration **effective** contrôlée par `sshd -T` (le bloc ajouté en fin de fichier peut être ignoré : la première occurrence d'une directive l'emporte) ; restauration si non effective.
- **Délai de garde** : retour arrière automatique après `--confirm-timeout` (180 s) sauf `phalanx harden --confirm` depuis une **nouvelle** session.
- `--output json` n'implique plus `--force` : toute modification exige un consentement explicite. Code de sortie non nul si un module échoue (il renvoyait toujours 0). Dossier de travail par défaut hors `/tmp` (`/var/lib/phalanx`).

### Audit / plan / application
- **`plan`** (lecture seule) : document **scellé** (empreinte SHA-256 du corps canonique), **périssable** (15 min), lié à **cette machine** et à l'**état** de sshd, du pare-feu, de sysctl et de fail2ban (compteurs d'iptables neutralisés).
- **`apply`** : refuse (code 4, cause dite) un plan modifié, périmé, d'une autre machine, ou devenu obsolète ; exige un **consentement explicite** — l'empreinte vue, un **jeton** humain à usage unique (5 min, stocké sous forme d'empreinte), ou une saisie sur terminal ; code 5 si un module échoue.
- **`confirm`**, **`rollback`**, **`token`** (délivré par un humain, refusé hors terminal).
- 41 épreuves et **9 mutants** supplémentaires (plan modifié accepté, plan périmé accepté, autre machine, état ignoré, jeton réutilisable ou sans expiration, empreinte non comparée…) tous tués.

### Surface agentique
- **Serveur MCP** (enveloppe Deno, `mcp/`) : `phalanx_discover`, `phalanx_plan`, `phalanx_explain` en lecture seule ; `phalanx_apply` **refusé sans jeton humain** (aucun processus lancé) ; plan confiné au dossier des plans ; cœur lancé sans shell ; bornes ; journal sans jeton ; aucun outil ne délivre de jeton. 10 épreuves et 4 mutants tués.

### Corrigé
- **`phalanx harden` (même `--dry-run`) s'arrêtait au premier pas** : `(( n++ ))` vaut 1 quand `n` est 0 et tue le script sous `set -e`. Un test qui « passait sans condition » le masquait.
- Scripts publiés **sans droit d'exécution** (`./phalanx`, `install.sh`, tests) : 31 tests sur 64 de la suite d'intégration échouaient pour cette seule cause.
- `config/.phalanx.env.example`, cité mais absent : ajouté, **généré** par la fonction qu'utilise `phalanx config --init` (un test échoue en cas de dérive).
- Test dépendant du terminal (faux rouge hors terminal).


## [2.1.0] - 2026-07-09

### Ajouté
- Implémentation du flag `--target ec2|linux` pour étendre Phalanx au durcissement de n'importe quel hôte Linux hors AWS.
- Implémentation du flag `--output text|json` pour inhiber `stdout` et émettre un document JSON structuré et auditable par API.
- Gestion transactionnelle des interruptions via le signal `trap` (SIGINT/SIGTERM) dans `harden.sh` avec rollback automatisé des fichiers système (`sshd_config`, `sysctl.conf`, `limits.conf`) et ré-application d'état en direct.
- Création de la suite documentaire bilingue haute-définition : `README.md` et `README.en.md`.

### Modifié
- Durcissement de la sémantique Bash par l'ajout systématique de `set -euo pipefail` et `IFS=$'\n\t'` en tête de chaque module de commande.
- Sécurisation du framework de test et de `core/logger.sh` par la substitution des structures arithmétiques `(( expr )) && cmd` instables par des gardes `if (( expr )); then cmd; fi` insensibles à la directive `set -e`.

### Corrigé
- Correction de la fonction `_harden_config_ensure` pour garantir l'idempotence stricte des mutations d'écriture sans altération multiple des fichiers de configuration.
