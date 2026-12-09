#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# ⚙️ PHALANX Core :: config.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Gestion sécurisée de la configuration via fichiers .env et variables
# Usage: source "${PHALANX_ROOT}/core/config.sh"
# ═══════════════════════════════════════════════════════════════════════════════

# ── Guard : évite le double sourcing ───────────────────────────────────────────
[[ -n "${_PHALANX_CONFIG_LOADED:-}" ]] && return 0
declare -gr _PHALANX_CONFIG_LOADED=1

# ── Dépendances ────────────────────────────────────────────────────────────────
# shellcheck source=colors.sh
[[ -z "${_PHALANX_COLORS_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/colors.sh"
# shellcheck source=logger.sh
[[ -z "${_PHALANX_LOGGER_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/logger.sh"

# ═══════════════════════════════════════════════════════════════════════════════
# Configuration par défaut
# ═══════════════════════════════════════════════════════════════════════════════

# Version PHALANX
declare -gr PHALANX_VERSION="0.1.0"

# Chemins de configuration (ordre de priorité décroissant)
declare -ga PHALANX_CONFIG_PATHS=(
    "./.phalanx.env"                    # Local (projet)
    "${HOME}/.phalanx.env"              # Utilisateur
    "${HOME}/.config/phalanx/.env"      # XDG standard
    "/etc/phalanx/.env"                 # Système
)

# Répertoire de travail par défaut
# Répertoire de travail par défaut : JAMAIS /tmp (partagé, vidé au redémarrage : les sauvegardes de retour arrière doivent survivre)
if [[ -z "${PHALANX_WORK_DIR:-}" ]]; then
    if [[ "$EUID" -eq 0 ]]; then PHALANX_WORK_DIR="/var/lib/phalanx"
    else PHALANX_WORK_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/phalanx"; fi
fi
declare -g PHALANX_WORK_DIR

# Répertoire de logs
declare -g PHALANX_LOG_DIR="${PHALANX_LOG_DIR:-${PHALANX_WORK_DIR}/logs}"

# Répertoire de backup
declare -g PHALANX_BACKUP_DIR="${PHALANX_BACKUP_DIR:-${PHALANX_WORK_DIR}/backup}"

# ═══════════════════════════════════════════════════════════════════════════════
# Valeurs par défaut AWS
# ═══════════════════════════════════════════════════════════════════════════════

declare -g AWS_PROFILE="${AWS_PROFILE:-default}"
declare -g AWS_REGION="${AWS_REGION:-}"
declare -g AWS_SSH_USER="${AWS_SSH_USER:-ec2-user}"
declare -g AWS_SSH_PORT="${AWS_SSH_PORT:-22}"
declare -g AWS_KEY_PATH="${AWS_KEY_PATH:-}"
declare -g AWS_INSTANCE_ID="${AWS_INSTANCE_ID:-}"
declare -g AWS_INSTANCE_NAME="${AWS_INSTANCE_NAME:-}"
declare -g AWS_SG_ID="${AWS_SG_ID:-}"
declare -g AWS_VPC_ID="${AWS_VPC_ID:-}"

# ═══════════════════════════════════════════════════════════════════════════════
# Valeurs par défaut Sécurité
# ═══════════════════════════════════════════════════════════════════════════════

declare -g SSH_NEW_PORT="${SSH_NEW_PORT:-2222}"
declare -g SSH_MAX_AUTH_TRIES="${SSH_MAX_AUTH_TRIES:-3}"
declare -g SSH_LOGIN_GRACE_TIME="${SSH_LOGIN_GRACE_TIME:-30}"
declare -g SSH_CLIENT_ALIVE_INTERVAL="${SSH_CLIENT_ALIVE_INTERVAL:-300}"

declare -g F2B_BANTIME="${F2B_BANTIME:-7200}"
declare -g F2B_FINDTIME="${F2B_FINDTIME:-600}"
declare -g F2B_MAXRETRY="${F2B_MAXRETRY:-3}"

declare -g IPTABLES_RATE_LIMIT="${IPTABLES_RATE_LIMIT:-25/minute}"
declare -g IPTABLES_LOG_LEVEL="${IPTABLES_LOG_LEVEL:-4}"

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions de parsing .env
# ═══════════════════════════════════════════════════════════════════════════════

# Nettoie une valeur de configuration
# Usage: _phalanx_clean_value "valeur"
_phalanx_clean_value() {
    local value="$1"
    
    # Supprime les guillemets de début et fin
    value="${value#\"}"
    value="${value%\"}"
    value="${value#\'}"
    value="${value%\'}"
    
    # Supprime les commentaires inline
    value="${value%%#*}"
    
    # Trim les espaces
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    
    echo "$value"
}

# Expand les variables dans une valeur
# Usage: _phalanx_expand_value "valeur"
_phalanx_expand_value() {
    local value="$1"
    
    # Expand ${VAR} et $VAR
    while [[ "$value" =~ \$\{([^}]+)\} ]]; do
        local var_name="${BASH_REMATCH[1]}"
        local var_value="${!var_name:-}"
        value="${value/\$\{${var_name}\}/${var_value}}"
    done
    
    while [[ "$value" =~ \$([A-Za-z_][A-Za-z0-9_]*) ]]; do
        local var_name="${BASH_REMATCH[1]}"
        local var_value="${!var_name:-}"
        value="${value/\$${var_name}/${var_value}}"
    done
    
    # Expand le tilde
    if [[ "$value" == "~"* ]]; then
        value="${value/#\~/$HOME}"
    fi
    
    echo "$value"
}

# Charge un fichier .env
# Usage: phalanx_load_env "/path/to/.env"
phalanx_load_env() {
    local env_file="$1"
    local loaded=0
    
    if [[ ! -f "$env_file" ]]; then
        log_debug "Fichier .env non trouvé: ${env_file}"
        return 1
    fi
    
    if [[ ! -r "$env_file" ]]; then
        log_warn "Fichier .env non lisible: ${env_file}"
        return 1
    fi
    
    log_debug "Chargement de: ${env_file}"
    
    # Lecture ligne par ligne (sécurisée)
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Ignore les lignes vides et les commentaires
        [[ -z "$line" ]] && continue
        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        
        # Parse export VAR=value ou VAR=value
        if [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
            local var_name="${BASH_REMATCH[2]}"
            local var_value="${BASH_REMATCH[3]}"
            
            # Nettoie et expand la valeur
            var_value=$(_phalanx_clean_value "$var_value")
            var_value=$(_phalanx_expand_value "$var_value")
            
            # Exporte la variable
            if [[ -n "$var_value" ]]; then
                export "${var_name}=${var_value}"
                log_debug "  ${var_name}=${var_value:0:30}..."
                ((loaded++))
            fi
        fi
    done < "$env_file"
    
    log_debug "Variables chargées: ${loaded}"
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Chargement automatique de la configuration
# ═══════════════════════════════════════════════════════════════════════════════

# Charge la configuration depuis tous les chemins disponibles
# Usage: phalanx_load_config
phalanx_load_config() {
    local loaded=false
    local config_file
    
    log_debug "Recherche de configuration..."
    
    # Parcourt les chemins dans l'ordre de priorité
    for config_file in "${PHALANX_CONFIG_PATHS[@]}"; do
        if [[ -f "$config_file" ]]; then
            if phalanx_load_env "$config_file"; then
                log_success "Configuration chargée: ${config_file}"
                loaded=true
            fi
        fi
    done
    
    # Détecte la région AWS si non définie
    if [[ -z "${AWS_REGION}" ]]; then
        AWS_REGION=$(aws configure get region 2>/dev/null || echo "")
        if [[ -n "${AWS_REGION}" ]]; then
            log_debug "Région AWS détectée: ${AWS_REGION}"
        fi
    fi
    
    if [[ "$loaded" == "false" ]]; then
        log_debug "Aucun fichier de configuration trouvé, utilisation des valeurs par défaut"
    fi
    
    # Initialise les répertoires de travail
    phalanx_init_directories
    
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Initialisation des répertoires
# ═══════════════════════════════════════════════════════════════════════════════

# Crée les répertoires de travail
# Usage: phalanx_init_directories
phalanx_init_directories() {
    local dirs=(
        "$PHALANX_WORK_DIR"
        "$PHALANX_LOG_DIR"
        "$PHALANX_BACKUP_DIR"
    )
    
    for dir in "${dirs[@]}"; do
        if [[ ! -d "$dir" ]]; then
            if mkdir -p "$dir" 2>/dev/null; then
                chmod 700 "$dir" 2>/dev/null || true
                log_debug "Répertoire créé: ${dir}"
            else
                log_warn "Impossible de créer: ${dir}"
            fi
        fi
    done
}

# ═══════════════════════════════════════════════════════════════════════════════
# Gestion du fichier d'état
# ═══════════════════════════════════════════════════════════════════════════════

# Fichier d'état pour la persistance entre sessions
declare -g PHALANX_STATE_FILE="${PHALANX_WORK_DIR}/state.json"

# Sauvegarde une valeur dans l'état
# Usage: phalanx_state_set "key" "value"
phalanx_state_set() {
    local key="$1"
    local value="$2"
    
    # Crée le fichier d'état s'il n'existe pas
    if [[ ! -f "$PHALANX_STATE_FILE" ]]; then
        echo '{}' > "$PHALANX_STATE_FILE"
        chmod 600 "$PHALANX_STATE_FILE"
    fi
    
    # Utilise jq si disponible, sinon fallback
    if command -v jq &>/dev/null; then
        local tmp
        tmp=$(mktemp)
        jq --arg k "$key" --arg v "$value" '.[$k] = $v' "$PHALANX_STATE_FILE" > "$tmp" && mv "$tmp" "$PHALANX_STATE_FILE"
    else
        # Fallback basique (écrase tout)
        echo "{\"${key}\": \"${value}\"}" > "$PHALANX_STATE_FILE"
    fi
    
    log_debug "État sauvegardé: ${key}=${value:0:30}"
}

# Récupère une valeur depuis l'état
# Usage: value=$(phalanx_state_get "key" ["default"])
phalanx_state_get() {
    local key="$1"
    local default="${2:-}"
    
    if [[ -f "$PHALANX_STATE_FILE" ]]; then
        if command -v jq &>/dev/null; then
            local value
            value=$(jq -r --arg k "$key" '.[$k] // empty' "$PHALANX_STATE_FILE" 2>/dev/null)
            if [[ -n "$value" && "$value" != "null" ]]; then
                echo "$value"
                return 0
            fi
        fi
    fi
    
    echo "$default"
    # Retourne succès si un défaut est fourni, échec sinon
    # Cela évite que les tests considèrent le retour du défaut comme une erreur
    [[ -n "$default" ]] && return 0
    return 1
}

# Supprime une valeur de l'état
# Usage: phalanx_state_delete "key"
phalanx_state_delete() {
    local key="$1"
    
    if [[ ! -f "$PHALANX_STATE_FILE" ]]; then
        return 0
    fi
    
    if command -v jq &>/dev/null; then
        local tmp
        tmp=$(mktemp)
        jq --arg k "$key" 'del(.[$k])' "$PHALANX_STATE_FILE" > "$tmp" && mv "$tmp" "$PHALANX_STATE_FILE"
    fi
    
    log_debug "État supprimé: ${key}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Génération du template de configuration
# ═══════════════════════════════════════════════════════════════════════════════

# Génère un fichier .env template
# Usage: phalanx_generate_config_template "/path/to/.phalanx.env"
phalanx_generate_config_template() {
    local output_file="${1:-${HOME}/.phalanx.env}"
    
    cat > "$output_file" << 'EOF'
# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX Configuration
# ═══════════════════════════════════════════════════════════════════════════════
# Fichier de configuration pour PHALANX - audit et durcissement de serveurs Linux
# Copiez ce fichier vers ~/.phalanx.env et personnalisez les valeurs
# ═══════════════════════════════════════════════════════════════════════════════

# ── AWS Configuration ──────────────────────────────────────────────────────────

# Profil AWS CLI à utiliser (défaut: default)
export AWS_PROFILE="default"

# Région AWS (si non détectée automatiquement)
export AWS_REGION=""

# ID de l'instance EC2 cible
export AWS_INSTANCE_ID=""

# Ou nom de l'instance (tag Name)
export AWS_INSTANCE_NAME=""

# ID du Security Group
export AWS_SG_ID=""

# ID du VPC
export AWS_VPC_ID=""

# ── SSH Configuration ──────────────────────────────────────────────────────────

# Utilisateur SSH (ec2-user, ubuntu, admin, etc.)
export AWS_SSH_USER="ec2-user"

# Port SSH actuel
export AWS_SSH_PORT="22"

# Chemin vers la clé privée SSH
export AWS_KEY_PATH="${HOME}/.ssh/my-key.pem"

# ── Hardening Configuration ────────────────────────────────────────────────────

# Nouveau port SSH après durcissement
export SSH_NEW_PORT="2222"

# Nombre max de tentatives d'authentification
export SSH_MAX_AUTH_TRIES="3"

# Temps de grâce pour le login (secondes)
export SSH_LOGIN_GRACE_TIME="30"

# Intervalle keep-alive SSH (secondes)
export SSH_CLIENT_ALIVE_INTERVAL="300"

# ── Fail2Ban Configuration ─────────────────────────────────────────────────────

# Durée du ban (secondes)
export F2B_BANTIME="7200"

# Fenêtre de détection (secondes)
export F2B_FINDTIME="600"

# Nombre max de tentatives avant ban
export F2B_MAXRETRY="3"

# ── Firewall Configuration ─────────────────────────────────────────────────────

# Limite de rate iptables
export IPTABLES_RATE_LIMIT="25/minute"

# Niveau de log iptables
export IPTABLES_LOG_LEVEL="4"

# Ports autorisés (séparés par des virgules)
export AWS_AUTHORIZED_PORTS="22,80,443"

# ── Mount Configuration (SSHFS) ────────────────────────────────────────────────

# Répertoire distant à monter
export REMOTE_DIR="/home/${AWS_SSH_USER}"

# Point de montage local
export LOCAL_MOUNT="${HOME}/ec2-mount"

# ── Logging Configuration ──────────────────────────────────────────────────────

# Niveau de log (DEBUG, INFO, SUCCESS, WARN, ERROR, FATAL)
export PHALANX_LOG_LEVEL="INFO"

# Fichier de log (laisser vide pour désactiver)
export PHALANX_LOG_FILE=""

# ═══════════════════════════════════════════════════════════════════════════════
# EOF
# ═══════════════════════════════════════════════════════════════════════════════
EOF

    chmod 600 "$output_file"
    log_success "Template de configuration généré: ${output_file}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Affichage de la configuration
# ═══════════════════════════════════════════════════════════════════════════════

# Affiche la configuration actuelle
# Usage: phalanx_show_config
phalanx_show_config() {
    phalanx_section "Configuration PHALANX"
    
    echo -e "${PHALANX_SLATE}│${RST}"
    echo -e "${PHALANX_SLATE}│${RST} ${STY_BOLD}AWS${RST}"
    log_kv "Profile" "${AWS_PROFILE:-default}"
    log_kv "Region" "${AWS_REGION:-auto}"
    log_kv "Instance ID" "${AWS_INSTANCE_ID:-non défini}"
    log_kv "Instance Name" "${AWS_INSTANCE_NAME:-non défini}"
    log_kv "Security Group" "${AWS_SG_ID:-non défini}"
    
    echo -e "${PHALANX_SLATE}│${RST}"
    echo -e "${PHALANX_SLATE}│${RST} ${STY_BOLD}SSH${RST}"
    log_kv "User" "${AWS_SSH_USER}"
    log_kv "Port" "${AWS_SSH_PORT}"
    log_kv "Key" "${AWS_KEY_PATH:-non défini}"
    
    echo -e "${PHALANX_SLATE}│${RST}"
    echo -e "${PHALANX_SLATE}│${RST} ${STY_BOLD}Hardening${RST}"
    log_kv "New SSH Port" "${SSH_NEW_PORT}"
    log_kv "F2B Bantime" "${F2B_BANTIME}s"
    log_kv "F2B MaxRetry" "${F2B_MAXRETRY}"
    
    echo -e "${PHALANX_SLATE}│${RST}"
    echo -e "${PHALANX_SLATE}└─${RST} ${STY_DIM}Fichiers de config: ${PHALANX_CONFIG_PATHS[*]}${RST}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Export pour sous-shells
# ═══════════════════════════════════════════════════════════════════════════════
export PHALANX_VERSION PHALANX_WORK_DIR PHALANX_LOG_DIR PHALANX_BACKUP_DIR
export AWS_PROFILE AWS_REGION AWS_SSH_USER AWS_SSH_PORT AWS_KEY_PATH
export AWS_INSTANCE_ID AWS_INSTANCE_NAME AWS_SG_ID AWS_VPC_ID
export SSH_NEW_PORT SSH_MAX_AUTH_TRIES SSH_LOGIN_GRACE_TIME SSH_CLIENT_ALIVE_INTERVAL
export F2B_BANTIME F2B_FINDTIME F2B_MAXRETRY
export IPTABLES_RATE_LIMIT IPTABLES_LOG_LEVEL
export -f phalanx_load_env phalanx_load_config phalanx_show_config
export -f phalanx_state_set phalanx_state_get phalanx_state_delete

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: config.sh
# ═══════════════════════════════════════════════════════════════════════════════
