#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🔌 PHALANX Command :: connect.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Connexion SSH avec autorisation automatique du Security Group
# Usage: phalanx connect [options]
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail
IFS=$'\n\t'

# ── Guard : évite l'exécution directe ──────────────────────────────────────────
if [[ -z "${PHALANX_ROOT:-}" ]]; then
    echo "Ce script doit être exécuté via 'phalanx connect'" >&2
    exit 1
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Variables locales
# ═══════════════════════════════════════════════════════════════════════════════

declare -g _CONNECT_CLEANUP_DONE=false
declare -g _CONNECT_SSH_OPTS=()

# ═══════════════════════════════════════════════════════════════════════════════
# Aide de la commande
# ═══════════════════════════════════════════════════════════════════════════════

_connect_help() {
    cat << EOF
${STY_BOLD}PHALANX CONNECT${RST} — Connexion SSH sécurisée

${STY_BOLD}USAGE${RST}
    phalanx connect [options]

${STY_BOLD}DESCRIPTION${RST}
    Établit une connexion SSH vers une instance EC2 avec autorisation
    automatique de votre IP publique dans le Security Group.
    
    À la déconnexion (exit ou Ctrl+D), l'IP est automatiquement révoquée.

${STY_BOLD}OPTIONS${RST}
    ${PHALANX_AZURE}-i, --instance ID${RST}     ID de l'instance EC2
    ${PHALANX_AZURE}-n, --name NAME${RST}       Nom de l'instance (tag Name)
    ${PHALANX_AZURE}-k, --key PATH${RST}        Chemin vers la clé SSH
    ${PHALANX_AZURE}-u, --user USER${RST}       Utilisateur SSH (défaut: ec2-user)
    ${PHALANX_AZURE}-p, --port PORT${RST}       Port SSH (défaut: 22)
    ${PHALANX_AZURE}-s, --sg ID${RST}           Security Group ID
    ${PHALANX_AZURE}--no-cleanup${RST}          Ne pas révoquer l'IP à la déconnexion
    ${PHALANX_AZURE}-h, --help${RST}            Affiche cette aide

${STY_BOLD}EXEMPLES${RST}
    ${PHALANX_SLATE}# Connexion avec configuration par défaut${RST}
    phalanx connect

    ${PHALANX_SLATE}# Connexion à une instance spécifique${RST}
    phalanx connect --instance i-0123456789abcdef0

    ${PHALANX_SLATE}# Connexion avec clé spécifique${RST}
    phalanx connect --key ~/.ssh/my-key.pem --user ubuntu

${STY_BOLD}WORKFLOW${RST}
    1. Détection de votre IP publique
    2. Résolution de l'instance cible
    3. Autorisation de l'IP dans le Security Group
    4. Connexion SSH
    5. Révocation automatique à la déconnexion

EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Cleanup automatique
# ═══════════════════════════════════════════════════════════════════════════════

_connect_cleanup() {
    [[ "$_CONNECT_CLEANUP_DONE" == "true" ]] && return 0
    _CONNECT_CLEANUP_DONE=true
    
    echo ""
    phalanx_section "Déconnexion"
    
    # Révoque l'IP du Security Group
    phalanx_aws_cleanup_ssh
    
    log_success "Session terminée"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonction principale
# ═══════════════════════════════════════════════════════════════════════════════

phalanx_cmd_connect() {
    local instance_id=""
    local instance_name=""
    local key_path=""
    local ssh_user=""
    local ssh_port=""
    local sg_id=""
    local no_cleanup=false
    
    # ── Parse des arguments ────────────────────────────────────────────────────
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                _connect_help
                return 0
                ;;
            -i|--instance)
                instance_id="$2"
                shift 2
                ;;
            -n|--name)
                instance_name="$2"
                shift 2
                ;;
            -k|--key)
                key_path="$2"
                shift 2
                ;;
            -u|--user)
                ssh_user="$2"
                shift 2
                ;;
            -p|--port)
                ssh_port="$2"
                shift 2
                ;;
            -s|--sg)
                sg_id="$2"
                shift 2
                ;;
            --no-cleanup)
                no_cleanup=true
                shift
                ;;
            *)
                log_error "Option inconnue: $1"
                _connect_help
                return 1
                ;;
        esac
    done
    
    # ── Override des variables de configuration ────────────────────────────────
    [[ -n "$instance_id" ]] && AWS_INSTANCE_ID="$instance_id"
    [[ -n "$instance_name" ]] && AWS_INSTANCE_NAME="$instance_name"
    [[ -n "$key_path" ]] && AWS_KEY_PATH="$key_path"
    [[ -n "$ssh_user" ]] && AWS_SSH_USER="$ssh_user"
    [[ -n "$ssh_port" ]] && AWS_SSH_PORT="$ssh_port"
    [[ -n "$sg_id" ]] && AWS_SG_ID="$sg_id"
    
    # ── Affichage header ───────────────────────────────────────────────────────
    phalanx_header
    
    # ══════════════════════════════════════════════════════════════════════════
    # ÉTAPE 1 : Vérification des prérequis
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Vérification des prérequis"
    
    # Vérifie les commandes requises
    local missing_cmds=()
    for cmd in aws curl ssh; do
        if ! command -v "$cmd" &>/dev/null; then
            missing_cmds+=("$cmd")
        fi
    done
    
    if [[ ${#missing_cmds[@]} -gt 0 ]]; then
        log_error "Commandes manquantes: ${missing_cmds[*]}"
        return 1
    fi
    log_success "Dépendances OK"
    
    # Vérifie AWS CLI
    if ! phalanx_aws_check; then
        return 1
    fi
    
    # Vérifie la clé SSH
    if [[ -z "${AWS_KEY_PATH:-}" ]]; then
        log_error "Clé SSH non configurée (AWS_KEY_PATH)"
        log_info "Configurez: phalanx config --edit"
        return 1
    fi
    
    if ! phalanx_validate_ssh_key "$AWS_KEY_PATH"; then
        log_warn "Correction des permissions..."
        phalanx_fix_ssh_key_permissions "$AWS_KEY_PATH" || return 1
    fi
    log_success "Clé SSH: ${AWS_KEY_PATH}"
    
    # ══════════════════════════════════════════════════════════════════════════
    # ÉTAPE 2 : Détection de l'IP publique
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Détection IP publique"
    
    local my_ip my_cidr
    my_ip=$(phalanx_get_public_ip) || {
        log_error "Impossible de détecter l'IP publique"
        return 1
    }
    my_cidr="${my_ip}/32"
    log_success "IP détectée: ${my_cidr}"
    
    # ══════════════════════════════════════════════════════════════════════════
    # ÉTAPE 3 : Résolution de l'instance cible
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Instance cible"
    
    local target_instance
    target_instance=$(phalanx_ec2_resolve_instance) || {
        log_error "Aucune instance trouvée"
        log_info "Spécifiez --instance ID ou --name NAME"
        return 1
    }
    log_success "Instance: ${target_instance}"
    
    # Récupère l'IP de l'instance
    local instance_ip
    instance_ip=$(phalanx_ec2_get_public_ip "$target_instance") || {
        log_error "Impossible de récupérer l'IP de l'instance"
        return 1
    }
    log_kv "IP publique" "$instance_ip"
    
    # ══════════════════════════════════════════════════════════════════════════
    # ÉTAPE 4 : Security Group
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Security Group"
    
    local target_sg
    if [[ -n "${AWS_SG_ID:-}" ]]; then
        target_sg="$AWS_SG_ID"
    else
        target_sg=$(phalanx_ec2_get_security_groups "$target_instance" | awk '{print $1}')
    fi
    
    if [[ -z "$target_sg" ]]; then
        log_error "Aucun Security Group trouvé"
        return 1
    fi
    log_success "Security Group: ${target_sg}"
    
    # Révoque l'ancienne IP si présente
    local last_cidr
    last_cidr=$(phalanx_state_get "last_authorized_cidr" "")
    if [[ -n "$last_cidr" && "$last_cidr" != "$my_cidr" ]]; then
        log_info "Révocation de l'ancienne IP: ${last_cidr}"
        phalanx_sg_revoke_ssh "$target_sg" "$last_cidr" "${AWS_SSH_PORT:-22}" || true
    fi
    
    # Autorise la nouvelle IP
    phalanx_sg_authorize_ssh "$target_sg" "$my_cidr" "${AWS_SSH_PORT:-22}" || {
        log_error "Échec de l'autorisation SSH"
        return 1
    }
    
    # Sauvegarde l'état pour le cleanup
    phalanx_state_set "last_authorized_cidr" "$my_cidr"
    phalanx_state_set "last_sg_id" "$target_sg"
    phalanx_state_set "last_ssh_port" "${AWS_SSH_PORT:-22}"
    phalanx_state_set "last_instance_id" "$target_instance"
    
    # ══════════════════════════════════════════════════════════════════════════
    # ÉTAPE 5 : Connexion SSH
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Connexion SSH"
    
    local ssh_target="${AWS_SSH_USER:-ec2-user}@${instance_ip}"
    log_info "Connexion à ${ssh_target}..."
    
    # Configure le trap pour le cleanup automatique
    if [[ "$no_cleanup" == "false" ]]; then
        trap '_connect_cleanup' EXIT INT TERM
    fi
    
    # Options SSH
    _CONNECT_SSH_OPTS=(
        -i "$AWS_KEY_PATH"
        -p "${AWS_SSH_PORT:-22}"
        -o "StrictHostKeyChecking=no"
        -o "UserKnownHostsFile=/dev/null"
        -o "ServerAliveInterval=60"
        -o "ServerAliveCountMax=3"
        -o "LogLevel=ERROR"
    )
    
    echo ""
    phalanx_separator "═"
    echo -e "${PHALANX_GOLD}${ICO_PLUG} Connexion établie — ${STY_BOLD}${ssh_target}${RST}"
    echo -e "${PHALANX_SLATE}   Tapez 'exit' ou Ctrl+D pour déconnecter${RST}"
    phalanx_separator "═"
    echo ""
    
    # Connexion SSH interactive
    ssh "${_CONNECT_SSH_OPTS[@]}" "$ssh_target"
    local ssh_exit_code=$?
    
    # Le trap s'occupe du cleanup
    
    return $ssh_exit_code
}

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: connect.sh
# ═══════════════════════════════════════════════════════════════════════════════
