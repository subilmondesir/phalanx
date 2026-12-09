#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🧪 PHALANX Tests :: sûreté du geste — avec des OUTILS FACTICES (iptables, sshd, systemctl) : aucun effet sur la machine.
# Ce que ces épreuves prouvent : l'ORDRE des appels, l'absence de trou, l'idempotence, les refus, le délai de garde.
# Ce qu'elles ne prouvent PAS : le comportement d'un vrai noyau ; cela exige le banc d'hôte jetable (VM).
# ═══════════════════════════════════════════════════════════════════════════════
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
export FAKE_DIR="$FAKE"
mkdir -p "$FAKE/bin"

# ── Outils factices ────────────────────────────────────────────────────────────
cat > "$FAKE/bin/iptables" <<'EOS'
#!/usr/bin/env bash
# iptables factice à état : règles dans $FAKE_DIR/rules ("CHAINE|arguments"), appels dans $FAKE_DIR/calls
echo "iptables $*" >> "$FAKE_DIR/calls"
touch "$FAKE_DIR/rules"
c="$1"; shift
case "$c" in
  -N) grep -qx "chain:$1" "$FAKE_DIR/rules" && exit 1; echo "chain:$1" >> "$FAKE_DIR/rules" ;;
  -F) sed -i "/^$1|/d" "$FAKE_DIR/rules" ;;
  -A) ch="$1"; shift; echo "$ch|$*" >> "$FAKE_DIR/rules" ;;
  -I) ch="$1"; shift 2; { echo "$ch|$*"; cat "$FAKE_DIR/rules"; } > "$FAKE_DIR/rules.n"; mv "$FAKE_DIR/rules.n" "$FAKE_DIR/rules" ;;
  -C) ch="$1"; shift; grep -qxF "$ch|$*" "$FAKE_DIR/rules" ;;
  -P) echo "$1 $2" > "$FAKE_DIR/policy" ;;
  *) exit 0 ;;
esac
EOS
cat > "$FAKE/bin/sshd" <<'EOS'
#!/usr/bin/env bash
echo "sshd $*" >> "$FAKE_DIR/calls"
case "$1" in
  -t) f="$3"; grep -q "SYNTAXE_INVALIDE" "$f" && exit 1; exit 0 ;;
  -T) cat "$FAKE_DIR/sshd_T" 2>/dev/null; exit 0 ;;
esac
EOS
cat > "$FAKE/bin/systemctl" <<'EOS'
#!/usr/bin/env bash
echo "systemctl $*" >> "$FAKE_DIR/calls"
[[ "$*" == "is-active --quiet ssh.socket" ]] && { [[ -e "$FAKE_DIR/socket_active" ]]; exit; }
exit 0
EOS
cat > "$FAKE/bin/ss" <<'EOS'
#!/usr/bin/env bash
echo "LISTEN 0 128 0.0.0.0:2222 users:((\"sshd\"))"
EOS
chmod +x "$FAKE/bin/"*
export PATH="$FAKE/bin:$PATH"

reset() { rm -f "$FAKE/rules" "$FAKE/policy" "$FAKE/calls" "$FAKE/sshd_T" "$FAKE/socket_active"; rm -rf "$FAKE/sock.d"; touch "$FAKE/calls"; _HARDEN_DRY_RUN=false; _HARDEN_STEPS_DONE=0; unset SSH_CLIENT 2>/dev/null || true; }
ln_of() { grep -nF -- "$1" "$FAKE/calls" | head -1 | cut -d: -f1; }   # numéro d'appel (vide si absent)

