#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ══════════════════════════════════════════════════════════════════
# 🧪 PHALANX Tests :: retour arrière du pare-feu et limiteur de connexions — né du banc d'hôte du 2026-12-09 (vrai noyau, vrai sshd) :
#   • « rollback » et le délai de garde rendaient 0 en disant « iptables restauré » MAIS laissaient la chaîne PHALANX_IN et la politique DROP
#     en place (la sauvegarde d'une machine sans règle est VIDE ; « iptables-restore » d'un fichier vide ne vide rien) : l'opérateur restait dehors.
#   • le limiteur de connexions neuves (4 en 60 s) RENOUVELAIT son délai à chaque tentative refusée : un client qui réessaie n'était jamais libéré.
# Outils factices À ÉTAT, calqués sur le comportement RÉEL observé : « iptables-save » d'un pare-feu vide n'écrit rien ; « iptables-restore » d'une entrée vide ne touche à rien.
# Ce qu'ils ne prouvent pas : le noyau — c'est le banc d'hôte (T5, T2, T9) qui le prouve.
# ══════════════════════════════════════════════════════════════════
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHALANX_ROOT="${PHALANX_ROOT_OVERRIDE:-$(dirname "$SCRIPT_DIR")}"; export PHALANX_ROOT
source "${SCRIPT_DIR}/test_framework.sh"
source "${PHALANX_ROOT}/core/colors.sh"
source "${PHALANX_ROOT}/core/logger.sh"
source "${PHALANX_ROOT}/core/validators.sh"
source "${PHALANX_ROOT}/core/config.sh"
source "${PHALANX_ROOT}/core/safety.sh"
source "${PHALANX_ROOT}/commands/harden.sh"
PHALANX_LOG_LEVEL="FATAL"

FAKE="$(mktemp -d)"; trap 'rm -rf "$FAKE"' EXIT
export FAKE_DIR="$FAKE"; mkdir -p "$FAKE/bin"

# ── iptables factice À ÉTAT : $FAKE/rules ("CHAINE|arguments", « chain:X » pour une chaîne), $FAKE/policy (politique de INPUT) ──
cat > "$FAKE/bin/iptables" <<'EOS'
#!/usr/bin/env bash
echo "iptables $*" >> "$FAKE_DIR/calls"
touch "$FAKE_DIR/rules"; [ -f "$FAKE_DIR/policy" ] || echo ACCEPT > "$FAKE_DIR/policy"
c="$1"; shift
case "$c" in
  -N) grep -qx "chain:$1" "$FAKE_DIR/rules" && exit 1; echo "chain:$1" >> "$FAKE_DIR/rules" ;;
  -F) sed -i "/^$1|/d" "$FAKE_DIR/rules" ;;
  -X) [ -e "$FAKE_DIR/refuse_X" ] && exit 1; grep -qx "chain:$1" "$FAKE_DIR/rules" || exit 1; sed -i "/^chain:$1\$/d" "$FAKE_DIR/rules" ;;
  -A) ch="$1"; shift; echo "$ch|$*" >> "$FAKE_DIR/rules" ;;
  -I) ch="$1"; shift 2; { echo "$ch|$*"; cat "$FAKE_DIR/rules"; } > "$FAKE_DIR/rules.n"; mv "$FAKE_DIR/rules.n" "$FAKE_DIR/rules" ;;
  -C) ch="$1"; shift; grep -qxF "$ch|$*" "$FAKE_DIR/rules" ;;
  -D) ch="$1"; shift; l="$ch|$*"; n="$(grep -nxF -- "$l" "$FAKE_DIR/rules" | head -1 | cut -d: -f1)"; [ -n "$n" ] || exit 1; sed -i "${n}d" "$FAKE_DIR/rules" ;;
  -P) echo "$2" > "$FAKE_DIR/policy" ;;
  -S) if [ "${1:-}" = INPUT ]; then echo "-P INPUT $(cat "$FAKE_DIR/policy")"; else grep -qx "chain:$1" "$FAKE_DIR/rules" || exit 1; grep "^$1|" "$FAKE_DIR/rules" | sed "s/^$1|/-A $1 /"; fi ;;
  *) exit 0 ;;
esac
EOS
# iptables-save : un pare-feu VIDE n'écrit RIEN (comportement réel observé) ; iptables-restore d'une entrée vide ne touche à rien
printf '#!/usr/bin/env bash\n{ [ -s "$FAKE_DIR/rules" ] || [ "$(cat "$FAKE_DIR/policy" 2>/dev/null || echo ACCEPT)" != ACCEPT ]; } && echo "*filter" && echo COMMIT\nexit 0\n' > "$FAKE/bin/iptables-save"
printf '#!/usr/bin/env bash\ncat >/dev/null\nexit 0\n' > "$FAKE/bin/iptables-restore"
printf '#!/usr/bin/env bash\nexit 0\n' > "$FAKE/bin/systemctl"
chmod +x "$FAKE/bin/"*; export PATH="$FAKE/bin:$PATH"

