#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# 🛡️ PHALANX Command :: token.sh — un HUMAIN délivre un jeton à usage unique pour UN plan (durée : 5 minutes). Un agent n'en délivre jamais.
if [[ -z "${PHALANX_ROOT:-}" ]]; then echo "Ce script doit être exécuté via 'phalanx token'" >&2; exit 1; fi
phalanx_cmd_token() {
    local digest="${1:-}"
    [[ "$digest" =~ ^[0-9a-f]{64}$ ]] || { echo "Usage : phalanx token EMPREINTE_DU_PLAN (64 caractères hexadécimaux)" >&2; return 1; }
    if [[ ! ( -t 0 && -t 1 ) ]]; then
        echo "REFUS : un jeton ne se délivre que sur un terminal, par un humain (stdin et stdout doivent être des terminaux)" >&2
        return 4
    fi
    [[ $EUID -eq 0 ]] || { echo "REFUS : droits root requis (sudo phalanx token …)" >&2; return 4; }
    echo "Vous autorisez l'application du plan d'empreinte ${digest:0:16}… pendant 5 minutes, une seule fois."
    read -rp "Tapez « oui » pour délivrer le jeton : " ok
    [[ "$ok" == "oui" ]] || { echo "Aucun jeton délivré" >&2; return 4; }
    phalanx_token_issue "$digest"
}