test_pare_feu_ordre() {
    test_group "Pare-feu : ordre sûr (une session établie ne se coupe pas)"
    reset; printf 'port 22\n' > "$FAKE/sshd_T"
    _HARDEN_SSH_PORT=2222 _harden_firewall >/dev/null 2>&1
    local est hook pol
    est="$(ln_of "-A PHALANX_IN -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT")"
    hook="$(ln_of "-I INPUT 1 -j PHALANX_IN")"
    pol="$(ln_of "-P INPUT DROP")"

    test_case "règle « connexions établies » posée"
    assert_not_empty "$est"
    test_case "chaîne branchée en tête de INPUT"
    assert_not_empty "$hook"
    test_case "politique DROP appliquée"
    assert_not_empty "$pol"
    test_case "DROP vient APRÈS la règle « établies »"
    assert_true "[[ -n '$est' && -n '$pol' && $est -lt $pol ]]"
    test_case "DROP vient APRÈS le branchement de la chaîne"
    assert_true "[[ -n '$hook' && -n '$pol' && $hook -lt $pol ]]"
    test_case "DROP est le DERNIER appel qui modifie INPUT (aucune règle ajoutée après)"
    assert_true "[[ \$(grep -c '' '$FAKE/calls') -ge $pol && -z \"\$(tail -n +$((pol+1)) '$FAKE/calls' | grep -E ' -(A|I|F) ')\" ]]"
    test_case "jamais de vidage de la chaîne INPUT (-F INPUT)"
    assert_not_contains "$(cat "$FAKE/calls")" "-F INPUT"
    test_case "FORWARD n'est pas touché"
    assert_not_contains "$(cat "$FAKE/calls")" "FORWARD"
}

test_pare_feu_pas_de_trou() {
    test_group "Pare-feu : aucune ouverture involontaire"
    reset; printf 'port 22\n' > "$FAKE/sshd_T"
    _HARDEN_SSH_PORT=2222 _harden_firewall >/dev/null 2>&1
    test_case "aucun ACCEPT de SYN sans --dport (l'ancien « flood » ouvrait tous les ports)"
    assert_false "grep -E -- '--syn' '$FAKE/rules' | grep -v -- '--dport' | grep -q ACCEPT"
    test_case "ports SSH ouverts = nouveau (2222) ET port où sshd écoute déjà (22)"
    assert_true "grep -q -- '--dport 2222' '$FAKE/rules' && grep -q -- '--dport 22 ' '$FAKE/rules'"
    test_case "aucun ACCEPT inconditionnel hors loopback et établies"
    assert_false "grep -E '\\|-j ACCEPT\$' '$FAKE/rules'"
}

test_pare_feu_idempotent() {
    test_group "Pare-feu : idempotence"
    reset; printf 'port 22\n' > "$FAKE/sshd_T"
    _HARDEN_SSH_PORT=2222 _harden_firewall >/dev/null 2>&1
    local avant apres sauts
    avant="$(sort "$FAKE/rules" | md5sum)"
    _HARDEN_SSH_PORT=2222 _harden_firewall >/dev/null 2>&1
    apres="$(sort "$FAKE/rules" | md5sum)"
    test_case "seconde application : règles identiques"
    assert_equals "$avant" "$apres"
    sauts="$(grep -c '^INPUT|-j PHALANX_IN$' "$FAKE/rules")"
    test_case "un seul saut vers PHALANX_IN dans INPUT"
    assert_equals 1 "$sauts"
}

test_pare_feu_dry_run() {
    test_group "Pare-feu : simulation"
    reset; _HARDEN_DRY_RUN=true
    _HARDEN_SSH_PORT=2222 _harden_firewall >/dev/null 2>&1
    test_case "dry-run : aucun appel à iptables"
    assert_false "grep -q '^iptables' '$FAKE/calls'"
    _HARDEN_DRY_RUN=false
}

