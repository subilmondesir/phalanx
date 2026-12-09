#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX Command :: harden.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Durcissement sécurisé complet de l'instance EC2
# Usage: phalanx harden [options]
# ═══════════════════════════════════════════════════════════════════════════════

# ── Guard : évite l'exécution directe ──────────────────────────────────────────
if [[ -z "${PHALANX_ROOT:-}" ]]; then
    echo "Ce script doit être exécuté via 'phalanx harden'" >&2
    exit 1
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Variables locales
# ═══════════════════════════════════════════════════════════════════════════════

declare -g _HARDEN_BACKUP_DIR=""
declare -g _HARDEN_DRY_RUN=false
declare -g _HARDEN_STEPS_DONE=0
declare -g _HARDEN_STEPS_TOTAL=6
declare -g _HARDEN_SSH_PORT=""
declare -g _HARDEN_SSH_PRESERVED=false
declare -g _HARDEN_TARGET="ec2"
declare -g _HARDEN_OUTPUT="text"
declare -gA _HARDEN_MODULE_STATUS=()
declare -g _HARDEN_INTERRUPTED=false
declare -g _HARDEN_WATCHDOG_ARMED=false
declare -g _HARDEN_INTERRUPTED_SIGNAL=""

# ═══════════════════════════════════════════════════════════════════════════════
# Aide de la commande
# ═══════════════════════════════════════════════════════════════════════════════

_harden_help() {
    cat << EOF
${STY_BOLD}PHALANX HARDEN${RST} — Durcissement sécurisé

${STY_BOLD}USAGE${RST}
    phalanx harden [options]

${STY_BOLD}DESCRIPTION${RST}
    Applique un durcissement sécurisé complet sur l'instance.
    
    ⚠️  Ce script modifie la configuration système.
    ⚠️  Une sauvegarde est créée automatiquement.
    ⚠️  Exécutez --dry-run d'abord pour prévisualiser.

${STY_BOLD}OPTIONS${RST}
    ${PHALANX_AZURE}-t, --target ec2|linux${RST} Cible (défaut: ec2; linux omet les conseils SG AWS)
    ${PHALANX_AZURE}-o, --output text|json${RST} Format de sortie (défaut: text; json inhibe stdout)
    ${PHALANX_AZURE}--ssh-port PORT${RST}      Nouveau port SSH (défaut: 2222)
    ${PHALANX_AZURE}--skip-ssh${RST}           Ne pas modifier SSH
    ${PHALANX_AZURE}--skip-firewall${RST}      Ne pas configurer le firewall
    ${PHALANX_AZURE}--skip-fail2ban${RST}      Ne pas installer Fail2Ban
    ${PHALANX_AZURE}--skip-sysctl${RST}        Ne pas optimiser sysctl
    ${PHALANX_AZURE}--dry-run${RST}            Prévisualisation sans modification
    ${PHALANX_AZURE}--force${RST}              Pas de confirmation
    ${PHALANX_AZURE}--restore${RST}            Restaurer depuis la sauvegarde
    ${PHALANX_AZURE}--confirm${RST}            Confirmer depuis une NOUVELLE session (désarme le retour arrière, persiste le pare-feu)
    ${PHALANX_AZURE}--confirm-timeout S${RST}  Délai avant retour arrière automatique non confirmé (défaut: 180 s ; 0 = aucune garde, déconseillé)
    ${PHALANX_AZURE}-h, --help${RST}           Affiche cette aide

${STY_BOLD}MODULES DE DURCISSEMENT${RST}
    1. ${PHALANX_GOLD}SSH${RST}          Configuration sécurisée, nouveau port
    2. ${PHALANX_GOLD}Firewall${RST}     Règles iptables strictes
    3. ${PHALANX_GOLD}Fail2Ban${RST}     Protection anti-brute force
    4. ${PHALANX_GOLD}Sysctl${RST}       Optimisations kernel
    5. ${PHALANX_GOLD}Services${RST}     Désactivation services inutiles
    6. ${PHALANX_GOLD}Audit${RST}        Configuration logging

${STY_BOLD}EXEMPLES${RST}
    ${PHALANX_SLATE}# Prévisualisation${RST}
    phalanx harden --dry-run

    ${PHALANX_SLATE}# Durcissement avec port SSH personnalisé${RST}
    phalanx harden --ssh-port 2222

    ${PHALANX_SLATE}# Durcissement partiel (firewall uniquement)${RST}
    phalanx harden --skip-ssh --skip-fail2ban --skip-sysctl

${STY_BOLD}⚠️  IMPORTANT${RST}
    - Testez une nouvelle connexion SSH AVANT de fermer la session actuelle
    - Mettez à jour vos Security Groups AWS avec le nouveau port
    - Gardez le script de restauration accessible

EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions utilitaires
# ═══════════════════════════════════════════════════════════════════════════════

# Log une étape
_harden_step() {
    _HARDEN_STEPS_DONE=$(( _HARDEN_STEPS_DONE + 1 ))
    echo ""
    echo -e "${PHALANX_GOLD}[${_HARDEN_STEPS_DONE}/${_HARDEN_STEPS_TOTAL}]${RST} ${STY_BOLD}$1${RST}"
    echo -e "${PHALANX_SLATE}────────────────────────────────────────${RST}"
}

# Exécute une commande (ou simule en dry-run)
_harden_exec() {
    local description="$1"
    shift

    if [[ "$_HARDEN_DRY_RUN" == "true" ]]; then
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} $description"
        echo -e "   ${PHALANX_SLATE}\$ $*${RST}"
        return 0
    fi

    log_debug "Exécution: $*"
    if "$@" 2>/dev/null; then
        echo -e "   ${ICO_SUCCESS} $description"
        return 0
    else
        echo -e "   ${ICO_ERROR} $description"
        return 1
    fi
}

