#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX :: core/plan.sh — séparation audit / plan / application
# ═══════════════════════════════════════════════════════════════════════════════
# Un PLAN est un document : ce qui sera fait, sur quel état de la machine, jusqu'à quand. Il est SCELLÉ par son empreinte SHA-256 (corps canonique,
# champ sha256 vide) et PÉRISSABLE. L'application exige : l'empreinte vue par l'opérateur (ou un jeton à usage unique délivré par un humain),
# un plan intact, non expiré, établi pour CETTE machine, et un état inchangé depuis (sshd, pare-feu, sysctl, fail2ban).
# Variables (tests) : PHALANX_SSHD_CONFIG · PHALANX_SSHD_DIR · PHALANX_SYSCTL_FILE · PHALANX_F2B_FILE · PHALANX_MACHINE_ID · PHALANX_STATE_DIR.
# ═══════════════════════════════════════════════════════════════════════════════

[[ -n "${_PHALANX_PLAN_LOADED:-}" ]] && return 0
declare -gr _PHALANX_PLAN_LOADED=1

PHALANX_PLAN_TTL_DEFAULT=900     # un plan vit 15 minutes
PHALANX_TOKEN_TTL=300            # un jeton vit 5 minutes, et sert une seule fois

_plan_sha() { sha256sum | awk '{print $1}'; }
_plan_file_sha() { if [[ -r "$1" ]]; then sha256sum "$1" | awk '{print $1}'; else echo "absent"; fi; }

# Empreinte de l'ÉTAT de la machine que le plan prétend modifier. Les compteurs d'iptables changent sans que la configuration change : ils sont neutralisés.
phalanx_state_fingerprint() {
    local sshd="${PHALANX_SSHD_CONFIG:-/etc/ssh/sshd_config}" sshd_d="${PHALANX_SSHD_DIR:-/etc/ssh/sshd_config.d}"
    local sysctl="${PHALANX_SYSCTL_FILE:-/etc/sysctl.conf}" f2b="${PHALANX_F2B_FILE:-/etc/fail2ban/jail.local}"
    local ipt dropins=""
    ipt="$(iptables-save 2>/dev/null | grep -v '^#' | sed 's/\[[0-9]*:[0-9]*\]/[0:0]/' | _plan_sha)"
    if [[ -d "$sshd_d" ]]; then
        dropins="$(find "$sshd_d" -maxdepth 1 -type f -name '*.conf' -print0 2>/dev/null | sort -z | xargs -0 -r sha256sum 2>/dev/null | awk '{print $1}' | _plan_sha)"
    fi
    {
        echo "sshd_config=$(_plan_file_sha "$sshd")"
        echo "sshd_config.d=${dropins:-none}"
        echo "sysctl=$(_plan_file_sha "$sysctl")"
        echo "fail2ban=$(_plan_file_sha "$f2b")"
        echo "iptables=${ipt}"
    } | _plan_sha
}

phalanx_host_id() { local id="${PHALANX_MACHINE_ID:-/etc/machine-id}"; if [[ -r "$id" ]]; then _plan_file_sha "$id"; else printf '%s' "$(hostname 2>/dev/null)" | _plan_sha; fi; }

_plan_safe() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '?'; }

_plan_iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }

# Construit le corps canonique (sha256 vide). Arguments : modules(csv) ssh_port confirm_timeout target ttl
phalanx_plan_body() {
    local modules="$1" port="$2" timeout="$3" target="$4" ttl="$5" now exp host acts="" m
    now="$(date +%s)"; exp=$(( now + ttl )); host="$(_plan_safe "$(hostname 2>/dev/null || echo inconnu)")"
    for m in ${modules//,/ }; do
        case "$m" in
            ssh)      acts+="\"ssh: écrire un bloc durci dans sshd_config, valider avec sshd -t, contrôler sshd -T ; retour : sauvegarde + restore.sh\"," ;;
            firewall) acts+="\"firewall: chaîne PHALANX_IN construite en entier, branchée en tête de INPUT, politique DROP en dernier ; retour : iptables-restore\"," ;;
            fail2ban) acts+="\"fail2ban: installer et configurer ; retour : restore.sh\"," ;;
            sysctl)   acts+="\"sysctl: durcir les paramètres noyau ; retour : restore.sh\"," ;;
        esac
    done
    acts="[${acts%,}]"
    printf '{"plan_version":"1","tool":"phalanx","tool_version":"%s","created":"%s","expires":"%s","expires_epoch":%s,"host":"%s","host_id_sha256":"%s","state_fingerprint":"%s","target":"%s","modules":"%s","ssh_port":%s,"confirm_timeout":%s,"actions":%s,"sha256":""}' \
        "${PHALANX_VERSION:-0}" "$(_plan_iso "$now")" "$(_plan_iso "$exp")" "$exp" "$host" "$(phalanx_host_id)" "$(phalanx_state_fingerprint)" "$target" "$modules" "$port" "$timeout" "$acts"
}