test_preflight() {
    test_group "Pré-vol anti-verrouillage"
    reset
    local h="$FAKE/home"; mkdir -p "$h/alice/.ssh" "$h/bob/.ssh"
    printf 'root:x:0:0::/root:/bin/bash\nalice:x:1000:1000::%s/alice:/bin/bash\nbob:x:1001:1001::%s/bob:/usr/sbin/nologin\n' "$h" "$h" > "$FAKE/passwd"
    export PHALANX_PASSWD_FILE="$FAKE/passwd"

    test_case "aucune clé : REFUS"
    assert_false "phalanx_preflight_lockout"
    : > "$h/alice/.ssh/authorized_keys"
    test_case "authorized_keys vide : REFUS"
    assert_false "phalanx_preflight_lockout"
    echo "ssh-ed25519 AAAAC3Nza alice@poste" > "$h/bob/.ssh/authorized_keys"
    test_case "clé seulement chez un compte sans shell (nologin) : REFUS"
    assert_false "phalanx_preflight_lockout"
    echo "ssh-ed25519 AAAAC3Nza alice@poste" > "$h/alice/.ssh/authorized_keys"
    test_case "utilisateur non-root avec clé : accepté"
    assert_true "phalanx_preflight_lockout"
    test_case "le refus dit la cause et le remède"
    : > "$h/alice/.ssh/authorized_keys"
    assert_contains "$(phalanx_preflight_lockout 2>&1 || true)" "Remède"
    unset PHALANX_PASSWD_FILE
}

test_ssh_refuse_sans_cle() {
    test_group "Module SSH : refus sans clé (aucune écriture)"
    reset
    printf 'root:x:0:0::/root:/bin/bash\n' > "$FAKE/passwd"; export PHALANX_PASSWD_FILE="$FAKE/passwd"
    local out rc=0
    out="$(_harden_ssh 2>&1)" || rc=$?
    test_case "_harden_ssh sans utilisateur à clé : échec"
    assert_true "[[ $rc -ne 0 ]]"
    test_case "le refus vient du pré-vol (REFUS), pas d'une erreur d'écriture"
    assert_contains "$out" "REFUS"
    test_case "aucun appel sshd ni systemctl n'a eu lieu"
    assert_empty "$(grep -E '^(sshd|systemctl)' "$FAKE/calls" || true)"
    unset PHALANX_PASSWD_FILE
}

test_activation_par_socket() {
    test_group "Activation par socket (ssh.socket, Ubuntu 24.04)"
    reset; export PHALANX_SOCKET_DROPIN_DIR="$FAKE/sock.d"
    test_case "ssh.socket inactif : détecté inactif"
    assert_false "phalanx_sshd_socket_active"
    touch "$FAKE/socket_active"
    test_case "ssh.socket actif : détecté actif"
    assert_true "phalanx_sshd_socket_active"
    phalanx_sshd_socket_dropin 2222 >/dev/null 2>&1
    local f="$FAKE/sock.d/phalanx.conf"
    test_case "l'extension remet la liste à zéro puis ouvre 2222 en IPv4 et IPv6"
    assert_contains "$(cat "$f")" "ListenStream=
ListenStream=0.0.0.0:2222
ListenStream=[::]:2222"
    local dr rs
    dr="$(ln_of "systemctl daemon-reload")"; rs="$(ln_of "systemctl restart ssh.socket")"
    test_case "systemd relit les unités PUIS redémarre le socket (dans cet ordre)"
    assert_true "[[ -n '$dr' && -n '$rs' && $dr -lt $rs ]]"
    phalanx_sshd_socket_dropin_remove >/dev/null 2>&1
    test_case "le retour arrière supprime l'extension"
    assert_false "[[ -e '$f' ]]"
    test_case "le script de restauration retire aussi l'extension (restore.sh)"
    assert_contains "$(cat "${PHALANX_ROOT}/commands/harden.sh")" "rm -f /etc/systemd/system/ssh.socket.d/phalanx.conf"
    unset PHALANX_SOCKET_DROPIN_DIR
}