# Appends a configuration block to a file only if the marker string is absent.
# Idempotent : a second run detects the marker and skips the write.
# Usage: _harden_config_ensure "MARKER" "/path/to/file" << 'EOF'
#          content block
#        EOF
_harden_config_ensure() {
    local marker="$1"
    local file="$2"

    if grep -qF "$marker" "$file" 2>/dev/null; then
        cat > /dev/null  # consume heredoc stdin, avoid broken pipe
        echo -e "   ${ICO_INFO} Déjà configuré: $(basename "$file")"
        return 0
    fi

    cat >> "$file"
    echo -e "   ${ICO_SUCCESS} Configuré: $(basename "$file")"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Sauvegarde
# ═══════════════════════════════════════════════════════════════════════════════

_harden_backup() {
    _harden_step "Sauvegarde des configurations"
    
    local timestamp
    timestamp=$(date +%Y%m%d_%H%M%S)
    _HARDEN_BACKUP_DIR="${PHALANX_BACKUP_DIR}/harden-${timestamp}"
    
    if [[ "$_HARDEN_DRY_RUN" == "true" ]]; then
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Création de: ${_HARDEN_BACKUP_DIR}"
        return 0
    fi
    
    mkdir -p "$_HARDEN_BACKUP_DIR"
    chmod 700 "$_HARDEN_BACKUP_DIR"
    
    # Fichiers à sauvegarder
    local files=(
        "/etc/ssh/sshd_config"
        "/etc/sysctl.conf"
        "/etc/security/limits.conf"
        "/etc/fail2ban/jail.local"
    )
    
    for file in "${files[@]}"; do
        if [[ -f "$file" ]]; then
            cp "$file" "${_HARDEN_BACKUP_DIR}/$(basename "$file").backup" 2>/dev/null
            echo -e "   ${ICO_SUCCESS} Sauvegardé: ${file}"
        fi
    done
    
    # Sauvegarde iptables
    if command -v iptables-save &>/dev/null; then
        iptables-save > "${_HARDEN_BACKUP_DIR}/iptables.backup" 2>/dev/null
        # Politique d'origine de INPUT : la sauvegarde d'un pare-feu VIDE est un fichier vide, qu'« iptables-restore » ne sait pas appliquer
        iptables -S INPUT 2>/dev/null | sed -n 's/^-P INPUT //p' > "${_HARDEN_BACKUP_DIR}/iptables.policy"
        echo -e "   ${ICO_SUCCESS} Sauvegardé: règles iptables"
    fi
    
    # Script de restauration
    cat > "${_HARDEN_BACKUP_DIR}/restore.sh" << 'RESTORE_EOF'
#!/usr/bin/env bash
# Script de restauration automatique PHALANX
set -euo pipefail

BACKUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "🔄 Restauration depuis: ${BACKUP_DIR}"

# Pare-feu : on DÉMONTE ce que PHALANX a posé (chaîne PHALANX_IN, saut dans INPUT) et on rend la politique d'ORIGINE de INPUT.
# Jamais « iptables-restore » d'une sauvegarde : un pare-feu vide donne un fichier vide, que « iptables-restore » n'applique pas — le durcissement restait en place.
restore_firewall() {
    command -v iptables >/dev/null 2>&1 || return 0
    local pol="ACCEPT" i
    [[ -f "${BACKUP_DIR}/iptables.policy" ]] && pol="$(head -1 "${BACKUP_DIR}/iptables.policy")"
    case "$pol" in ACCEPT|DROP) ;; *) pol="ACCEPT" ;; esac
    iptables -P INPUT ACCEPT 2>/dev/null || true          # l'accès est rendu D'ABORD : aucun trou pendant le démontage
    for i in 1 2 3 4 5; do iptables -D INPUT -j PHALANX_IN 2>/dev/null || break; done
    iptables -F PHALANX_IN 2>/dev/null || true
    iptables -X PHALANX_IN 2>/dev/null || true
    [[ -w /proc/net/xt_recent/SSH ]] && echo / > /proc/net/xt_recent/SSH 2>/dev/null   # le limiteur repart de zéro
    if iptables -S PHALANX_IN >/dev/null 2>&1 || iptables -C INPUT -j PHALANX_IN 2>/dev/null; then
        echo "❌ chaîne PHALANX_IN encore présente : le pare-feu N’A PAS été retiré (politique INPUT laissée à ACCEPT)"
        return 1
    fi
    [[ "$pol" == "ACCEPT" ]] || iptables -P INPUT "$pol" 2>/dev/null || true
    echo "✅ pare-feu PHALANX démonté (politique INPUT : ${pol})"
}

FW_RC=0
restore_firewall || FW_RC=1
if [[ "${1:-}" == "--firewall-only" ]]; then exit "$FW_RC"; fi

# Restaure les fichiers
for backup in "${BACKUP_DIR}"/*.backup; do
    [[ -f "$backup" ]] || continue
    original="${backup%.backup}"
    original="/etc/${original##*/}"
    
    case "$(basename "$backup")" in
        sshd_config.backup) original="/etc/ssh/sshd_config" ;;
        sysctl.conf.backup) original="/etc/sysctl.conf" ;;
        limits.conf.backup) original="/etc/security/limits.conf" ;;
        jail.local.backup) original="/etc/fail2ban/jail.local" ;;
        iptables.backup) continue ;;   # conservée comme trace ; le pare-feu est démonté ci-dessus
    esac
    
    if [[ -f "$original" || "$original" =~ ^/etc/ ]]; then
        cp "$backup" "$original" 2>/dev/null && echo "✅ Restauré: $original"
    fi
