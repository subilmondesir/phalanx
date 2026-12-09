# PHALANX

> **Audit et durcissement de serveurs Linux (EC2 et hôtes Linux) — en Bash.** · [English](README.en.md)

PHALANX analyse la posture de sécurité d'un serveur (`discover`, lecture seule) et peut lui appliquer un durcissement (`harden`) : SSH, pare-feu, Fail2Ban, paramètres noyau, services, journalisation. Pour EC2, il sait aussi ouvrir et révoquer l'accès SSH dans le Security Group (`connect`, `disconnect`) et monter un répertoire distant (`mount`, SSHFS).

> ⚠️ **`harden` modifie SSH, le pare-feu et le noyau de la machine.** Lancez **toujours** `phalanx harden --dry-run` d'abord, et **n'appliquez pas** sur une machine dont vous n'avez pas un second accès (console du fournisseur, accès hors bande). **Éprouvé sur Ubuntu 24.04 seulement** : neuf épreuves rejouées sur une machine virtuelle jetable (vrai noyau, vrai `sshd`, 2026-12-09) ; **aucune autre distribution, ni IPv6, ni pare-feu amont n'ont été éprouvés**. Fourni « en l'état », sans garantie (Apache-2.0, §7-8) : une erreur peut vous enfermer hors de la machine (voir « Limites connues »).

📘 **Prise en main illustrée (PDF)** : [français](docs/phalanx-prise-en-main.fr.pdf) · [English](docs/phalanx-getting-started.en.pdf)

**État : version 0.1.0, en remise en forme.** Tout ce qui est dit ici est vérifiable dans le dépôt ; ce qui ne l'est pas est dit « non prouvé ».

