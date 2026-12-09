#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🔍 PHALANX Command :: discover.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Découverte système et analyse de sécurité
# Usage: phalanx discover [options]
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail
IFS=$'\n\t'

# ── Guard : évite l'exécution directe ──────────────────────────────────────────
if [[ -z "${PHALANX_ROOT:-}" ]]; then
    echo "Ce script doit être exécuté via 'phalanx discover'" >&2
    exit 1
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Variables locales
# ═══════════════════════════════════════════════════════════════════════════════

declare -g _DISCOVER_SCORE=0
declare -g _DISCOVER_MAX_SCORE=100
declare -ga _DISCOVER_ISSUES=()
declare -ga _DISCOVER_RECOMMENDATIONS=()
declare -g _DISCOVER_TARGET="ec2"
declare -g _DISCOVER_OUTPUT="text"

# ═══════════════════════════════════════════════════════════════════════════════
# Aide de la commande
# ═══════════════════════════════════════════════════════════════════════════════

_discover_help() {
    cat << EOF
${STY_BOLD}PHALANX DISCOVER${RST} — Découverte et analyse de sécurité

${STY_BOLD}USAGE${RST}
    phalanx discover [options]

${STY_BOLD}DESCRIPTION${RST}
    Analyse le système local ou distant pour évaluer la posture de sécurité.
    
    Génère un rapport détaillé avec score de sécurité et recommandations.

${STY_BOLD}OPTIONS${RST}
    ${PHALANX_AZURE}--local${RST}              Analyse le système local (défaut)
    ${PHALANX_AZURE}--remote${RST}             Analyse une instance EC2 distante
    ${PHALANX_AZURE}-i, --instance ID${RST}    ID de l'instance à analyser
    ${PHALANX_AZURE}-t, --target ec2|linux${RST} Cible (défaut: ec2; linux ignore AWS/IMDS)
    ${PHALANX_AZURE}-o, --output text|json${RST} Format de sortie (défaut: text; json inhibe stdout)
    ${PHALANX_AZURE}--report PATH${RST}        Génère un rapport JSON
    ${PHALANX_AZURE}--quick${RST}              Analyse rapide (moins détaillée)
    ${PHALANX_AZURE}--verbose${RST}            Affiche tous les détails
    ${PHALANX_AZURE}-h, --help${RST}           Affiche cette aide

${STY_BOLD}EXEMPLES${RST}
    ${PHALANX_SLATE}# Analyse du système local${RST}
    phalanx discover

    ${PHALANX_SLATE}# Analyse avec rapport JSON${RST}
    phalanx discover --report /tmp/security-report.json

    ${PHALANX_SLATE}# Analyse d'une instance distante${RST}
    phalanx discover --remote --instance i-xxxxx

    ${PHALANX_SLATE}# Sortie JSON structurée${RST}
    phalanx discover --output json

${STY_BOLD}SCORE DE SÉCURITÉ${RST}
    90-100  ${PHALANX_EMERALD}Excellent${RST}
    70-89   ${PHALANX_GOLD}Bon${RST}
    50-69   ${PHALANX_BRONZE}Moyen${RST}
    30-49   ${PHALANX_BRONZE}Faible${RST}
    0-29    ${PHALANX_CRIMSON}Critique${RST}

EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions d'analyse
# ═══════════════════════════════════════════════════════════════════════════════

# Ajoute des points au score
_discover_add_score() {
    local points="$1"
    (( _DISCOVER_SCORE += points ))
}

# Ajoute un problème
_discover_add_issue() {
    _DISCOVER_ISSUES+=("$1")
}

# Ajoute une recommandation
_discover_add_recommendation() {
    _DISCOVER_RECOMMENDATIONS+=("$1")
}

# ═══════════════════════════════════════════════════════════════════════════════
# Détection de l'environnement
# ═══════════════════════════════════════════════════════════════════════════════

_discover_environment() {
    phalanx_section "Environnement"
    
    local aws_score=0
    local is_ec2=false
    
    # Détection IMDS
    local instance_id=""
    instance_id=$(phalanx_imds_query "/latest/meta-data/instance-id" 2>/dev/null)
    if [[ -n "$instance_id" && "$instance_id" =~ ^i- ]]; then
        is_ec2=true
        ((aws_score += 30))
        log_success "Instance EC2 détectée: ${instance_id}"
    fi
    
    # Détection DMI
    if [[ -f /sys/class/dmi/id/sys_vendor ]]; then
        local vendor
        vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo "")
        if [[ "$vendor" == "Amazon EC2" ]]; then
            is_ec2=true
            ((aws_score += 20))
            log_success "Vendor: Amazon EC2"
        else
            log_kv "Vendor" "${vendor:-Unknown}"
        fi
    fi
    
    # Détection Cloud-init
    if [[ -d /var/lib/cloud ]] || [[ -f /var/log/cloud-init.log ]]; then
        ((aws_score += 10))
        log_success "Cloud-init détecté"
    fi
    
    # Détection hostname AWS
    local hostname
    hostname=$(hostname 2>/dev/null || echo "")
    if [[ "$hostname" =~ ^(ip-|ec2-) ]]; then
        ((aws_score += 10))
    fi
    log_kv "Hostname" "$hostname"
    
    # Résultat
    if [[ "$is_ec2" == "true" ]]; then
        echo -e "${PHALANX_SLATE}│${RST}"
        log_success "Environnement AWS EC2 confirmé (score: ${aws_score}/70)"
        export PHALANX_IS_EC2=true
    else
        log_info "Environnement non-EC2 ou IMDS désactivé"
        export PHALANX_IS_EC2=false
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Informations système
# ═══════════════════════════════════════════════════════════════════════════════

_discover_system_info() {
    phalanx_section "Système"
    
    # OS
    local os_name os_version
    if [[ -f /etc/os-release ]]; then
        os_name=$(grep '^NAME=' /etc/os-release 2>/dev/null | cut -d'"' -f2 || echo "Linux")
        os_version=$(grep '^VERSION=' /etc/os-release 2>/dev/null | cut -d'"' -f2 || echo "")
    else
        os_name="Linux"
        os_version=$(uname -r)
    fi
    log_kv "OS" "${os_name} ${os_version}"
    
    # Kernel
    log_kv "Kernel" "$(uname -r)"
    
    # Architecture
    log_kv "Architecture" "$(uname -m)"
    
    # Gestionnaire de paquets
    local pkg_manager="unknown"
    if command -v dnf &>/dev/null; then
        pkg_manager="dnf"
    elif command -v yum &>/dev/null; then
        pkg_manager="yum"
    elif command -v apt &>/dev/null; then
        pkg_manager="apt"
    fi
    log_kv "Package Manager" "$pkg_manager"
    
    # Ressources
    echo -e "${PHALANX_SLATE}│${RST}"
    log_kv "CPU Cores" "$(nproc 2>/dev/null || echo 'N/A')"
    log_kv "Memory" "$(free -h 2>/dev/null | awk '/^Mem:/ {print $2}' || echo 'N/A')"
    log_kv "Disk Usage" "$(df -h / 2>/dev/null | awk 'NR==2 {print $5}' || echo 'N/A')"
    log_kv "Uptime" "$(uptime -p 2>/dev/null || echo 'N/A')"
    
    # Export pour les autres fonctions
    export PHALANX_PKG_MANAGER="$pkg_manager"
    export PHALANX_OS_NAME="$os_name"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Informations réseau
# ═══════════════════════════════════════════════════════════════════════════════

_discover_network() {
    phalanx_section "Réseau"
    
    # IP locale
    local local_ip
    local_ip=$(ip route get 1.1.1.1 2>/dev/null | awk '{print $7}' | head -1 || hostname -I 2>/dev/null | awk '{print $1}' || echo "N/A")
    log_kv "IP Locale" "$local_ip"
    
    # IP publique
    local public_ip
    public_ip=$(phalanx_get_public_ip 2>/dev/null || echo "N/A")
    log_kv "IP Publique" "$public_ip"
    
    # Port SSH
    local ssh_port
    ssh_port=$(ss -tlnp 2>/dev/null | grep sshd | head -1 | grep -oP ':\K[0-9]+' || echo "22")
    log_kv "Port SSH" "$ssh_port"
    
    # Vérification du port SSH standard
    if [[ "$ssh_port" == "22" ]]; then
        _discover_add_issue "SSH utilise le port par défaut (22)"
        _discover_add_recommendation "Changer le port SSH vers un port non-standard"
    else
        _discover_add_score 15
        log_success "Port SSH personnalisé: ${ssh_port}"
    fi
    
    # Connexion SSH active
    if [[ -n "${SSH_CLIENT:-}" ]]; then
        local client_ip
        client_ip=$(echo "$SSH_CLIENT" | awk '{print $1}')
        log_kv "SSH Client" "$client_ip"
    fi
    
    export PHALANX_SSH_PORT="$ssh_port"
    export PHALANX_LOCAL_IP="$local_ip"
    export PHALANX_PUBLIC_IP="$public_ip"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Analyse SSH
# ═══════════════════════════════════════════════════════════════════════════════

_discover_ssh() {
    phalanx_section "Configuration SSH"
    
    local sshd_config="/etc/ssh/sshd_config"
    local ssh_score=0
    
    if [[ ! -f "$sshd_config" ]]; then
        log_warn "Configuration SSH introuvable"
        _discover_add_issue "Configuration SSH non trouvée"
        return
    fi
    
    # Vérifications de sécurité
    local checks=(
        "PasswordAuthentication no:Authentification par mot de passe désactivée:10"
        "PermitRootLogin no:Login root désactivé:10"
        "X11Forwarding no:X11 Forwarding désactivé:5"
        "PermitEmptyPasswords no:Mots de passe vides interdits:5"
        "MaxAuthTries:Limite de tentatives configurée:5"
    )
    
    for check in "${checks[@]}"; do
        local pattern="${check%%:*}"
        local rest="${check#*:}"
        local description="${rest%%:*}"
        local points="${rest##*:}"
        
        if grep -qE "^${pattern}" "$sshd_config" 2>/dev/null; then
            ((ssh_score += points))
            log_item "${ICO_SUCCESS} ${description}"
        else
            log_item "${ICO_WARNING} ${description}: ${PHALANX_BRONZE}non configuré${RST}"
            _discover_add_issue "SSH: ${description} non configuré"
        fi
    done
    
    _discover_add_score "$ssh_score"
    
    echo -e "${PHALANX_SLATE}│${RST}"
    log_kv "Score SSH" "${ssh_score}/35"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Analyse Firewall
# ═══════════════════════════════════════════════════════════════════════════════

_discover_firewall() {
    phalanx_section "Firewall"
    
    local firewall_active=false
    local firewall_type=""
    
    # Vérifie iptables
    if command -v iptables &>/dev/null; then
        local rules_count
        rules_count=$(iptables -L INPUT 2>/dev/null | wc -l | tr -d '[:space:]' || echo "0")
        rules_count="${rules_count//[^0-9]/}"
        [[ -z "$rules_count" ]] && rules_count=0

        if (( rules_count > 2 )); then
            firewall_active=true
            firewall_type="iptables"
            log_success "iptables actif (${rules_count} règles INPUT)"
            _discover_add_score 15
        fi
    fi
    
    # Vérifie firewalld
    if command -v firewall-cmd &>/dev/null; then
        if systemctl is-active --quiet firewalld 2>/dev/null; then
            firewall_active=true
            firewall_type="firewalld"
            log_success "firewalld actif"
            _discover_add_score 15
        fi
    fi
    
    # Vérifie UFW
    if command -v ufw &>/dev/null; then
        if ufw status 2>/dev/null | grep -q "Status: active"; then
            firewall_active=true
            firewall_type="ufw"
            log_success "UFW actif"
            _discover_add_score 15
        fi
    fi
    
    if [[ "$firewall_active" == "false" ]]; then
        log_error "Aucun firewall actif détecté"
        _discover_add_issue "Aucun firewall actif"
        _discover_add_recommendation "Configurer iptables, firewalld ou UFW"
    fi
    
    export PHALANX_FIREWALL_TYPE="$firewall_type"
    export PHALANX_FIREWALL_ACTIVE="$firewall_active"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Analyse Fail2Ban
# ═══════════════════════════════════════════════════════════════════════════════

_discover_fail2ban() {
    phalanx_section "Fail2Ban"
    
    if ! command -v fail2ban-client &>/dev/null; then
        log_warn "Fail2Ban non installé"
        _discover_add_issue "Fail2Ban non installé"
        _discover_add_recommendation "Installer et configurer Fail2Ban"
        return
    fi
    
    if systemctl is-active --quiet fail2ban 2>/dev/null; then
        log_success "Fail2Ban actif"
        _discover_add_score 15
        
        # Jails actifs
        local jails
        jails=$(fail2ban-client status 2>/dev/null | grep "Jail list:" | cut -d: -f2 | tr -d ' ' || echo "")
        if [[ -n "$jails" ]]; then
            log_kv "Jails actifs" "$jails"
        fi
        
        # Stats du jail SSH
        if fail2ban-client status sshd &>/dev/null; then
            local banned
            banned=$(fail2ban-client status sshd 2>/dev/null | grep "Currently banned:" | awk '{print $NF}' || echo "0")
            log_kv "IPs bannies (SSH)" "$banned"
        fi
    else
        log_warn "Fail2Ban installé mais inactif"
        _discover_add_issue "Fail2Ban inactif"
        _discover_add_recommendation "Activer Fail2Ban: systemctl enable --now fail2ban"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Analyse des mises à jour
# ═══════════════════════════════════════════════════════════════════════════════

_discover_updates() {
    phalanx_section "Mises à jour système"
    
    local updates_available=false
    local security_updates=0
    
    case "${PHALANX_PKG_MANAGER:-}" in
        apt)
            # Debian/Ubuntu
            if command -v apt &>/dev/null; then
                local updates
                updates=$(apt list --upgradable 2>/dev/null | grep -c "upgradable" || echo "0")
                updates="${updates//[^0-9]/}"
                [[ -z "$updates" ]] && updates=0
                if (( updates > 0 )); then
                    updates_available=true
                    log_warn "${updates} mise(s) à jour disponible(s)"
                else
                    log_success "Système à jour"
                    _discover_add_score 10
                fi
            fi
            ;;
        yum|dnf)
            # RHEL/CentOS
            local pkg_cmd="${PHALANX_PKG_MANAGER}"
            if $pkg_cmd check-update &>/dev/null; then
                log_success "Système à jour"
                _discover_add_score 10
            else
                updates_available=true
                log_warn "Mises à jour disponibles"
            fi
            ;;
        *)
            log_info "Vérification des mises à jour non supportée"
            ;;
    esac
    
    if [[ "$updates_available" == "true" ]]; then
        _discover_add_issue "Mises à jour système en attente"
        _discover_add_recommendation "Installer les mises à jour de sécurité"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Analyse des services
# ═══════════════════════════════════════════════════════════════════════════════

_discover_services() {
    phalanx_section "Services critiques"
    
    local services=(
        "sshd:SSH Server"
        "fail2ban:Fail2Ban"
        "iptables:Firewall iptables"
        "firewalld:Firewall firewalld"
        "chronyd:Synchronisation temps"
        "ntpd:Synchronisation temps (NTP)"
    )
    
    for svc in "${services[@]}"; do
        local name="${svc%%:*}"
        local desc="${svc##*:}"
        
        if systemctl is-active --quiet "$name" 2>/dev/null; then
            log_item "${ICO_SUCCESS} ${desc} (${name})"
        elif systemctl is-enabled --quiet "$name" 2>/dev/null; then
            log_item "${ICO_WARNING} ${desc} (${name}) — ${PHALANX_BRONZE}enabled mais inactif${RST}"
        fi
    done
}

# ═══════════════════════════════════════════════════════════════════════════════
# Génération du rapport
# ═══════════════════════════════════════════════════════════════════════════════

_discover_generate_report() {
    local report_file="$1"
    local timestamp
    timestamp=$(date -Iseconds)
    
    # Calcul du niveau
    local level="critical"
    if (( _DISCOVER_SCORE >= 30 )); then level="poor"; fi
    if (( _DISCOVER_SCORE >= 50 )); then level="average"; fi
    if (( _DISCOVER_SCORE >= 70 )); then level="good"; fi
    if (( _DISCOVER_SCORE >= 90 )); then level="excellent"; fi

    # Génère le JSON
    cat > "$report_file" << EOF
{
    "report": {
        "version": "${PHALANX_VERSION}",
        "timestamp": "${timestamp}",
        "type": "security_analysis"
    },
    "system": {
        "os": "${PHALANX_OS_NAME:-unknown}",
        "hostname": "$(hostname 2>/dev/null || echo 'unknown')",
        "is_ec2": ${PHALANX_IS_EC2:-false},
        "local_ip": "${PHALANX_LOCAL_IP:-unknown}",
        "public_ip": "${PHALANX_PUBLIC_IP:-unknown}",
        "ssh_port": "${PHALANX_SSH_PORT:-22}"
    },
    "security": {
        "score": ${_DISCOVER_SCORE},
        "max_score": ${_DISCOVER_MAX_SCORE},
        "percentage": $(( _DISCOVER_SCORE * 100 / _DISCOVER_MAX_SCORE )),
        "level": "${level}",
        "firewall_active": ${PHALANX_FIREWALL_ACTIVE:-false},
        "firewall_type": "${PHALANX_FIREWALL_TYPE:-none}"
    },
    "issues": [
$(printf '        "%s"' "${_DISCOVER_ISSUES[0]:-}"
for issue in "${_DISCOVER_ISSUES[@]:1}"; do
    printf ',\n        "%s"' "$issue"
done)
    ],
    "recommendations": [
$(printf '        "%s"' "${_DISCOVER_RECOMMENDATIONS[0]:-}"
for rec in "${_DISCOVER_RECOMMENDATIONS[@]:1}"; do
    printf ',\n        "%s"' "$rec"
done)
    ]
}
EOF
    
    log_success "Rapport généré: ${report_file}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Sortie JSON sur stdout (mode --output json)
# ═══════════════════════════════════════════════════════════════════════════════

_discover_print_json() {
    local timestamp
    timestamp=$(date -Iseconds)

    local level="critical"
    if (( _DISCOVER_SCORE >= 90 )); then level="excellent"
    elif (( _DISCOVER_SCORE >= 70 )); then level="good"
    elif (( _DISCOVER_SCORE >= 50 )); then level="average"
    elif (( _DISCOVER_SCORE >= 30 )); then level="poor"
    fi

    local issues_json="" recs_json="" first=true esc

    for issue in "${_DISCOVER_ISSUES[@]}"; do
        esc="${issue//\"/\\\"}"
        if [[ "$first" == "true" ]]; then
            issues_json="        \"${esc}\""
            first=false
        else
            issues_json+=$',\n        '"\"${esc}\""
        fi
    done

    first=true
    for rec in "${_DISCOVER_RECOMMENDATIONS[@]}"; do
        esc="${rec//\"/\\\"}"
        if [[ "$first" == "true" ]]; then
            recs_json="        \"${esc}\""
            first=false
        else
            recs_json+=$',\n        '"\"${esc}\""
        fi
    done

    printf '{
    "report": {
        "version": "%s",
        "timestamp": "%s",
        "type": "security_analysis"
    },
    "system": {
        "os": "%s",
        "hostname": "%s",
        "is_ec2": %s,
        "local_ip": "%s",
        "public_ip": "%s",
        "ssh_port": "%s"
    },
    "security": {
        "score": %s,
        "max_score": %s,
        "percentage": %s,
        "level": "%s",
        "firewall_active": %s,
        "firewall_type": "%s"
    },
    "issues": [
%s
    ],
    "recommendations": [
%s
    ]
}
' \
        "${PHALANX_VERSION:-unknown}" \
        "${timestamp}" \
        "${PHALANX_OS_NAME:-unknown}" \
        "$(hostname 2>/dev/null || echo 'unknown')" \
        "${PHALANX_IS_EC2:-false}" \
        "${PHALANX_LOCAL_IP:-unknown}" \
        "${PHALANX_PUBLIC_IP:-unknown}" \
        "${PHALANX_SSH_PORT:-22}" \
        "${_DISCOVER_SCORE}" \
        "${_DISCOVER_MAX_SCORE}" \
        "$(( _DISCOVER_SCORE * 100 / _DISCOVER_MAX_SCORE ))" \
        "${level}" \
        "${PHALANX_FIREWALL_ACTIVE:-false}" \
        "${PHALANX_FIREWALL_TYPE:-none}" \
        "${issues_json}" \
        "${recs_json}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Affichage du résumé
# ═══════════════════════════════════════════════════════════════════════════════

_discover_summary() {
    local percentage=$(( _DISCOVER_SCORE * 100 / _DISCOVER_MAX_SCORE ))
    
    # Couleur selon le score
    local score_color="${PHALANX_CRIMSON}"
    local level="CRITIQUE"
    if (( _DISCOVER_SCORE >= 90 )); then
        score_color="${PHALANX_EMERALD}"
        level="EXCELLENT"
    elif (( _DISCOVER_SCORE >= 70 )); then
        score_color="${PHALANX_GOLD}"
        level="BON"
    elif (( _DISCOVER_SCORE >= 50 )); then
        score_color="${PHALANX_BRONZE}"
        level="MOYEN"
    elif (( _DISCOVER_SCORE >= 30 )); then
        score_color="${PHALANX_BRONZE}"
        level="FAIBLE"
    fi
    
    echo ""
    phalanx_separator "═"
    echo -e "${STY_BOLD}${ICO_SHIELD} SCORE DE SÉCURITÉ${RST}"
    phalanx_separator "─"
    echo ""
    echo -e "   ${score_color}${STY_BOLD}${_DISCOVER_SCORE}/${_DISCOVER_MAX_SCORE}${RST} (${percentage}%)"
    echo -e "   Niveau: ${score_color}${STY_BOLD}${level}${RST}"
    echo ""
    
    # Problèmes
    if (( ${#_DISCOVER_ISSUES[@]} > 0 )); then
        echo -e "${STY_BOLD}${ICO_WARNING} Problèmes détectés (${#_DISCOVER_ISSUES[@]})${RST}"
        for issue in "${_DISCOVER_ISSUES[@]}"; do
            echo -e "   ${PHALANX_BRONZE}•${RST} ${issue}"
        done
        echo ""
    fi
    
    # Recommandations
    if (( ${#_DISCOVER_RECOMMENDATIONS[@]} > 0 )); then
        echo -e "${STY_BOLD}${ICO_INFO} Recommandations${RST}"
        for rec in "${_DISCOVER_RECOMMENDATIONS[@]}"; do
            echo -e "   ${PHALANX_AZURE}→${RST} ${rec}"
        done
        echo ""
    fi
    
    # Action suggérée
    if (( _DISCOVER_SCORE < 70 )); then
        phalanx_separator "─"
        echo -e "${STY_BOLD}${ICO_ROCKET} Action suggérée${RST}"
        echo -e "   Exécutez ${PHALANX_AZURE}phalanx harden${RST} pour améliorer la sécurité"
    fi
    
    phalanx_separator "═"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonction principale
# ═══════════════════════════════════════════════════════════════════════════════

phalanx_cmd_discover() {
    local mode="local"
    local instance_id=""
    local report_file=""
    local quick=false
    local verbose=false
    local target="ec2"
    local output="text"

    # Reset des variables globales
    _DISCOVER_SCORE=0
    _DISCOVER_ISSUES=()
    _DISCOVER_RECOMMENDATIONS=()
    _DISCOVER_OUTPUT="text"
    
    # ── Parse des arguments ────────────────────────────────────────────────────
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                _discover_help
                return 0
                ;;
            --local)
                mode="local"
                shift
                ;;
            --remote)
                mode="remote"
                shift
                ;;
            -i|--instance)
                instance_id="$2"
                mode="remote"
                shift 2
                ;;
            --report)
                report_file="$2"
                shift 2
                ;;
            --quick)
                quick=true
                shift
                ;;
            --verbose)
                verbose=true
                phalanx_set_log_level "DEBUG"
                shift
                ;;
            -o|--output)
                output="$2"
                shift 2
                ;;
            -t|--target)
                target="$2"
                shift 2
                ;;
            *)
                log_error "Option inconnue: $1"
                _discover_help
                return 1
                ;;
        esac
    done

    # ── Validation --target ────────────────────────────────────────────────────
    case "$target" in
        ec2|linux) ;;
        *) log_error "Cible invalide: '${target}' (valeurs acceptées: ec2, linux)"; return 1 ;;
    esac
    _DISCOVER_TARGET="$target"

    # ── Validation --output ────────────────────────────────────────────────────
    case "$output" in
        text|json) ;;
        *) log_error "Format invalide: '${output}' (valeurs acceptées: text, json)"; return 1 ;;
    esac
    _DISCOVER_OUTPUT="$output"

    # ── Guard --remote : erreur avant inhibition stdout ────────────────────────
    if [[ "$mode" == "remote" ]]; then
        if [[ "$target" == "linux" ]]; then
            log_error "--remote nécessite --target ec2"
            return 1
        fi
        log_error "Mode remote non encore implémenté"
        log_info "Utilisez --local ou exécutez sur l'instance cible"
        return 1
    fi

    # ── Inhibition stdout en mode json ─────────────────────────────────────────
    if [[ "$_DISCOVER_OUTPUT" == "json" ]]; then
        exec 3>&1 1>/dev/null
    fi

    # ── Affichage header ───────────────────────────────────────────────────────
    phalanx_header
    
    # ══════════════════════════════════════════════════════════════════════════
    # Exécution des analyses
    # ══════════════════════════════════════════════════════════════════════════
    
    if [[ "$target" == "linux" ]]; then
        phalanx_section "Environnement"
        log_info "Cible: Linux générique — blocs AWS/IMDS désactivés"
        export PHALANX_IS_EC2=false
    else
        _discover_environment
    fi
    _discover_system_info
    _discover_network
    
    if [[ "$quick" != "true" ]]; then
        _discover_ssh
        _discover_firewall
        _discover_fail2ban
        _discover_updates
        _discover_services
    fi
    
    # ══════════════════════════════════════════════════════════════════════════
    # Résumé et rapport
    # ══════════════════════════════════════════════════════════════════════════
    
    if [[ "$_DISCOVER_OUTPUT" == "json" ]]; then
        exec 1>&3 3>&-
        _discover_print_json
    else
        _discover_summary
    fi

    if [[ -n "$report_file" ]]; then
        _discover_generate_report "$report_file"
    fi

    # Code de retour basé sur le score
    if (( _DISCOVER_SCORE < 50 )); then
        return 1
    fi
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: discover.sh
# ═══════════════════════════════════════════════════════════════════════════════
