#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# 🛡️ PHALANX Command :: apply.sh — applique un PLAN scellé. Refuse tout ce qui n'a pas été vu et consenti.
if [[ -z "${PHALANX_ROOT:-}" ]]; then echo "Ce script doit être exécuté via 'phalanx apply'" >&2; exit 1; fi

_apply_help() {
    cat << HELP
PHALANX APPLY — applique un plan établi par « phalanx plan »

USAGE
    phalanx apply PLAN --digest EMPREINTE
    phalanx apply PLAN --token JETON          (jeton délivré par un humain : « phalanx token EMPREINTE »)
    phalanx apply PLAN                        (sur un terminal : confirmation en tapant le début de l'empreinte)

Refus (code 4) : plan modifié, périmé, établi pour une autre machine, état de la machine changé depuis, consentement absent.
Après l'application, un retour arrière AUTOMATIQUE s'exécute sauf « phalanx confirm » depuis une NOUVELLE session.
Codes : 0 appliqué · 1 usage · 4 refus · 5 appliqué en partie (un module a échoué : lisez le résumé).
HELP
}

phalanx_cmd_apply() {
    local plan="" digest="" token=""
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _apply_help; return 0 ;;
            --digest) digest="${2:-}"; shift 2 ;;
            --token) token="${2:-}"; shift 2 ;;
            -*) echo "Option inconnue: $1" >&2; return 1 ;;
            *) [[ -z "$plan" ]] && plan="$1" || { echo "Un seul plan à la fois" >&2; return 1; }; shift ;;
        esac
    done
    [[ -n "$plan" ]] || { _apply_help; return 1; }
    if [[ $EUID -ne 0 && "${PHALANX_PLAN_ALLOW_NONROOT:-}" != "1" ]]; then echo "REFUS : droits root requis (sudo phalanx apply)" >&2; return 4; fi

    phalanx_plan_verify "$plan" || return 4
    local real; real="$(phalanx_plan_digest "$plan")"

    # Consentement : empreinte vue, jeton humain, ou saisie sur un terminal — jamais implicite
    if [[ -n "$digest" ]]; then
        [[ "$digest" == "$real" ]] || { echo "REFUS : l'empreinte donnée n'est pas celle du plan (vous consentez à un autre document)" >&2; return 4; }
    elif [[ -n "$token" ]]; then
        phalanx_token_consume "$token" "$real" || { echo "REFUS : jeton absent, expiré, déjà utilisé ou lié à un autre plan" >&2; return 4; }
    elif [[ -t 0 && -t 1 ]]; then
        echo "Plan : $(phalanx_plan_get "$plan" modules) · port SSH $(phalanx_plan_get "$plan" ssh_port) · empreinte ${real}"
        read -rp "Pour appliquer, tapez les 8 premiers caractères de l'empreinte : " typed
        [[ "$typed" == "${real:0:8}" ]] || { echo "REFUS : saisie différente" >&2; return 4; }
    else
        echo "REFUS : consentement absent (hors terminal : --digest EMPREINTE ou --token JETON)" >&2
        return 4
    fi

    # Traduction du plan en options de durcissement
    local mods; mods=",$(phalanx_plan_get "$plan" modules),"
    local args=(--force --ssh-port "$(phalanx_plan_get "$plan" ssh_port)" --target "$(phalanx_plan_get "$plan" target)" --confirm-timeout "$(phalanx_plan_get "$plan" confirm_timeout)")
    for m in ssh firewall fail2ban sysctl; do [[ "$mods" == *",$m,"* ]] || args+=("--skip-$m"); done
    # shellcheck source=/dev/null
    declare -F phalanx_cmd_harden >/dev/null || source "${PHALANX_ROOT}/commands/harden.sh"   # déjà défini (ou doublure d épreuve) : on ne le redéfinit pas
    local rc=0
    phalanx_cmd_harden "${args[@]}" || rc=$?
    (( rc == 0 )) && return 0
    return 5
}
