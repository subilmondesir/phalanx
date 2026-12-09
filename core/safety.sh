#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX :: core/safety.sh — sûreté du geste
# ═══════════════════════════════════════════════════════════════════════════════
# Ce qui protège l'opérateur d'un verrouillage hors de sa machine :
#   1. pré-vol anti-verrouillage : un utilisateur non-root avec une clé SSH existe avant de couper mot de passe et root ;
#   2. configuration `sshd` candidate validée par `sshd -t` AVANT d'être écrite au vrai chemin ;
#   3. contrôle de la configuration EFFECTIVE (`sshd -T`) : un bloc ajouté en fin de fichier ne l'emporte pas sur une directive antérieure ;
#   4. délai de garde (« commit-confirmed ») : un retour arrière automatique s'exécute sauf confirmation depuis une NOUVELLE session.
# Variables (tests) : PHALANX_PASSWD_FILE (défaut /etc/passwd) · PHALANX_STATE_DIR (défaut /var/lib/phalanx).
# Preuve : tests/test_safety.sh (outils factices) ; la preuve sur machine réelle exige le banc d'hôte jetable (palier suivant).
# ═══════════════════════════════════════════════════════════════════════════════

[[ -n "${_PHALANX_SAFETY_LOADED:-}" ]] && return 0
declare -gr _PHALANX_SAFETY_LOADED=1

phalanx_state_dir() { echo "${PHALANX_STATE_DIR:-/var/lib/phalanx}"; }

# Liste les utilisateurs NON-root capables d'ouvrir une session SSH par clé : uid ≥ 1000 (ou ≥ 500 sur RHEL ancien), shell réel,
# et un fichier authorized_keys NON VIDE dans leur dossier personnel. Imprime un nom par ligne.
phalanx_ssh_key_users() {
    local passwd="${PHALANX_PASSWD_FILE:-/etc/passwd}" name _ uid _ _ home shell
    [[ -r "$passwd" ]] || return 0
    while IFS=: read -r name _ uid _ _ home shell; do
        [[ "$uid" =~ ^[0-9]+$ ]] || continue
        (( uid >= 500 && uid < 65534 )) || continue
        case "$shell" in */nologin|*/false|"") continue ;; esac
        if [[ -s "${home}/.ssh/authorized_keys" ]] && grep -qE '^[[:space:]]*(ssh-|ecdsa-|sk-)' "${home}/.ssh/authorized_keys" 2>/dev/null; then
            echo "$name"
        fi
    done < "$passwd"
}

# Pré-vol : refuse de couper l'authentification par mot de passe et la connexion root s'il n'existe aucun utilisateur non-root avec une clé.
# Code 0 = sûr · 1 = verrouillage probable (message sur stderr, cause + remède).
phalanx_preflight_lockout() {
    local users
    users="$(phalanx_ssh_key_users)"
    if [[ -z "$users" ]]; then
        echo "REFUS : aucun utilisateur non-root n'a de clé SSH (authorized_keys vide ou absent)." >&2
        echo "  Effet : désactiver mots de passe et connexion root vous enfermerait hors de la machine." >&2
        echo "  Remède : créez un utilisateur, installez-lui votre clé publique (ssh-copy-id), testez la connexion, puis relancez ; ou utilisez --skip-ssh." >&2
        return 1
    fi
    return 0
}

# Valide une configuration sshd CANDIDATE : copie le fichier courant + le bloc lu sur stdin dans un temporaire, lance `sshd -t -f`.
# N'écrit jamais au vrai chemin. Code 0 = valide.
phalanx_sshd_candidate_ok() {
    local current="$1" tmp rc=0
    tmp="$(mktemp)"
    { [[ -f "$current" ]] && cat "$current"; cat; } > "$tmp"
    sshd -t -f "$tmp" 2>/dev/null || rc=$?
    rm -f "$tmp"
    return "$rc"
}

# Contrôle de la configuration EFFECTIVE : `sshd -T` doit montrer les valeurs voulues. Arguments : paires clé=valeur (minuscules).
# Code 0 = toutes appliquées · 1 = au moins une ignorée (la première occurrence d'une directive l'emporte dans sshd_config).
phalanx_sshd_effective_ok() {
    local out pair key want got bad=0
    out="$(sshd -T 2>/dev/null)" || { echo "sshd -T indisponible : configuration effective non vérifiable" >&2; return 1; }
    for pair in "$@"; do
        key="${pair%%=*}"; want="${pair#*=}"
        got="$(awk -v k="$key" '$1==k {print $2; exit}' <<<"$out")"
        if [[ "$got" != "$want" ]]; then
            echo "NON APPLIQUÉ : ${key} vaut « ${got:-?} » (attendu « ${want} ») — une directive antérieure l'emporte (sshd_config.d/ ?)" >&2
            bad=1
        fi
    done
    return "$bad"
}