# Scelle : place l'empreinte du corps canonique dans le champ sha256. Lit le corps sur stdin.
phalanx_plan_seal() {
    local body d
    body="$(cat)"
    d="$(printf '%s' "$body" | _plan_sha)"
    printf '%s\n' "${body/\"sha256\":\"\"/\"sha256\":\"${d}\"}"
}

# Lecture d'un champ : texte entre guillemets (sans guillemet dedans) ou nombre.
phalanx_plan_get() {
    local file="$1" key="$2" v
    v="$(sed -n "s/.*\"${key}\":\"\([^\"]*\)\".*/\1/p" "$file" | head -1)"
    [[ -n "$v" ]] || v="$(sed -n "s/.*\"${key}\":\([0-9][0-9]*\).*/\1/p" "$file" | head -1)"
    printf '%s' "$v"
}

# Recalcule l'empreinte d'un plan : 0 si elle égale celle qu'il porte. Imprime l'empreinte recalculée.
phalanx_plan_digest() {
    local file="$1" carried body
    [[ -r "$file" ]] || return 2
    carried="$(phalanx_plan_get "$file" sha256)"
    body="$(<"$file")"
    body="${body/\"sha256\":\"${carried}\"/\"sha256\":\"\"}"
    printf '%s' "$body" | _plan_sha
}

# ── Jetons à usage unique (délivrés par un HUMAIN, jamais par un agent) ─────────────────────────────────────────────
phalanx_token_dir() { echo "$(phalanx_state_dir)/tokens"; }

# Émet un jeton lié à l'empreinte d'un plan. Imprime le jeton ; ne garde que SON EMPREINTE sur disque.
phalanx_token_issue() {
    local digest="$1" dir token h
    [[ "$digest" =~ ^[0-9a-f]{64}$ ]] || { echo "empreinte de plan invalide" >&2; return 1; }
    dir="$(phalanx_token_dir)"; mkdir -p "$dir"; chmod 700 "$dir"
    token="$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    h="$(printf '%s' "$token" | _plan_sha)"
    printf '%s %s\n' "$digest" "$(( $(date +%s) + PHALANX_TOKEN_TTL ))" > "${dir}/${h}"; chmod 600 "${dir}/${h}"
    printf '%s\n' "$token"
}

# Consomme un jeton : 0 si valable pour CE plan, non expiré ; il est supprimé dans tous les cas (usage unique).
phalanx_token_consume() {
    local token="$1" digest="$2" dir h f d exp rc=1
    [[ "$token" =~ ^[0-9a-f]{48}$ ]] || return 1
    dir="$(phalanx_token_dir)"; h="$(printf '%s' "$token" | _plan_sha)"; f="${dir}/${h}"
    [[ -f "$f" ]] || return 1
    read -r d exp < "$f"
    rm -f "$f"
    [[ "$d" == "$digest" && "$exp" -gt "$(date +%s)" ]] && rc=0
    return "$rc"
}

# ── Contrôles d'application : chaque refus dit sa cause (code 4) ─────────────────────────────────────────────────────
# Usage : phalanx_plan_verify PLAN  → 0 si le plan est intact, non expiré, pour cette machine, et l'état inchangé ; sinon message sur stderr et code 4.
phalanx_plan_verify() {
    local file="$1" carried recomputed exp
    [[ -r "$file" ]] || { echo "REFUS : plan illisible : $file" >&2; return 4; }
    carried="$(phalanx_plan_get "$file" sha256)"; recomputed="$(phalanx_plan_digest "$file")"
    [[ "$carried" == "$recomputed" && -n "$carried" ]] || { echo "REFUS : le plan a été MODIFIÉ (empreinte portée ≠ empreinte recalculée)" >&2; return 4; }
    exp="$(phalanx_plan_get "$file" expires_epoch)"
    [[ "$exp" =~ ^[0-9]+$ ]] && (( exp > $(date +%s) )) || { echo "REFUS : le plan est PÉRIMÉ (expiré le $(phalanx_plan_get "$file" expires)) : refaites « phalanx plan »" >&2; return 4; }
    [[ "$(phalanx_plan_get "$file" host_id_sha256)" == "$(phalanx_host_id)" ]] || { echo "REFUS : ce plan a été établi pour UNE AUTRE machine" >&2; return 4; }
    [[ "$(phalanx_plan_get "$file" state_fingerprint)" == "$(phalanx_state_fingerprint)" ]] || { echo "REFUS : l'ÉTAT de la machine a changé depuis le plan (sshd, pare-feu, sysctl ou fail2ban) : refaites « phalanx plan »" >&2; return 4; }
    return 0
}