done

# Redémarre les services
# Activation par socket : retirer l'extension PHALANX et relire l'unité
if [ -f /etc/systemd/system/ssh.socket.d/phalanx.conf ]; then
    rm -f /etc/systemd/system/ssh.socket.d/phalanx.conf
    systemctl daemon-reload 2>/dev/null; systemctl restart ssh.socket 2>/dev/null && echo "✅ ssh.socket restauré"
fi
systemctl reload sshd 2>/dev/null && echo "✅ SSH rechargé"
systemctl restart fail2ban 2>/dev/null && echo "✅ Fail2Ban redémarré" || true

if [[ "$FW_RC" != 0 ]]; then echo "❌ Restauration INCOMPLÈTE : le pare-feu n’a pas été retiré"; exit 1; fi
echo "✅ Restauration terminée"
RESTORE_EOF
    
    chmod +x "${_HARDEN_BACKUP_DIR}/restore.sh"
    
    log_success "Sauvegarde: ${_HARDEN_BACKUP_DIR}"
    log_info "Restauration: ${_HARDEN_BACKUP_DIR}/restore.sh"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Durcissement SSH
# ═══════════════════════════════════════════════════════════════════════════════

_harden_ssh() {
    _harden_step "Durcissement SSH"
    
    local sshd_config="/etc/ssh/sshd_config"
    local new_port="${_HARDEN_SSH_PORT:-${SSH_NEW_PORT:-2222}}"
    
    # Détecte la connexion SSH actuelle
    if [[ -n "${SSH_CLIENT:-}" ]]; then
        _HARDEN_SSH_PRESERVED=true
        local client_ip="${SSH_CLIENT%% *}"
        log_info "Connexion SSH détectée depuis: ${client_ip}"
        log_warn "La connexion actuelle sera préservée"
    fi
    
    if [[ "$_HARDEN_DRY_RUN" == "true" ]]; then
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Nouveau port SSH: ${new_port}"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Désactivation: PasswordAuthentication"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Désactivation: PermitRootLogin"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Configuration: MaxAuthTries=3"
        return 0
    fi
    
    # Pré-vol anti-verrouillage : on ne coupe pas mots de passe et root sans clé d'un utilisateur non-root
    phalanx_preflight_lockout || return 1

    # Bloc à ajouter (idempotent via marqueur statique)
    local ssh_block
    ssh_block="$(cat << EOF

# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX Security Hardening - $(date -Iseconds)
# ═══════════════════════════════════════════════════════════════════════════════

# Port sécurisé
Port ${new_port}

# Authentification
PubkeyAuthentication yes
PasswordAuthentication no
PermitEmptyPasswords no
ChallengeResponseAuthentication no
UsePAM yes

# Restrictions
PermitRootLogin no
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no
PermitTunnel no

# Limites
MaxAuthTries 3
MaxSessions 2
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2

# Logging
LogLevel VERBOSE
SyslogFacility AUTH

# Algorithmes sécurisés
Ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com
MACs hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com
KexAlgorithms curve25519-sha256@libssh.org,ecdh-sha2-nistp521,ecdh-sha2-nistp384

# Bannière
Banner /etc/ssh/banner
EOF
)"

    # Validation de la configuration CANDIDATE avant toute écriture au vrai chemin
    if ! grep -qF "PHALANX Security Hardening" "$sshd_config" 2>/dev/null; then
        if ! printf '%s\n' "$ssh_block" | phalanx_sshd_candidate_ok "$sshd_config"; then
            log_error "Configuration sshd candidate invalide (sshd -t) — RIEN n'a été écrit"
            return 1
        fi
    fi
    printf '%s\n' "$ssh_block" | _harden_config_ensure "PHALANX Security Hardening" "$sshd_config"

    # Crée la bannière
    cat > /etc/ssh/banner << 'BANNER_EOF'
╔═══════════════════════════════════════════════════════════════════════════════╗
║                          🛡️ SYSTÈME SÉCURISÉ                                  ║
║  ⚠️  Accès autorisé uniquement — Activités surveillées                       ║
╚═══════════════════════════════════════════════════════════════════════════════╝
BANNER_EOF
    chmod 644 /etc/ssh/banner
    echo -e "   ${ICO_SUCCESS} Bannière SSH créée"
    
    # SELinux si actif
    if command -v getenforce &>/dev/null && [[ "$(getenforce 2>/dev/null)" != "Disabled" ]]; then
        semanage port -a -t ssh_port_t -p tcp "$new_port" 2>/dev/null || true
        echo -e "   ${ICO_SUCCESS} Port ${new_port} ajouté à SELinux"
    fi
    
    # Validation et rechargement
    if sshd -t 2>/dev/null; then
        systemctl reload sshd 2>/dev/null
        echo -e "   ${ICO_SUCCESS} SSH rechargé sur port ${new_port}"
        
        # Configuration EFFECTIVE : la première occurrence d'une directive l'emporte ; le bloc ajouté en fin de fichier peut être ignoré
        if ! phalanx_sshd_effective_ok passwordauthentication=no permitrootlogin=no maxauthtries=3; then
            log_error "Durcissement SSH non effectif — restauration de la configuration"
            if [[ -f "${_HARDEN_BACKUP_DIR}/sshd_config.backup" ]]; then
                cp "${_HARDEN_BACKUP_DIR}/sshd_config.backup" "$sshd_config"
                systemctl reload sshd 2>/dev/null || true
            fi
            return 1
        fi
        # Activation par socket (Ubuntu 24.04) : le port d'écoute vient de l'unité socket, il faut l'aligner sur la configuration effective
        if phalanx_sshd_socket_active; then
            local -a eff_ports=()
            mapfile -t eff_ports < <(phalanx_sshd_ports)
            if ! phalanx_sshd_socket_dropin "${eff_ports[@]}"; then
                log_error "Alignement de ssh.socket impossible — restauration de la configuration"
                phalanx_sshd_socket_dropin_remove
                if [[ -f "${_HARDEN_BACKUP_DIR}/sshd_config.backup" ]]; then cp "${_HARDEN_BACKUP_DIR}/sshd_config.backup" "$sshd_config"; systemctl reload sshd 2>/dev/null || true; fi
                return 1
            fi
            echo -e "   ${ICO_SUCCESS} ssh.socket aligné sur le(s) port(s): ${eff_ports[*]}"
        fi
        # Vérifie que le nouveau port écoute
        sleep 2
        if ss -tlnp | grep -q ":${new_port}"; then
            log_success "Port SSH ${new_port} actif"
        else
            log_warn "Port ${new_port} non détecté — vérifiez manuellement"
        fi
    else
        log_error "Configuration SSH invalide — restauration..."
        if [[ -f "${_HARDEN_BACKUP_DIR}/sshd_config.backup" ]]; then
            cp "${_HARDEN_BACKUP_DIR}/sshd_config.backup" "$sshd_config"
            systemctl reload sshd
        fi
        return 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Configuration Firewall