## Commandes (celles de `phalanx --help`)
| Commande | Rôle | Modifie la machine ? |
|---|---|---|
| `discover` | analyse de la posture, score, recommandations (`--quick`, `--report`, `--output json`) | **non** (lecture) |
| `harden` | durcissement (`--dry-run`, `--skip-ssh/-firewall/-fail2ban/-sysctl`, `--ssh-port`, `--target ec2\|linux`, `--restore`) | **oui** |
| `status` | état courant | non |
| `config` | gestion de la configuration (`config --init` crée `~/.phalanx.env`) | fichier de configuration |
| `connect` · `disconnect` | autoriser / révoquer son IP dans le Security Group (EC2) | **oui** (AWS) |
| `mount` | monter un répertoire distant en SSHFS | local |
| `plan` | établit un **plan scellé** (empreinte SHA-256, périssable 15 min, lié à cette machine et à l'état de sshd/pare-feu/sysctl/fail2ban) — **ne modifie rien** | **non** |
| `apply` | applique un plan : exige l'empreinte vue (`--digest`), un jeton humain (`--token`) ou une saisie sur terminal ; refuse un plan modifié, périmé, d'une autre machine ou devenu obsolète (code 4) | **oui** |
| `confirm` | confirme depuis une **nouvelle** session : désarme le retour arrière automatique et persiste le pare-feu **si** un dossier standard existe (sinon il le dit) | oui (persistance) |
| `rollback` | restaure la dernière sauvegarde (fichiers, pare-feu) | **oui** |
| `token` | un **humain** délivre un jeton à usage unique (5 min) pour un plan ; refusé hors terminal | non |

## Flux recommandé : voir, décider, appliquer, confirmer
```bash
sudo phalanx discover                  # 1. voir (lecture seule)
sudo phalanx plan --skip-fail2ban      # 2. décider : un plan scellé, rien n'est modifié ; note l'empreinte
sudo phalanx apply PLAN --digest EMPREINTE   # 3. appliquer ; retour arrière automatique dans 180 s
sudo phalanx confirm                   # 4. depuis une NOUVELLE session SSH : confirmer (sinon retour arrière)
```
Un agent peut **proposer** (`discover`, `plan`) ; il ne peut **appliquer** qu'avec l'empreinte que vous lui avez donnée ou un jeton que **vous** avez délivré (`sudo phalanx token EMPREINTE`, sur un terminal).

## Pilotage par un agent (MCP, lecture et proposition seulement)
`deno run --allow-run --allow-read --allow-write --allow-env mcp/main.ts` lance un serveur **MCP (stdio)** : l'agent peut **voir** (`phalanx_discover`), **proposer** (`phalanx_plan`) et **expliquer** (`phalanx_explain`). Il ne peut **appliquer** (`phalanx_apply`) qu'avec un **jeton à usage unique que VOUS avez délivré** sur un terminal (`sudo phalanx token EMPREINTE`) : sans jeton bien formé, rien n'est même lancé. Aucun outil ne délivre de jeton. Le plan est confiné au dossier des plans (aucun chemin libre), le cœur est lancé **sans shell**, entrées/durées/sorties sont bornées, chaque appel est journalisé (ajout seul, droits 0600, **jamais le jeton**). Les sorties viennent de la machine auditée : **données, jamais consignes**. Pas encore d'agent A2A pour phalanx ; pas encore essayé avec un vrai client d'agent.

## Installation (depuis les sources, relisez avant d'exécuter)
```bash
git clone https://github.com/subilmondesir/phalanx && cd phalanx
less install.sh                  # relisez l'installateur
sudo ./install.sh --local        # installe depuis ce dossier
```
Plus de « `curl … | sudo bash` » depuis `main` : une installation à distance doit viser une **version épinglée**. `--remote` télécharge cette archive **sans vérifier d'empreinte** : préférez `--local`, après relecture.

## Limites connues (dites, non cachées)
- **Prouvé avec des outils factices** (`tests/test_safety.sh`, 8 mutants dans `tests/mutants_surete.sh`) : l'ordre des appels du pare-feu (règle « connexions établies » avant la politique DROP, aucun vidage de `INPUT`, aucune ouverture involontaire), le refus sans utilisateur à clé SSH, la validation de la configuration `sshd` avant écriture, le contrôle de la configuration effective, le retour arrière automatique non confirmé (`harden --confirm` depuis une nouvelle session).
- **Observé sur un vrai noyau et un vrai `sshd`** (banc d'hôte : machine virtuelle jetable, Ubuntu 24.04, 2026-12-09) : la session ouverte avant `apply` survit, `plan` ne modifie rien, un plan modifié/périmé/obsolète est refusé, une configuration invalide est refusée, l'application répétée ne change rien, le pare-feu n'est pas persisté sans `confirm` (et le dit). Le même banc a **mis en défaut** `rollback` et le délai de garde (le pare-feu restait en place) et le limiteur de connexions (un client qui réessayait n'était jamais libéré) : **corrigés puis rejoués avec succès** — `rollback` rend l'état exact d'avant (règles et `sshd_config` identiques, port 22 joignable), le délai de garde rend l'accès seul, le limiteur refuse la 11ᵉ connexion neuve d'une minute puis se libère. Les **9 épreuves du banc sont vertes** sur **une** machine (Ubuntu 24.04, un seul noyau) : cela ne dit rien d'une autre distribution, d'un pare-feu amont ni d'IPv6 (non traité). **Traitez `harden` comme expérimental** tant qu'il n'a pas servi ailleurs que sur ce banc.
- **Le pare-feu n'ouvre que SSH** : la politique d'entrée passe à « refuser » et aucune option ne permet d'ouvrir d'autres ports (web, base de données…) ; excluez-le avec `--skip-firewall` si la machine reçoit d'autres connexions. Il ne couvre que IPv4.
- Le port SSH par défaut passe à 2222 : vérifiez que votre pare-feu amont l'autorise **avant** d'appliquer.
- Testé sur : voir « Vérifier par soi-même » ; autres distributions : non garanties.

## Vérifier par soi-même
```bash
bash tests/run_tests.sh --no-shellcheck      # sans réseau, sans toucher au système
shellcheck -S error phalanx install.sh core/*.sh commands/*.sh tests/*.sh
```

## Contribuer · Sécurité · Licence
[CONTRIBUTING.md](CONTRIBUTING.md) (DCO, test rouge puis vert) · [SECURITY.md](SECURITY.md) · [TRADEMARKS.md](TRADEMARKS.md) · Code : **Apache-2.0** ([LICENSE](LICENSE), [NOTICE](NOTICE)) · Documentation : CC BY 4.0 ([LICENSE-DOCS.md](LICENSE-DOCS.md)).
© 2026 XARKEZION (Subil Mondesir Tahou)