test_candidate_et_effectif() {
    test_group "sshd : configuration candidate et configuration effective"
    reset
    printf 'Port 22\n' > "$FAKE/sshd_config"
    test_case "bloc valide : candidate acceptée"
    assert_true "printf 'Port 2222\n' | phalanx_sshd_candidate_ok '$FAKE/sshd_config'"
    test_case "bloc invalide : candidate REFUSÉE"
    assert_false "printf 'SYNTAXE_INVALIDE\n' | phalanx_sshd_candidate_ok '$FAKE/sshd_config'"
    test_case "le vrai fichier n'est jamais modifié par la validation"
    assert_equals "Port 22" "$(cat "$FAKE/sshd_config")"

    printf 'passwordauthentication no\npermitrootlogin no\nmaxauthtries 3\n' > "$FAKE/sshd_T"
    test_case "configuration effective conforme : acceptée"
    assert_true "phalanx_sshd_effective_ok passwordauthentication=no permitrootlogin=no maxauthtries=3"
    printf 'passwordauthentication yes\npermitrootlogin no\nmaxauthtries 3\n' > "$FAKE/sshd_T"
    test_case "directive antérieure qui l'emporte (passwordauthentication yes) : REFUS"
    assert_false "phalanx_sshd_effective_ok passwordauthentication=no permitrootlogin=no maxauthtries=3"
    test_case "le refus nomme la directive ignorée"
    assert_contains "$(phalanx_sshd_effective_ok passwordauthentication=no 2>&1 || true)" "passwordauthentication"
}

test_delai_de_garde() {
    test_group "Délai de garde (retour arrière automatique)"
    reset
    export PHALANX_STATE_DIR="$FAKE/state"
    printf '#!/usr/bin/env bash\ntouch "%s/RESTAURE"\n' "$FAKE" > "$FAKE/restore.sh"; chmod +x "$FAKE/restore.sh"

    rm -f "$FAKE/RESTAURE"
    phalanx_watchdog_arm 1 "$FAKE/restore.sh"
    test_case "armé : secondes restantes > 0"
    assert_true "[[ \$(phalanx_watchdog_remaining) -ge 0 && -f '$FAKE/state/watchdog.deadline' ]]"
    sleep 3
    test_case "sans confirmation : le retour arrière S'EXÉCUTE seul"
    assert_file_exists "$FAKE/RESTAURE"

    rm -f "$FAKE/RESTAURE"
    phalanx_watchdog_arm 2 "$FAKE/restore.sh"
    test_case "confirmation : désarmement signalé"
    assert_true "phalanx_watchdog_disarm"
    sleep 4
    test_case "après confirmation : le retour arrière ne s'exécute PAS"
    assert_false "[[ -e '$FAKE/RESTAURE' ]]"
    test_case "désarmer sans rien d'armé : code 1"
    assert_false "phalanx_watchdog_disarm"
    unset PHALANX_STATE_DIR
}

test_flux_harden() {
    test_group "Flux harden : consentement et code de sortie"
    reset
    test_case "--output json sans --force ni --dry-run : REFUSÉ (code 2)"
    local rc=0
    (phalanx_cmd_harden --output json >/dev/null 2>&1) || rc=$?
    assert_equals 2 "$rc"
    test_case "--confirm-timeout non numérique : refusé (code 2)"
    rc=0; (phalanx_cmd_harden --confirm-timeout abc >/dev/null 2>&1) || rc=$?
    assert_equals 2 "$rc"
    test_case "--dry-run --output json : accepté sans --force"
    rc=0; (phalanx_cmd_harden --dry-run --output json --skip-fail2ban --skip-sysctl >/dev/null 2>&1) || rc=$?
    assert_equals 0 "$rc"
}

main() {
    test_suite_start "PHALANX :: Sûreté du geste"
    test_pare_feu_ordre
    test_pare_feu_pas_de_trou
    test_pare_feu_idempotent
    test_pare_feu_dry_run
    test_preflight
    test_ssh_refuse_sans_cle
    test_activation_par_socket
    test_candidate_et_effectif
    test_delai_de_garde
    test_flux_harden
    echo ""
    test_suite_end
}
main "$@"
