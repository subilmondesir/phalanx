#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# 🛡️ PHALANX Command :: confirm.sh — confirme l'application depuis une NOUVELLE session : désarme le retour arrière, persiste le pare-feu.
if [[ -z "${PHALANX_ROOT:-}" ]]; then echo "Ce script doit être exécuté via 'phalanx confirm'" >&2; exit 1; fi
phalanx_cmd_confirm() {
    # shellcheck source=/dev/null
    declare -F phalanx_cmd_harden >/dev/null || source "${PHALANX_ROOT}/commands/harden.sh"   # déjà défini (ou doublure d épreuve) : on ne le redéfinit pas
    phalanx_cmd_harden --confirm "$@"
}