# Ports sur lesquels sshd écoute (configuration effective), un par ligne.
phalanx_sshd_ports() { sshd -T 2>/dev/null | awk '$1=="port" {print $2}' | sort -un; }

# ── Délai de garde ──────────────────────────────────────────────────────────────
# Arme un retour arrière automatique : sans confirmation avant l'échéance, `restore.sh` s'exécute seul.
# Usage : phalanx_watchdog_arm SECONDES SCRIPT_DE_RESTAURATION
phalanx_watchdog_arm() {
    local timeout="$1" restore="$2" dir pidf deadline
    dir="$(phalanx_state_dir)"; mkdir -p "$dir"; chmod 700 "$dir"
    pidf="${dir}/watchdog.pid"
    phalanx_watchdog_disarm >/dev/null 2>&1 || true
    deadline=$(( $(date +%s) + timeout ))
    printf '%s\n' "$restore" > "${dir}/watchdog.restore"
    echo "$deadline" > "${dir}/watchdog.deadline"
    # Processus détaché : survit à la fermeture de la session ; sans fichier d'armement à l'échéance, il ne fait rien.
    setsid bash -c '
        sleep "$1"
        if [[ -e "$2/watchdog.deadline" ]]; then
            rm -f "$2/watchdog.deadline" "$2/watchdog.pid"
            bash "$3" >"$2/watchdog.log" 2>&1
            echo "RETOUR ARRIÈRE AUTOMATIQUE exécuté (délai de garde expiré)" >>"$2/watchdog.log"
        fi
    ' _ "$timeout" "$dir" "$restore" >/dev/null 2>&1 < /dev/null &
    echo $! > "$pidf"
    disown 2>/dev/null || true
}

# Désarme : confirmation reçue. Code 0 si un délai était armé, 1 sinon.
phalanx_watchdog_disarm() {
    local dir pidf was=1
    dir="$(phalanx_state_dir)"; pidf="${dir}/watchdog.pid"
    [[ -e "${dir}/watchdog.deadline" ]] && was=0
    rm -f "${dir}/watchdog.deadline"
    if [[ -f "$pidf" ]]; then
        kill "$(cat "$pidf")" 2>/dev/null || true
        rm -f "$pidf"
    fi
    return "$was"
}

# Secondes restantes avant le retour arrière (0 si rien d'armé).
phalanx_watchdog_remaining() {
    local dir deadline now
    dir="$(phalanx_state_dir)"
    [[ -f "${dir}/watchdog.deadline" ]] || { echo 0; return 0; }
    deadline="$(cat "${dir}/watchdog.deadline")"; now="$(date +%s)"
    (( deadline > now )) && echo $(( deadline - now )) || echo 0
}

# ── Activation par socket (Ubuntu 24.04 : ssh.socket) ─────────────────────────────────────────────────────────────
# Sous activation par socket, le port d'écoute vient de l'unité socket, PAS de « Port » dans sshd_config : sans ceci, le nouveau port ne s'ouvrirait jamais.
phalanx_sshd_socket_active() { systemctl is-active --quiet ssh.socket 2>/dev/null; }

# Aligne l'unité socket sur les ports donnés (IPv4 et IPv6). Un fichier d'extension PHALANX, supprimé au retour arrière.
phalanx_sshd_socket_dropin() {
    local dir="${PHALANX_SOCKET_DROPIN_DIR:-/etc/systemd/system/ssh.socket.d}" f p
    f="${dir}/phalanx.conf"
    mkdir -p "$dir" || return 1
    {
        echo "# PHALANX : ports d'écoute alignés sur sshd_config (activation par socket) ; supprimé par « phalanx rollback »"
        echo "[Socket]"
        echo "ListenStream="
        for p in "$@"; do echo "ListenStream=0.0.0.0:${p}"; echo "ListenStream=[::]:${p}"; done
    } > "$f" || return 1
    systemctl daemon-reload && systemctl restart ssh.socket
}

phalanx_sshd_socket_dropin_remove() {
    local f="${PHALANX_SOCKET_DROPIN_DIR:-/etc/systemd/system/ssh.socket.d}/phalanx.conf"
    [[ -f "$f" ]] || return 0
    rm -f "$f"; systemctl daemon-reload; systemctl restart ssh.socket 2>/dev/null || true
}
