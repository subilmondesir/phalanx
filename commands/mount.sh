#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 📁 PHALANX Command :: mount.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Montage SSHFS d'un répertoire EC2 distant
# Usage: phalanx mount [options]
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail
IFS=$'\n\t'

# ── Guard : évite l'exécution directe ──────────────────────────────────────────
if [[ -z "${PHALANX_ROOT:-}" ]]; then
    echo "Ce script doit être exécuté via 'phalanx mount'" >&2
    exit 1
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Variables locales
# ═══════════════════════════════════════════════════════════════════════════════

declare -g _MOUNT_ACTIVE=false
declare -g _MOUNT_LOCAL_PATH=""

# ═══════════════════════════════════════════════════════════════════════════════
# Aide de la commande
# ═══════════════════════════════════════════════════════════════════════════════

_mount_help() {
    cat << EOF
${STY_BOLD}PHALANX MOUNT${RST} — Montage SSHFS vers EC2

${STY_BOLD}USAGE${RST}
    phalanx mount [options]
    phalanx mount --unmount

${STY_BOLD}DESCRIPTION${RST}
    Monte un répertoire distant d'une instance EC2 via SSHFS.
    
    Le montage autorise automatiquement l'IP dans le Security Group
    et maintient la connexion active avec surveillance.

${STY_BOLD}OPTIONS${RST}
    ${PHALANX_AZURE}-r, --remote DIR${RST}     Répertoire distant à monter
    ${PHALANX_AZURE}-l, --local DIR${RST}      Point de montage local
    ${PHALANX_AZURE}-i, --instance ID${RST}    ID de l'instance EC2
    ${PHALANX_AZURE}-k, --key PATH${RST}       Chemin vers la clé SSH
    ${PHALANX_AZURE}-u, --user USER${RST}      Utilisateur SSH
    ${PHALANX_AZURE}-p, --port PORT${RST}      Port SSH
    ${PHALANX_AZURE}--unmount${RST}            Démonte le répertoire
    ${PHALANX_AZURE}--status${RST}             Affiche le statut du montage
    ${PHALANX_AZURE}--reconnect${RST}          Active la reconnexion auto
    ${PHALANX_AZURE}-h, --help${RST}           Affiche cette aide

${STY_BOLD}EXEMPLES${RST}
    ${PHALANX_SLATE}# Montage avec configuration par défaut${RST}
    phalanx mount

    ${PHALANX_SLATE}# Montage d'un répertoire spécifique${RST}
    phalanx mount --remote /home/ec2-user/project --local ~/dev/project

    ${PHALANX_SLATE}# Démontage${RST}
    phalanx mount --unmount

    ${PHALANX_SLATE}# Statut${RST}
    phalanx mount --status

${STY_BOLD}PRÉREQUIS${RST}
    - sshfs installé (apt install sshfs / yum install fuse-sshfs)
    - fusermount disponible

EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions utilitaires
# ═══════════════════════════════════════════════════════════════════════════════

# Vérifie si un point est monté
_mount_is_mounted() {
    local mount_point="$1"
    mountpoint -q "$mount_point" 2>/dev/null
}

# Démonte un point de montage
_mount_unmount() {
    local mount_point="$1"
    
    if ! _mount_is_mounted "$mount_point"; then
        log_info "Pas de montage actif sur: ${mount_point}"
        return 0
    fi
    
    log_info "Démontage de: ${mount_point}"
    
    # Tentative de démontage normal
    if fusermount -u "$mount_point" 2>/dev/null; then
        log_success "Démontage réussi"
        return 0
    fi
    
    # Fallback umount
    if umount "$mount_point" 2>/dev/null; then
        log_success "Démontage réussi (umount)"
        return 0
    fi
    
    # Démontage forcé
    log_warn "Démontage forcé..."
    fusermount -uz "$mount_point" 2>/dev/null || umount -f "$mount_point" 2>/dev/null || {
        log_error "Impossible de démonter: ${mount_point}"
        return 1
    }
    
    log_success "Démontage forcé réussi"
    return 0
}

# Cleanup automatique
_mount_cleanup() {
    if [[ "$_MOUNT_ACTIVE" == "true" && -n "$_MOUNT_LOCAL_PATH" ]]; then
        echo ""
        phalanx_section "Nettoyage"
        _mount_unmount "$_MOUNT_LOCAL_PATH"
        phalanx_aws_cleanup_ssh
        _MOUNT_ACTIVE=false
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonction principale
# ═══════════════════════════════════════════════════════════════════════════════

phalanx_cmd_mount() {
    local remote_dir=""
    local local_mount=""
    local instance_id=""
    local key_path=""
    local ssh_user=""
    local ssh_port=""
    local do_unmount=false
    local do_status=false
    local reconnect=false
    
    # ── Parse des arguments ────────────────────────────────────────────────────
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                _mount_help
                return 0
                ;;
            -r|--remote)
                remote_dir="$2"
                shift 2
                ;;
            -l|--local)
                local_mount="$2"
                shift 2
                ;;
            -i|--instance)
                instance_id="$2"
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
            --unmount|-U)
                do_unmount=true
                shift
                ;;
            --status)
                do_status=true
                shift
                ;;
            --reconnect)
                reconnect=true
                shift
                ;;
            *)
                log_error "Option inconnue: $1"
                _mount_help
                return 1
                ;;
        esac
    done
    
    # ── Override des variables de configuration ────────────────────────────────
    [[ -n "$instance_id" ]] && AWS_INSTANCE_ID="$instance_id"
    [[ -n "$key_path" ]] && AWS_KEY_PATH="$key_path"
    [[ -n "$ssh_user" ]] && AWS_SSH_USER="$ssh_user"
    [[ -n "$ssh_port" ]] && AWS_SSH_PORT="$ssh_port"
    [[ -n "$remote_dir" ]] && REMOTE_DIR="$remote_dir"
    [[ -n "$local_mount" ]] && LOCAL_MOUNT="$local_mount"
    
    # Valeurs par défaut
    : "${REMOTE_DIR:=/home/${AWS_SSH_USER:-ec2-user}}"
    : "${LOCAL_MOUNT:=${HOME}/ec2-mount}"
    
    # Expand le tilde
    LOCAL_MOUNT="${LOCAL_MOUNT/#\~/$HOME}"
    
    # ── Affichage header ───────────────────────────────────────────────────────
    phalanx_header
    
    # ══════════════════════════════════════════════════════════════════════════
    # Mode: Status
    # ══════════════════════════════════════════════════════════════════════════
    if [[ "$do_status" == "true" ]]; then
        phalanx_section "Statut des montages SSHFS"
        
        # Cherche les montages SSHFS actifs
        local mounts
        mounts=$(mount | grep "fuse.sshfs" || echo "")
        
        if [[ -z "$mounts" ]]; then
            log_info "Aucun montage SSHFS actif"
        else
            echo "$mounts" | while read -r line; do
                local src dst
                src=$(echo "$line" | awk '{print $1}')
                dst=$(echo "$line" | awk '{print $3}')
                log_kv "$dst" "$src"
            done
        fi
        
        # Vérifie le montage configuré
        echo ""
        if _mount_is_mounted "$LOCAL_MOUNT"; then
            log_success "Point de montage actif: ${LOCAL_MOUNT}"
        else
            log_info "Point de montage configuré: ${LOCAL_MOUNT} (inactif)"
        fi
        
        return 0
    fi
    
    # ══════════════════════════════════════════════════════════════════════════
    # Mode: Unmount
    # ══════════════════════════════════════════════════════════════════════════
    if [[ "$do_unmount" == "true" ]]; then
        phalanx_section "Démontage SSHFS"
        
        _mount_unmount "$LOCAL_MOUNT"
        
        # Révoque l'IP si nécessaire
        local last_cidr
        last_cidr=$(phalanx_state_get "mount_authorized_cidr" "")
        if [[ -n "$last_cidr" ]]; then
            log_info "Révocation de l'IP: ${last_cidr}"
            phalanx_aws_cleanup_ssh || true
            phalanx_state_delete "mount_authorized_cidr"
        fi
        
        return 0
    fi
    
    # ══════════════════════════════════════════════════════════════════════════
    # Mode: Mount
    # ══════════════════════════════════════════════════════════════════════════
    
    phalanx_section "Vérification des prérequis"
    
    # Vérifie sshfs
    if ! command -v sshfs &>/dev/null; then
        log_error "sshfs non installé"
        log_info "Installation: sudo apt install sshfs (Debian/Ubuntu)"
        log_info "           ou sudo yum install fuse-sshfs (RHEL/CentOS)"
        return 1
    fi
    log_success "sshfs disponible"
    
    # Vérifie fusermount
    if ! command -v fusermount &>/dev/null; then
        log_error "fusermount non disponible"
        return 1
    fi
    log_success "fusermount disponible"
    
    # Vérifie AWS CLI
    if ! phalanx_aws_check; then
        return 1
    fi
    
    # Vérifie la clé SSH
    if [[ -z "${AWS_KEY_PATH:-}" ]]; then
        log_error "Clé SSH non configurée (AWS_KEY_PATH)"
        return 1
    fi
    
    if ! phalanx_validate_ssh_key "$AWS_KEY_PATH"; then
        phalanx_fix_ssh_key_permissions "$AWS_KEY_PATH" || return 1
    fi
    log_success "Clé SSH: ${AWS_KEY_PATH}"
    
    # ══════════════════════════════════════════════════════════════════════════
    # Résolution de l'instance
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Instance cible"
    
    local target_instance instance_ip
    target_instance=$(phalanx_ec2_resolve_instance) || {
        log_error "Aucune instance trouvée"
        return 1
    }
    log_success "Instance: ${target_instance}"
    
    instance_ip=$(phalanx_ec2_get_public_ip "$target_instance") || {
        log_error "Impossible de récupérer l'IP de l'instance"
        return 1
    }
    log_kv "IP publique" "$instance_ip"
    
    # ══════════════════════════════════════════════════════════════════════════
    # Autorisation Security Group
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Security Group"
    
    local my_ip my_cidr target_sg
    my_ip=$(phalanx_get_public_ip) || return 1
    my_cidr="${my_ip}/32"
    log_kv "Votre IP" "$my_cidr"
    
    target_sg=$(phalanx_sg_resolve) || {
        log_error "Aucun Security Group trouvé"
        return 1
    }
    
    phalanx_sg_authorize_ssh "$target_sg" "$my_cidr" "${AWS_SSH_PORT:-22}" || {
        log_error "Échec de l'autorisation SSH"
        return 1
    }
    
    # Sauvegarde pour le cleanup
    phalanx_state_set "mount_authorized_cidr" "$my_cidr"
    phalanx_state_set "last_authorized_cidr" "$my_cidr"
    phalanx_state_set "last_sg_id" "$target_sg"
    phalanx_state_set "last_ssh_port" "${AWS_SSH_PORT:-22}"
    
    # ══════════════════════════════════════════════════════════════════════════
    # Test de connectivité
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Test de connectivité"
    
    log_info "Test SSH vers ${instance_ip}..."
    
    local ssh_opts=(
        -i "$AWS_KEY_PATH"
        -p "${AWS_SSH_PORT:-22}"
        -o "ConnectTimeout=10"
        -o "StrictHostKeyChecking=no"
        -o "UserKnownHostsFile=/dev/null"
        -o "LogLevel=quiet"
    )
    
    if timeout 15 ssh "${ssh_opts[@]}" "${AWS_SSH_USER:-ec2-user}@${instance_ip}" "echo OK" &>/dev/null; then
        log_success "Connexion SSH OK"
    else
        log_error "Échec de la connexion SSH"
        log_info "Vérifiez: clé SSH, utilisateur, instance démarrée"
        return 1
    fi
    
    # ══════════════════════════════════════════════════════════════════════════
    # Préparation du point de montage
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Point de montage"
    
    # Crée le répertoire local si nécessaire
    if [[ ! -d "$LOCAL_MOUNT" ]]; then
        log_info "Création du répertoire: ${LOCAL_MOUNT}"
        if ! mkdir -p "$LOCAL_MOUNT" 2>/dev/null; then
            log_error "Impossible de créer: ${LOCAL_MOUNT}"
            return 1
        fi
    fi
    
    # Vérifie si déjà monté
    if _mount_is_mounted "$LOCAL_MOUNT"; then
        log_warn "Point déjà monté, démontage..."
        _mount_unmount "$LOCAL_MOUNT" || return 1
        sleep 1
    fi
    
    log_kv "Distant" "${AWS_SSH_USER:-ec2-user}@${instance_ip}:${REMOTE_DIR}"
    log_kv "Local" "$LOCAL_MOUNT"
    
    # ══════════════════════════════════════════════════════════════════════════
    # Montage SSHFS
    # ══════════════════════════════════════════════════════════════════════════
    phalanx_section "Montage SSHFS"
    
    local sshfs_opts=(
        -o "reconnect"
        -o "ServerAliveInterval=15"
        -o "ServerAliveCountMax=3"
        -o "ConnectTimeout=10"
        -o "idmap=user"
        -o "uid=$(id -u)"
        -o "gid=$(id -g)"
        -o "follow_symlinks"
        -o "default_permissions"
        -o "StrictHostKeyChecking=no"
        -o "UserKnownHostsFile=/dev/null"
        -o "LogLevel=quiet"
        -p "${AWS_SSH_PORT:-22}"
        -o "IdentityFile=${AWS_KEY_PATH}"
    )
    
    log_info "Montage en cours..."
    
    if timeout 30 sshfs "${sshfs_opts[@]}" \
        "${AWS_SSH_USER:-ec2-user}@${instance_ip}:${REMOTE_DIR}" \
        "$LOCAL_MOUNT" 2>/dev/null; then
        
        _MOUNT_ACTIVE=true
        _MOUNT_LOCAL_PATH="$LOCAL_MOUNT"
        
        log_success "Montage réussi!"
        
        echo ""
        phalanx_separator "═"
        echo -e "${PHALANX_GOLD}${ICO_FOLDER} Montage actif${RST}"
        echo -e "   ${PHALANX_SLATE}Local:${RST}   ${STY_BOLD}${LOCAL_MOUNT}${RST}"
        echo -e "   ${PHALANX_SLATE}Distant:${RST} ${STY_BOLD}${REMOTE_DIR}${RST}"
        phalanx_separator "═"
        echo ""
        
        # Mode interactif avec surveillance
        if [[ "$reconnect" == "true" ]]; then
            log_info "Mode surveillance actif — Ctrl+C pour arrêter"
            
            trap '_mount_cleanup' EXIT INT TERM
            
            while true; do
                sleep 30
                
                if ! _mount_is_mounted "$LOCAL_MOUNT"; then
                    log_warn "Montage perdu, tentative de reconnexion..."
                    
                    if timeout 30 sshfs "${sshfs_opts[@]}" \
                        "${AWS_SSH_USER:-ec2-user}@${instance_ip}:${REMOTE_DIR}" \
                        "$LOCAL_MOUNT" 2>/dev/null; then
                        log_success "Reconnexion réussie"
                    else
                        log_error "Reconnexion échouée"
                        break
                    fi
                fi
            done
        else
            echo -e "${PHALANX_SLATE}Pour démonter: ${PHALANX_AZURE}phalanx mount --unmount${RST}"
        fi
        
        return 0
    else
        log_error "Échec du montage SSHFS"
        log_info "Vérifiez le répertoire distant: ${REMOTE_DIR}"
        log_info "Test manuel:"
        phalanx_code "ssh -i ${AWS_KEY_PATH} -p ${AWS_SSH_PORT:-22} ${AWS_SSH_USER:-ec2-user}@${instance_ip} 'ls -la ${REMOTE_DIR}'"
        return 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: mount.sh
# ═══════════════════════════════════════════════════════════════════════════════