reset() { rm -rf "$FAKE/rules" "$FAKE/policy" "$FAKE/calls" "$FAKE/refuse_X" "$FAKE/backup"; touch "$FAKE/calls"; _HARDEN_DRY_RUN=false; _HARDEN_STEPS_DONE=0; unset SSH_CLIENT || true; }
etat_pare_feu() { echo "politique=$(cat "$FAKE/policy" 2>/dev/null || echo ACCEPT) chaine=$(grep -c '^chain:PHALANX_IN$' "$FAKE/rules" 2>/dev/null || true) saut=$(grep -cxF 'INPUT|-j PHALANX_IN' "$FAKE/rules" 2>/dev/null || true)"; }
# Sauvegarde avant, durcissement, état : « durci » = DROP + chaîne + saut
durcir() { PHALANX_BACKUP_DIR="$FAKE/backup" _harden_backup >/dev/null 2>&1; SAUVEGARDE="$(ls -d "$FAKE"/backup/harden-* | head -1)"; _HARDEN_SSH_PORT=2222 _harden_firewall >/dev/null 2>&1; }

test_retour_arriere_pare_feu() {
    test_group "Retour arrière : le pare-feu est RENDU (sauvegarde vide comprise)"
    reset; durcir
    test_case "banc : la machine est bien durcie avant le retour arrière (politique DROP, chaîne, saut)"
    assert_equals "politique=DROP chaine=1 saut=1" "$(etat_pare_feu)"
    test_case "la sauvegarde d'un pare-feu vide est VIDE (c'est le cas réel qui trompait « iptables-restore »)"
    assert_true "[[ ! -s '$SAUVEGARDE/iptables.backup' ]]"
    local rc=0 out
    out="$(bash "$SAUVEGARDE/restore.sh" --firewall-only 2>&1)" || rc=$?
    test_case "restore.sh --firewall-only : code 0"
    assert_equals 0 "$rc"
    test_case "après le retour arrière : politique INPUT rendue (ACCEPT), chaîne PHALANX_IN retirée, saut retiré"
    assert_equals "politique=ACCEPT chaine=0 saut=0" "$(etat_pare_feu)"
    test_case "il ne dit « démonté » que parce que c'est vrai"
    assert_contains "$out" "démonté"
    test_case "idempotent : un second retour arrière ne change rien et rend 0"
    rc=0; bash "$SAUVEGARDE/restore.sh" --firewall-only >/dev/null 2>&1 || rc=$?
    assert_equals 0 "$rc"
    assert_equals "politique=ACCEPT chaine=0 saut=0" "$(etat_pare_feu)"
}

test_retour_arriere_politique_d_origine() {
    test_group "Retour arrière : la politique d'ORIGINE est rendue (jamais ACCEPT imposé)"
    reset; echo DROP > "$FAKE/policy"; durcir
    bash "$SAUVEGARDE/restore.sh" --firewall-only >/dev/null 2>&1
    test_case "machine qui était en DROP : elle y retourne, sans la chaîne PHALANX_IN"
    assert_equals "politique=DROP chaine=0 saut=0" "$(etat_pare_feu)"
}

test_retour_arriere_sans_mensonge() {
    test_group "Retour arrière : un échec est DIT, jamais « restauré » à tort"
    reset; durcir; touch "$FAKE/refuse_X"
    local rc=0 out
    out="$(bash "$SAUVEGARDE/restore.sh" --firewall-only 2>&1)" || rc=$?
    test_case "chaîne impossible à retirer : code non nul"
    assert_true "[[ $rc -ne 0 ]]"
    test_case "…et le message dit que PHALANX_IN est encore présente"
    assert_contains "$out" "encore présente"
    test_case "…et ne prétend pas « démonté »"
    assert_not_contains "$out" "démonté"
    test_case "même en échec, la politique INPUT n'est PAS laissée en DROP (l'accès est rendu d'abord)"
    assert_contains "$(etat_pare_feu)" "politique=ACCEPT"
}

test_limiteur_sans_renouvellement() {
    test_group "Limiteur de connexions neuves : il se libère, il ne punit pas l'insistance"
    reset; durcir
    local regles; regles="$(grep '^PHALANX_IN|' "$FAKE/rules" | grep -- '--name SSH' || true)"
    test_case "aucune règle « --update » : une tentative refusée ne renouvelle PAS le délai"
    assert_not_contains "$regles" "--update"
    test_case "le test (--rcheck) vient AVANT l'enregistrement (--set) : seules les connexions acceptées sont comptées"
    local nr ns
    nr="$(grep -n -- '--rcheck' <<<"$regles" | head -1 | cut -d: -f1 || true)"; ns="$(grep -n -- '--set' <<<"$regles" | head -1 | cut -d: -f1 || true)"
    assert_true "[[ -n '$nr' && -n '$ns' && $nr -lt $ns ]]"
    test_case "l'enregistrement et l'acceptation sont UNE règle : un refus n'est jamais enregistré"
    assert_true "grep -- '--set' <<<\"$regles\" | grep -q -- '-j ACCEPT'"
    test_case "seuil : au moins 10 connexions neuves par minute et par source (un opérateur ouvre plusieurs sessions, scp, ansible)"
    local hits; hits="$(grep -o -- '--hitcount [0-9]*' <<<"$regles" | head -1 | awk '{print $2}' || true)"
    assert_true "[[ -n '$hits' && $hits -ge 10 && $hits -le 20 ]]"
}

main() {
    test_suite_start "PHALANX :: Retour arrière du pare-feu et limiteur (banc du 2026-12-09)"
    test_retour_arriere_pare_feu
    test_retour_arriere_politique_d_origine
    test_retour_arriere_sans_mensonge
    test_limiteur_sans_renouvellement
    echo ""
    test_suite_end
}
main "$@"
