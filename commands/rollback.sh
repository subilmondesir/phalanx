#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# 🛡️ PHALANX Command :: rollback.sh — retour arrière : restaure la dernière sauvegarde (fichiers, pare-feu) et désarme le délai de garde.
if [[ -z "${PHALANX_ROOT:-}" ]]; then echo "Ce script doit être exécuté via 'phalanx rollback'" >&2; exit 1; fi
phalanx_cmd_rollback() {
    # shellcheck source=/dev/null
    declare -F phalanx_cmd_harden >/dev/null || source "${PHALANX_ROOT}/commands/harden.sh"   # déjà défini (ou doublure d épreuve) : on ne le redéfinit pas
    local rc=0
    phalanx_cmd_harden --restore "$@" || rc=$?
    phalanx_watchdog_disarm >/dev/null 2>&1 || true
    return "$rc"
}
