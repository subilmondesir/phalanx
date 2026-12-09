#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# 🧬 Mutants de la sûreté du geste : on CASSE volontairement une copie du code ; la suite test_safety.sh doit alors ÉCHOUER. Un mutant qui survit = une épreuve trop molle.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; ROOT="$(dirname "$SCRIPT_DIR")"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; fails=0; n=0
muter() { # muter NOM FICHIER 'expression sed' [SUITE]   (SUITE : test_safety.sh par défaut)
  local suite="${4:-test_safety.sh}"
  n=$((n+1)); rm -rf "$T/m"; mkdir -p "$T/m"; cp -a "$ROOT/." "$T/m/"
  sed -i "$3" "$T/m/$2"
  if cmp -s "$ROOT/$2" "$T/m/$2"; then echo "FAIL $1 : la mutation n'a rien changé (motif périmé)"; fails=$((fails+1)); return; fi
  if PHALANX_ROOT_OVERRIDE="$T/m" bash "$T/m/tests/$suite" >/dev/null 2>&1; then echo "FAIL $1 : le mutant SURVIT"; fails=$((fails+1)); else echo "ok   $1 : mutant tué"; fi
}
muter "politique DROP avant la construction"        commands/harden.sh 's|^    iptables -N "\$chain" 2>/dev/null \|\| true$|    iptables -P INPUT DROP; iptables -N "$chain" 2>/dev/null \|\| true|'
muter "vidage de INPUT avant la politique"          commands/harden.sh 's|^    iptables -F "\$chain"$|    iptables -F INPUT; iptables -F "$chain"|'
muter "ouverture de tous les ports par SYN limité"  commands/harden.sh 's|^    iptables -A "\$chain" -p icmp -j DROP$|    iptables -A "$chain" -p icmp -j DROP; iptables -A "$chain" -p tcp --syn -m limit --limit 1/s -j ACCEPT|'
muter "règle « établies » retirée"                  commands/harden.sh 's|^    iptables -A "\$chain" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT$|    true|'
muter "pré-vol anti-verrouillage retiré"            commands/harden.sh 's|^    phalanx_preflight_lockout \|\| return 1$|    true|'
muter "pas de port SSH déjà en écoute"              commands/harden.sh 's|done < <(phalanx_sshd_ports)|done < <(true)|'
muter "délai de garde jamais exécuté"               core/safety.sh 's|bash "\$3" >"\$2/watchdog.log" 2>&1|true|'
muter "désarmement sans effet"                      core/safety.sh 's|^    rm -f "\${dir}/watchdog.deadline"$|    true|'
muter "ssh.socket jamais redémarré"                core/safety.sh 's|systemctl daemon-reload \&\& systemctl restart ssh.socket|systemctl daemon-reload|'
muter "extension socket sans remise à zéro"        core/safety.sh 's|^        echo "ListenStream="$|        true|'
# ── plan, consentement, jetons ─────────────────────────────────────────────────────────────────────────────
muter "plan modifié accepté (empreinte non contrôlée)"   core/plan.sh 's|\[\[ "\$carried" == "\$recomputed" \&\& -n "\$carried" \]\] \|\||true \|\||' test_plan.sh
muter "plan périmé accepté"                              core/plan.sh 's|\[\[ "\$exp" =~ \^\[0-9\]+\$ \]\] \&\& (( exp > \$(date +%s) )) \|\||true \|\||' test_plan.sh
muter "plan d'une autre machine accepté"                 core/plan.sh 's|\[\[ "\$(phalanx_plan_get "\$file" host_id_sha256)" == "\$(phalanx_host_id)" \]\] \|\||true \|\||' test_plan.sh
muter "changement d'état ignoré"                         core/plan.sh 's|\[\[ "\$(phalanx_plan_get "\$file" state_fingerprint)" == "\$(phalanx_state_fingerprint)" \]\] \|\||true \|\||' test_plan.sh
muter "sshd_config absent de l'empreinte d'état"         core/plan.sh 's|echo "sshd_config=\$(_plan_file_sha "\$sshd")"|true|' test_plan.sh
muter "jeton réutilisable"                               core/plan.sh 's|^    rm -f "\$f"$|    true|' test_plan.sh
muter "jeton sans expiration"                            core/plan.sh 's|\[\[ "\$d" == "\$digest" \&\& "\$exp" -gt "\$(date +%s)" \]\] \&\& rc=0|[[ "$d" == "$digest" ]] \&\& rc=0|' test_plan.sh
muter "empreinte donnée non comparée au plan"            commands/apply.sh 's|\[\[ "\$digest" == "\$real" \]\] \|\||true \|\||' test_plan.sh
muter "jeton accepté sans contrôle"                      commands/apply.sh 's|phalanx_token_consume "\$token" "\$real" \|\||true \|\||' test_plan.sh
echo; [ "$fails" = 0 ] && echo "VERT — $n mutants tués" || echo "ROUGE — $fails survivant(s) sur $n"; exit "$fails"
