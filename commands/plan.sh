#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# 🛡️ PHALANX Command :: plan.sh — établit un PLAN de durcissement : un document scellé et périssable. NE MODIFIE RIEN.
if [[ -z "${PHALANX_ROOT:-}" ]]; then echo "Ce script doit être exécuté via 'phalanx plan'" >&2; exit 1; fi

_plan_help() {
    cat << HELP
PHALANX PLAN — établit un plan de durcissement (lecture seule : rien n'est modifié)

USAGE
    phalanx plan [options]

OPTIONS
    --skip-ssh | --skip-firewall | --skip-fail2ban | --skip-sysctl    Modules à exclure
    --ssh-port PORT        Nouveau port SSH (défaut: 2222)
    --target ec2|linux     Cible (défaut: linux)
    --confirm-timeout S    Délai avant retour arrière non confirmé (défaut: 180)
    --ttl S                Durée de vie du plan (défaut: 900)
    --out FICHIER          Écrire le plan ici (défaut: <état>/plans/plan-<date>.json)
    -o, --output text|json Format de sortie (json : le plan seul sur stdout)

Le plan porte son EMPREINTE SHA-256 ; « phalanx apply » l'exige. Il est périssable, lié à CETTE machine et à l'état actuel de sshd, du pare-feu, de sysctl et de fail2ban.
HELP
}

phalanx_cmd_plan() {
    local modules=(ssh firewall fail2ban sysctl) skip="" port=2222 timeout=180 target=linux ttl="$PHALANX_PLAN_TTL_DEFAULT" out="" output=text
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _plan_help; return 0 ;;
            --skip-ssh) skip+=" ssh"; shift ;;
            --skip-firewall) skip+=" firewall"; shift ;;
            --skip-fail2ban) skip+=" fail2ban"; shift ;;
            --skip-sysctl) skip+=" sysctl"; shift ;;
            --ssh-port) port="${2:-}"; shift 2 ;;
            --target) target="${2:-}"; shift 2 ;;
            --confirm-timeout) timeout="${2:-}"; shift 2 ;;
            --ttl) ttl="${2:-}"; shift 2 ;;
            --out) out="${2:-}"; shift 2 ;;
            -o|--output) output="${2:-}"; shift 2 ;;
            *) echo "Option inconnue: $1" >&2; return 1 ;;
        esac
    done
    [[ "$port" =~ ^[0-9]+$ && "$port" -ge 1 && "$port" -le 65535 ]] || { echo "--ssh-port invalide" >&2; return 1; }
    [[ "$timeout" =~ ^[0-9]+$ && "$ttl" =~ ^[0-9]+$ && "$ttl" -gt 0 ]] || { echo "--confirm-timeout et --ttl attendent un nombre de secondes" >&2; return 1; }
    case "$target" in ec2|linux) ;; *) echo "--target: ec2 ou linux" >&2; return 1 ;; esac
    case "$output" in text|json) ;; *) echo "--output: text ou json" >&2; return 1 ;; esac
    if [[ $EUID -ne 0 && "${PHALANX_PLAN_ALLOW_NONROOT:-}" != "1" ]]; then
        echo "REFUS : « phalanx plan » lit l'état du pare-feu : droits root requis (sudo phalanx plan). Il ne modifie rien." >&2
        return 4
    fi
    local keep=() m s
    for m in "${modules[@]}"; do [[ " $skip " == *" $m "* ]] || keep+=("$m"); done
    [[ ${#keep[@]} -gt 0 ]] || { echo "Aucun module à planifier" >&2; return 1; }
    local csv; csv="$(IFS=,; echo "${keep[*]}")"
    local plan; plan="$(phalanx_plan_body "$csv" "$port" "$timeout" "$target" "$ttl" | phalanx_plan_seal)"
    [[ -n "$out" ]] || { out="$(phalanx_state_dir)/plans/plan-$(date +%Y%m%d-%H%M%S).json"; }
    mkdir -p "$(dirname "$out")"; ( umask 077; printf '%s\n' "$plan" > "$out" )
    local d; d="$(phalanx_plan_get "$out" sha256)"
    if [[ "$output" == "json" ]]; then printf '%s\n' "$plan"; return 0; fi
    echo "Plan établi : $out"
    echo "  modules      : ${csv}"
    echo "  port SSH     : ${port}   (retour arrière non confirmé : ${timeout} s)"
    echo "  expire le    : $(phalanx_plan_get "$out" expires)"
    echo "  empreinte    : ${d}"
    echo "  RIEN n'a été modifié."
    echo ""
    echo "➜ Prochaine étape : phalanx apply ${out} --digest ${d}"
    return 0
}