# ═══════════════════════════════════════════════════════════════════════════════

_harden_firewall() {
    _harden_step "Configuration Firewall"

    local ssh_port="${_HARDEN_SSH_PORT:-${SSH_NEW_PORT:-2222}}"
    local chain="PHALANX_IN"

    # Ports SSH à laisser ouverts : le nouveau ET tous ceux où sshd écoute déjà (configuration effective) — jamais de verrouillage par un port oublié
    local -a ports=("$ssh_port")
    local p
    while IFS= read -r p; do
        [[ -n "$p" && "$p" != "$ssh_port" ]] && ports+=("$p")
    done < <(phalanx_sshd_ports)

    if [[ "$_HARDEN_DRY_RUN" == "true" ]]; then
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Ordre : (1) chaîne ${chain} construite en entier, la politique restant ACCEPT ;"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST}         (2) chaîne branchée en tête de INPUT ; (3) politique INPUT DROP **en dernier**"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Autoriser: loopback, connexions établies (la session SSH en cours survit)"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Autoriser: SSH ports ${ports[*]}"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Protection: scans, ICMP limité, SSH anti-brute-force"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Non touché: règles existantes hors ${chain}, FORWARD, IPv6"
        return 0
    fi

    # (1) Construction complète de la chaîne dédiée — INPUT n'est pas encore modifié, rien ne se coupe
    iptables -N "$chain" 2>/dev/null || true
    iptables -F "$chain"

    iptables -A "$chain" -i lo -j ACCEPT
    iptables -A "$chain" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
    echo -e "   ${ICO_SUCCESS} Loopback et connexions établies autorisés (en premier)"

    iptables -A "$chain" -p tcp --tcp-flags ALL NONE -j DROP
    iptables -A "$chain" -p tcp --tcp-flags ALL ALL -j DROP
    iptables -A "$chain" -p tcp --tcp-flags SYN,RST SYN,RST -j DROP
    iptables -A "$chain" -p tcp --tcp-flags SYN,FIN SYN,FIN -j DROP
    echo -e "   ${ICO_SUCCESS} Protection anti-scan activée"

    iptables -A "$chain" -p icmp -m limit --limit 1/second --limit-burst 1 -j ACCEPT
    iptables -A "$chain" -p icmp -j DROP
    echo -e "   ${ICO_SUCCESS} ICMP limité"

    # SSH : adresse du client en cours d'abord, puis limitation des tentatives, puis autorisation — par port
    if [[ -n "${SSH_CLIENT:-}" ]]; then
        local client_ip="${SSH_CLIENT%% *}"
        for p in "${ports[@]}"; do
            iptables -A "$chain" -s "$client_ip" -p tcp --dport "$p" -j ACCEPT
        done
        echo -e "   ${ICO_SUCCESS} SSH autorisé pour l'adresse de la session en cours: ${client_ip}"
    fi
    for p in "${ports[@]}"; do
        # Limiteur qui SE LIBÈRE : le test (--rcheck) précède l'enregistrement, et l'enregistrement (--set) n'a lieu que sur une connexion ACCEPTÉE.
        # Un refus n'est donc jamais compté : un client qui réessaie est libéré dès que ses anciennes connexions sortent de la fenêtre (avec « --update »
        # chaque tentative refusée renouvelait le délai, et le banc du 2026-12-09 est resté dehors). 10 neuves par minute et par source (la limite du module « recent » est 20).
        iptables -A "$chain" -p tcp --dport "$p" -m conntrack --ctstate NEW -m recent --rcheck --seconds 60 --hitcount 10 --name SSH -j DROP
        iptables -A "$chain" -p tcp --dport "$p" -m conntrack --ctstate NEW -m recent --set --name SSH -j ACCEPT
    done
    echo -e "   ${ICO_SUCCESS} SSH autorisé sur le(s) port(s): ${ports[*]}"

    iptables -A "$chain" -m limit --limit 5/min -j LOG --log-prefix "PHALANX_DROP: " --log-level 4
    echo -e "   ${ICO_SUCCESS} Journalisation des refus"

    # (2) Branchement en tête de INPUT (idempotent : un seul saut)
    if ! iptables -C INPUT -j "$chain" 2>/dev/null; then
        iptables -I INPUT 1 -j "$chain"
    fi

    # (3) Politique DROP en dernier, et seulement si la règle « établies » est bien en place
    if iptables -C "$chain" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null; then
        iptables -P INPUT DROP
        echo -e "   ${ICO_SUCCESS} Politique INPUT DROP (appliquée en dernier)"
    else
        log_error "Règle « connexions établies » absente : politique DROP NON appliquée"
        return 1
    fi

    # La persistance sur disque n'a lieu qu'à la CONFIRMATION (phalanx harden --confirm) : un redémarrage ne fige pas une règle non confirmée
    log_success "Firewall configuré (non persisté tant que non confirmé)"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Installation Fail2Ban
# ═══════════════════════════════════════════════════════════════════════════════

_harden_fail2ban() {
    _harden_step "Installation Fail2Ban"
    
    local ssh_port="${_HARDEN_SSH_PORT:-${SSH_NEW_PORT:-2222}}"
    
    if [[ "$_HARDEN_DRY_RUN" == "true" ]]; then
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Installation: fail2ban"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Configuration: bantime=${F2B_BANTIME:-7200}"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Configuration: maxretry=${F2B_MAXRETRY:-3}"
        return 0
    fi
    
    # Installation
    if ! command -v fail2ban-client &>/dev/null; then
        log_info "Installation de Fail2Ban..."
        
        if command -v dnf &>/dev/null; then
            dnf install -y fail2ban fail2ban-systemd &>/dev/null
        elif command -v yum &>/dev/null; then
            yum install -y epel-release &>/dev/null || true
            yum install -y fail2ban &>/dev/null
        elif command -v apt &>/dev/null; then
            apt update -qq &>/dev/null
            apt install -y fail2ban &>/dev/null
        else
            log_warn "Gestionnaire de paquets non supporté"
            return 1
        fi
        
        echo -e "   ${ICO_SUCCESS} Fail2Ban installé"
    else
        echo -e "   ${ICO_SUCCESS} Fail2Ban déjà installé"
    fi
    
    # Configuration
    cat > /etc/fail2ban/jail.local << EOF
# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX Fail2Ban Configuration
# ═══════════════════════════════════════════════════════════════════════════════

[DEFAULT]
bantime = ${F2B_BANTIME:-7200}
findtime = ${F2B_FINDTIME:-600}
maxretry = ${F2B_MAXRETRY:-3}
backend = systemd
banaction = iptables-multiport

[sshd]
enabled = true
port = ${ssh_port}
filter = sshd
logpath = /var/log/auth.log
          /var/log/secure
bantime = ${F2B_BANTIME:-7200}
maxretry = ${F2B_MAXRETRY:-3}

[sshd-ddos]
enabled = true
port = ${ssh_port}
filter = sshd-ddos
logpath = /var/log/auth.log
          /var/log/secure
bantime = 14400
maxretry = 6
EOF
    
    echo -e "   ${ICO_SUCCESS} Configuration créée"
    
    # Crée le filtre DDoS s'il n'existe pas
    if [[ ! -f /etc/fail2ban/filter.d/sshd-ddos.conf ]]; then
        cat > /etc/fail2ban/filter.d/sshd-ddos.conf << 'EOF'
[Definition]
failregex = sshd(?:\[\d+\])?: Did not receive identification string from <HOST>
            sshd(?:\[\d+\])?: Connection closed by <HOST> \[preauth\]
ignoreregex =
EOF
    fi
    
    # Activation
    systemctl enable fail2ban &>/dev/null
    systemctl restart fail2ban &>/dev/null
    
    sleep 2
    if systemctl is-active --quiet fail2ban; then
        echo -e "   ${ICO_SUCCESS} Fail2Ban actif"
        
        # Affiche les jails
        local jails
        jails=$(fail2ban-client status 2>/dev/null | grep "Jail list:" | cut -d: -f2 | tr -d ' ')
        [[ -n "$jails" ]] && log_info "Jails actifs: ${jails}"
    else
        log_warn "Fail2Ban n'a pas démarré correctement"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Optimisation Sysctl
# ═══════════════════════════════════════════════════════════════════════════════

_harden_sysctl() {
    _harden_step "Optimisation Kernel (sysctl)"
    
    if [[ "$_HARDEN_DRY_RUN" == "true" ]]; then
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Protection: IP spoofing, ICMP redirect"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Optimisation: TCP, mémoire"
        echo -e "   ${PHALANX_AZURE}[DRY-RUN]${RST} Sécurité: ASLR, core dumps"
        return 0
    fi
    
    _harden_config_ensure "PHALANX Kernel Security Hardening" "/etc/sysctl.conf" << 'EOF'

# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX Kernel Security Hardening
# ═══════════════════════════════════════════════════════════════════════════════

# Sécurité réseau
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1

# Protection SYN flood
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_syn_backlog = 2048
net.ipv4.tcp_synack_retries = 3

# Optimisation TCP
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_keepalive_probes = 3
net.ipv4.tcp_keepalive_intvl = 90
net.ipv4.tcp_fin_timeout = 30

# Sécurité mémoire
kernel.randomize_va_space = 2
kernel.dmesg_restrict = 1
fs.protected_symlinks = 1
fs.protected_hardlinks = 1

# Core dumps désactivés
kernel.core_pattern = |/bin/false
fs.suid_dumpable = 0

# IPv6 désactivé
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
EOF
    
    # Application
    sysctl -p /etc/sysctl.conf &>/dev/null || true
    echo -e "   ${ICO_SUCCESS} Paramètres appliqués"
    
    # Limites utilisateur (idempotent via marqueur statique)
    _harden_config_ensure "PHALANX Security Limits" "/etc/security/limits.conf" << 'EOF'

# PHALANX Security Limits
* soft nofile 65536
* hard nofile 65536
* soft core 0
* hard core 0
EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Résumé final
# ═══════════════════════════════════════════════════════════════════════════════

_harden_summary() {
    local ssh_port="${_HARDEN_SSH_PORT:-${SSH_NEW_PORT:-2222}}"
    
    echo ""
    phalanx_separator "═"
    
    if [[ "$_HARDEN_DRY_RUN" == "true" ]]; then
        echo -e "${PHALANX_AZURE}${STY_BOLD}${ICO_INFO} MODE PRÉVISUALISATION${RST}"
        echo -e "${PHALANX_SLATE}Aucune modification n'a été effectuée.${RST}"
        echo -e "${PHALANX_SLATE}Relancez sans --dry-run pour appliquer.${RST}"
    else
        echo -e "${PHALANX_EMERALD}${STY_BOLD}${ICO_SHIELD} DURCISSEMENT TERMINÉ${RST}"
        echo ""
        echo -e "${STY_BOLD}Résumé des modifications:${RST}"
        echo -e "   ${PHALANX_GOLD}•${RST} Port SSH: ${STY_BOLD}${ssh_port}${RST}"
        echo -e "   ${PHALANX_GOLD}•${RST} Firewall: ${STY_BOLD}Actif${RST}"
        echo -e "   ${PHALANX_GOLD}•${RST} Fail2Ban: ${STY_BOLD}Actif${RST}"
        echo -e "   ${PHALANX_GOLD}•${RST} Sysctl: ${STY_BOLD}Optimisé${RST}"
        echo ""
        echo -e "${PHALANX_CRIMSON}${STY_BOLD}⚠️  ACTIONS REQUISES:${RST}"
        local _n=1
        echo -e "   ${_n}. Testez une nouvelle connexion SSH:"
        echo -e "      ${PHALANX_AZURE}ssh -p ${ssh_port} user@host${RST}"
        echo ""
        if [[ "${_HARDEN_TARGET:-ec2}" == "ec2" ]]; then
            _n=$(( _n + 1 ))
            echo -e "   ${_n}. Mettez à jour le Security Group AWS:"
            echo -e "      ${PHALANX_AZURE}Port: ${ssh_port}/tcp${RST}"
            echo ""
        fi
        _n=$(( _n + 1 ))
        echo -e "   ${_n}. Sauvegardez le script de restauration:"
        echo -e "      ${PHALANX_AZURE}${_HARDEN_BACKUP_DIR}/restore.sh${RST}"
    fi
    
    phalanx_separator "═"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Sortie JSON sur stdout (mode --output json)
# ═══════════════════════════════════════════════════════════════════════════════

_harden_print_json() {
    local timestamp dry_run="false" status="completed"
    timestamp=$(date -Iseconds)
    [[ "$_HARDEN_DRY_RUN" == "true" ]] && dry_run="true"
    [[ "$_HARDEN_INTERRUPTED" == "true" ]] && status="interrupted"

    printf '{
    "report": {
        "version": "%s",
        "timestamp": "%s",
        "type": "hardening_run",
        "status": "%s",
        "signal": "%s"
    },
    "config": {
        "dry_run": %s,
        "target": "%s",
        "ssh_port": "%s",
        "backup_dir": "%s"
    },
    "modules": {
        "ssh": "%s",
        "firewall": "%s",
        "fail2ban": "%s",
        "sysctl": "%s"
    }
}
' \
        "${PHALANX_VERSION:-unknown}" \
        "${timestamp}" \
        "${status}" \
        "${_HARDEN_INTERRUPTED_SIGNAL:-}" \
        "${dry_run}" \
        "${_HARDEN_TARGET:-ec2}" \
        "${_HARDEN_SSH_PORT:-2222}" \
        "${_HARDEN_BACKUP_DIR:-}" \
        "${_HARDEN_MODULE_STATUS[ssh]:-skipped}" \
        "${_HARDEN_MODULE_STATUS[firewall]:-skipped}" \
        "${_HARDEN_MODULE_STATUS[fail2ban]:-skipped}" \
        "${_HARDEN_MODULE_STATUS[sysctl]:-skipped}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Rollback sur interruption signal
# ═══════════════════════════════════════════════════════════════════════════════

_harden_cleanup() {
    local sig="${1:-INT}"
    _HARDEN_INTERRUPTED=true
    _HARDEN_INTERRUPTED_SIGNAL="SIG${sig}"

    # Rollback fichier par fichier depuis les backups
    # No-op si backup absent (interruption pré-mutations) ou dry-run
    if [[ -d "${_HARDEN_BACKUP_DIR:-}" && "$_HARDEN_DRY_RUN" != "true" ]]; then
        local pairs=(
            "sshd_config.backup:/etc/ssh/sshd_config"
            "sysctl.conf.backup:/etc/sysctl.conf"
            "limits.conf.backup:/etc/security/limits.conf"
        )
        local pair bfile orig
        for pair in "${pairs[@]}"; do
            bfile="${_HARDEN_BACKUP_DIR}/${pair%%:*}"
            orig="${pair##*:}"
            if [[ -f "$bfile" ]]; then
                cp "$bfile" "$orig" 2>/dev/null || true
            fi
        done
        phalanx_sshd_socket_dropin_remove
        if [[ -f "${_HARDEN_BACKUP_DIR}/sshd_config.backup" ]]; then
            systemctl reload sshd 2>/dev/null || true
        fi
        if [[ -f "${_HARDEN_BACKUP_DIR}/sysctl.conf.backup" ]]; then
            sysctl -p /etc/sysctl.conf 2>/dev/null || true
        fi
        if [[ -f "${_HARDEN_BACKUP_DIR}/restore.sh" ]]; then
            bash "${_HARDEN_BACKUP_DIR}/restore.sh" --firewall-only >/dev/null 2>&1 || true
        fi
    fi

    # Restaure stdout si mode json (fd 3 ouvert depuis l'inhibition)
    if [[ "$_HARDEN_OUTPUT" == "json" ]]; then
        exec 1>&3 3>&- 2>/dev/null || true
    fi

    # Sortie finale : JSON d'interruption ou message stderr
    if [[ "$_HARDEN_OUTPUT" == "json" ]]; then
        _harden_print_json
    else
        echo -e "\n${PHALANX_CRIMSON}⚡ Interruption (${_HARDEN_INTERRUPTED_SIGNAL}) — rollback effectué${RST}" >&2
    fi

    trap - SIGINT SIGTERM
    exit 130
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonction principale
# ═══════════════════════════════════════════════════════════════════════════════

phalanx_cmd_harden() {
    local skip_ssh=false
    local skip_firewall=false
    local skip_fail2ban=false
    local skip_sysctl=false
    local force=false
    local restore=false
    local confirm=false
    local confirm_timeout=180
    local output="text"
    
    # ── Parse des arguments ────────────────────────────────────────────────────
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                _harden_help
                return 0
                ;;
            -o|--output)
                output="$2"
                shift 2
                ;;
            -t|--target)
                case "$2" in
                    ec2|linux) _HARDEN_TARGET="$2" ;;
                    *) log_error "Cible invalide: '${2}' (valeurs acceptées: ec2, linux)"; return 1 ;;
                esac
                shift 2
                ;;
            --ssh-port)
                _HARDEN_SSH_PORT="$2"
                shift 2
                ;;
            --skip-ssh)
                skip_ssh=true
                shift
                ;;
            --skip-firewall)
                skip_firewall=true
                shift
                ;;
            --skip-fail2ban)
                skip_fail2ban=true
                shift
                ;;
            --skip-sysctl)
                skip_sysctl=true
                shift
                ;;
            --dry-run)
                _HARDEN_DRY_RUN=true
                shift
                ;;
            --force)
                force=true
                shift
                ;;
            --restore)
                restore=true
                shift
                ;;
            --confirm)
                confirm=true
                shift
                ;;
            --confirm-timeout)
                if [[ ! "${2:-}" =~ ^[0-9]+$ ]]; then log_error "--confirm-timeout attend un nombre de secondes"; return 2; fi
                confirm_timeout="$2"
                shift 2
                ;;
            *)
                log_error "Option inconnue: $1"
                _harden_help
                return 1
                ;;
        esac
    done
    
    # ── Validation --output ────────────────────────────────────────────────────
    case "$output" in
        text|json) ;;
        *) log_error "Format invalide: '${output}' (valeurs acceptées: text, json)"; return 1 ;;
    esac
    _HARDEN_OUTPUT="$output"

    # Mode json (agent, tube) : le prompt interactif est impossible, donc toute MODIFICATION exige un --force EXPLICITE (jamais implicite)
    if [[ "$_HARDEN_OUTPUT" == "json" && "$force" != "true" && "$_HARDEN_DRY_RUN" != "true" && "$restore" != "true" && "$confirm" != "true" ]]; then
        log_error "--output json sans --dry-run exige --force explicite (aucune application sans consentement nommé)"
        return 2
    fi

    # ── Mode restauration (avant inhibition stdout) ────────────────────────────
    if [[ "$restore" == "true" ]]; then
        phalanx_header
        phalanx_section "Restauration"
        local latest_backup
        latest_backup=$(ls -td "${PHALANX_BACKUP_DIR}"/harden-* 2>/dev/null | head -1)
        if [[ -z "$latest_backup" || ! -f "${latest_backup}/restore.sh" ]]; then
            log_error "Aucune sauvegarde trouvée"
            return 1
        fi
        log_info "Restauration depuis: ${latest_backup}"
        bash "${latest_backup}/restore.sh"
        return $?
    fi

    # ── Confirmation depuis une NOUVELLE session : désarme le retour arrière et persiste le pare-feu ──
    if [[ "$confirm" == "true" ]]; then
        if [[ $EUID -ne 0 ]]; then log_error "Ce script nécessite les droits root"; return 1; fi
        if ! phalanx_watchdog_disarm; then
            log_info "Aucun retour arrière armé : rien à confirmer"
            return 0
        fi
        # Persistance : seulement si un dossier standard existe ; on ne PRÉTEND jamais avoir persisté ce qui ne l'a pas été
        local persisted="non"
        if command -v iptables-save &>/dev/null; then
            if [[ -d /etc/sysconfig ]]; then iptables-save > /etc/sysconfig/iptables && persisted="oui (/etc/sysconfig/iptables)"
            elif [[ -d /etc/iptables ]]; then iptables-save > /etc/iptables/rules.v4 && persisted="oui (/etc/iptables/rules.v4)"; fi
        fi
        log_success "Durcissement CONFIRMÉ : retour arrière désarmé"
        if [[ "$persisted" == "non" ]]; then
            log_warn "Pare-feu NON persisté : ni /etc/sysconfig ni /etc/iptables n'existe ; après un redémarrage les règles disparaissent (installez iptables-persistent ou équivalent)"
        else
            log_info "Pare-feu persisté : ${persisted}"
        fi
        return 0
    fi

    # ── Vérification root (avant inhibition stdout) ────────────────────────────
    if [[ $EUID -ne 0 && "$_HARDEN_DRY_RUN" != "true" ]]; then
        log_error "Ce script nécessite les droits root"
        log_info "Utilisez: sudo phalanx harden"
        return 1
    fi

    # ── Inhibition stdout en mode json ─────────────────────────────────────────
    if [[ "$_HARDEN_OUTPUT" == "json" ]]; then
        exec 3>&1 1>/dev/null
    fi

    # ── Affichage header ───────────────────────────────────────────────────────
    phalanx_header

    # ── Confirmation (force=true en mode json, donc ce bloc est skippé) ────────
    if [[ "$force" != "true" && "$_HARDEN_DRY_RUN" != "true" ]]; then
        echo ""
        echo -e "${PHALANX_BRONZE}${ICO_WARNING} ATTENTION${RST}"
        echo -e "Ce script va modifier la configuration système."
        echo ""
        echo -e "Modules actifs:"
        [[ "$skip_ssh" != "true" ]] && echo -e "   ${PHALANX_GOLD}•${RST} SSH (nouveau port: ${_HARDEN_SSH_PORT:-${SSH_NEW_PORT:-2222}})"
        [[ "$skip_firewall" != "true" ]] && echo -e "   ${PHALANX_GOLD}•${RST} Firewall"
        [[ "$skip_fail2ban" != "true" ]] && echo -e "   ${PHALANX_GOLD}•${RST} Fail2Ban"
        [[ "$skip_sysctl" != "true" ]] && echo -e "   ${PHALANX_GOLD}•${RST} Sysctl"
        echo ""
        read -rp "Continuer ? (y/N) " confirm
        if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
            log_info "Opération annulée"
            return 0
        fi
    fi
    
    # ── Calcul du nombre d'étapes ──────────────────────────────────────────────
    _HARDEN_STEPS_TOTAL=1  # Backup toujours
    [[ "$skip_ssh" != "true" ]] && _HARDEN_STEPS_TOTAL=$(( _HARDEN_STEPS_TOTAL + 1 ))
    [[ "$skip_firewall" != "true" ]] && _HARDEN_STEPS_TOTAL=$(( _HARDEN_STEPS_TOTAL + 1 ))
    [[ "$skip_fail2ban" != "true" ]] && _HARDEN_STEPS_TOTAL=$(( _HARDEN_STEPS_TOTAL + 1 ))
    [[ "$skip_sysctl" != "true" ]] && _HARDEN_STEPS_TOTAL=$(( _HARDEN_STEPS_TOTAL + 1 ))
    
    # ══════════════════════════════════════════════════════════════════════════
    # Exécution des modules
    # ══════════════════════════════════════════════════════════════════════════
    
    # ── Trap signaux : rollback sur interruption ───────────────────────────────
    trap '_harden_cleanup INT' SIGINT
    trap '_harden_cleanup TERM' SIGTERM

    _HARDEN_MODULE_STATUS=(["ssh"]="skipped" ["firewall"]="skipped" ["fail2ban"]="skipped" ["sysctl"]="skipped")

    _harden_backup

    if [[ "$skip_ssh" != "true" ]]; then
        if _harden_ssh; then _HARDEN_MODULE_STATUS["ssh"]="applied"
        else _HARDEN_MODULE_STATUS["ssh"]="failed"; fi
    fi
    if [[ "$skip_firewall" != "true" ]]; then
        if _harden_firewall; then _HARDEN_MODULE_STATUS["firewall"]="applied"
        else _HARDEN_MODULE_STATUS["firewall"]="failed"; fi
    fi
    if [[ "$skip_fail2ban" != "true" ]]; then
        if _harden_fail2ban; then _HARDEN_MODULE_STATUS["fail2ban"]="applied"
        else _HARDEN_MODULE_STATUS["fail2ban"]="failed"; fi
    fi
    if [[ "$skip_sysctl" != "true" ]]; then
        if _harden_sysctl; then _HARDEN_MODULE_STATUS["sysctl"]="applied"
        else _HARDEN_MODULE_STATUS["sysctl"]="failed"; fi
    fi

    # ── Délai de garde : sans confirmation depuis une NOUVELLE session, retour arrière automatique ──
    local failed=0 m
    for m in "${!_HARDEN_MODULE_STATUS[@]}"; do [[ "${_HARDEN_MODULE_STATUS[$m]}" == "failed" ]] && failed=1; done
    if [[ "$_HARDEN_DRY_RUN" != "true" && "$confirm_timeout" -gt 0 \
          && ( "${_HARDEN_MODULE_STATUS[ssh]}" == "applied" || "${_HARDEN_MODULE_STATUS[firewall]}" == "applied" ) ]]; then
        phalanx_watchdog_arm "$confirm_timeout" "${_HARDEN_BACKUP_DIR}/restore.sh"
        _HARDEN_WATCHDOG_ARMED=true
        echo -e "\n${PHALANX_BRONZE}${ICO_WARNING} Retour arrière AUTOMATIQUE dans ${confirm_timeout} s.${RST} Ouvrez une NOUVELLE session SSH puis lancez : ${PHALANX_GOLD}sudo phalanx harden --confirm${RST}" >&2
    fi

    # ── Sortie nominale : libère le trap avant toute émission de sortie ────────
    trap - SIGINT SIGTERM

    if [[ "$_HARDEN_OUTPUT" == "json" ]]; then
        exec 1>&3 3>&-
        _harden_print_json
    else
        _harden_summary
    fi

    return "$failed"
}

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: harden.sh
# ═══════════════════════════════════════════════════════════════════════════════
