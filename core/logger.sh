#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 📝 PHALANX Core :: logger.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Système de logging structuré avec niveaux, timestamps et sortie fichier
# Usage: source "${PHALANX_ROOT}/core/logger.sh"
# ═══════════════════════════════════════════════════════════════════════════════

# ── Guard : évite le double sourcing ───────────────────────────────────────────
[[ -n "${_PHALANX_LOGGER_LOADED:-}" ]] && return 0
declare -gr _PHALANX_LOGGER_LOADED=1

# ── Dépendances ────────────────────────────────────────────────────────────────
# shellcheck source=colors.sh
[[ -z "${_PHALANX_COLORS_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/colors.sh"

# ── Configuration du logger ────────────────────────────────────────────────────
declare -g PHALANX_LOG_LEVEL="${PHALANX_LOG_LEVEL:-INFO}"
declare -g PHALANX_LOG_FILE="${PHALANX_LOG_FILE:-}"
declare -g PHALANX_LOG_TIMESTAMP="${PHALANX_LOG_TIMESTAMP:-true}"
declare -g PHALANX_LOG_PREFIX="${PHALANX_LOG_PREFIX:-PHALANX}"

# ── Niveaux de log (ordre croissant de sévérité) ───────────────────────────────
declare -grA PHALANX_LOG_LEVELS=(
    [DEBUG]=0
    [INFO]=1
    [SUCCESS]=2
    [WARN]=3
    [ERROR]=4
    [FATAL]=5
)

# ── Mapping niveau -> couleur/icône ────────────────────────────────────────────
declare -grA PHALANX_LOG_COLORS=(
    [DEBUG]="${PHALANX_SLATE}"
    [INFO]="${PHALANX_AZURE}"
    [SUCCESS]="${PHALANX_EMERALD}"
    [WARN]="${PHALANX_BRONZE}"
    [ERROR]="${PHALANX_CRIMSON}"
    [FATAL]="${PHALANX_CRIMSON}${STY_BOLD}"
)

declare -grA PHALANX_LOG_ICONS=(
    [DEBUG]="${ICO_GEAR}"
    [INFO]="${ICO_INFO}"
    [SUCCESS]="${ICO_SUCCESS}"
    [WARN]="${ICO_WARNING}"
    [ERROR]="${ICO_ERROR}"
    [FATAL]="${ICO_CROSS}"
)

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions internes
# ═══════════════════════════════════════════════════════════════════════════════

# Retourne le timestamp formaté
# Usage: _phalanx_timestamp
_phalanx_timestamp() {
    date '+%Y-%m-%d %H:%M:%S'
}

# Vérifie si le niveau de log est actif
# Usage: _phalanx_should_log "LEVEL"
_phalanx_should_log() {
    local level="$1"
    local current_level="${PHALANX_LOG_LEVELS[${PHALANX_LOG_LEVEL}]:-1}"
    local target_level="${PHALANX_LOG_LEVELS[${level}]:-1}"
    (( target_level >= current_level ))
}

# Écrit dans le fichier de log si configuré
# Usage: _phalanx_log_to_file "message"
_phalanx_log_to_file() {
    local message="$1"
    if [[ -n "${PHALANX_LOG_FILE}" ]]; then
        # Crée le répertoire parent si nécessaire
        local log_dir
        log_dir="$(dirname "${PHALANX_LOG_FILE}")"
        [[ -d "${log_dir}" ]] || mkdir -p "${log_dir}" 2>/dev/null || true
        
        # Écrit le message sans codes ANSI
        echo "${message}" | sed 's/\x1b\[[0-9;]*m//g' >> "${PHALANX_LOG_FILE}" 2>/dev/null || true
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonction principale de logging
# ═══════════════════════════════════════════════════════════════════════════════

# Log un message avec niveau
# Usage: phalanx_log "LEVEL" "message" [options...]
phalanx_log() {
    local level="${1:-INFO}"
    local message="${2:-}"
    
    # Vérifie si ce niveau doit être loggé
    _phalanx_should_log "$level" || return 0
    
    # Construit le message formaté
    local color="${PHALANX_LOG_COLORS[${level}]:-${RST}}"
    local icon="${PHALANX_LOG_ICONS[${level}]:-}"
    local timestamp=""
    local prefix=""
    local formatted_message=""
    
    # Timestamp optionnel
    if [[ "${PHALANX_LOG_TIMESTAMP}" == "true" ]]; then
        timestamp="${PHALANX_SLATE}[$(_phalanx_timestamp)]${RST} "
    fi
    
    # Préfixe optionnel
    if [[ -n "${PHALANX_LOG_PREFIX}" ]]; then
        prefix="${STY_DIM}[${PHALANX_LOG_PREFIX}]${RST} "
    fi
    
    # Formatage final
    formatted_message="${timestamp}${prefix}${color}${icon} [${level}]${RST} ${message}"
    
    # Sortie console (stderr pour ERROR/FATAL, stdout sinon)
    if [[ "$level" == "ERROR" || "$level" == "FATAL" ]]; then
        echo -e "${formatted_message}" >&2
    else
        echo -e "${formatted_message}"
    fi
    
    # Sortie fichier
    _phalanx_log_to_file "${timestamp}[${level}] ${message}"
    
    # Exit si FATAL
    [[ "$level" == "FATAL" ]] && exit 1
    
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions raccourcis
# ═══════════════════════════════════════════════════════════════════════════════

# Log niveau DEBUG
# Usage: log_debug "message"
log_debug() { phalanx_log "DEBUG" "$*"; }

# Log niveau INFO
# Usage: log_info "message"
log_info() { phalanx_log "INFO" "$*"; }

# Log niveau SUCCESS
# Usage: log_success "message"
log_success() { phalanx_log "SUCCESS" "$*"; }

# Log niveau WARN
# Usage: log_warn "message"
log_warn() { phalanx_log "WARN" "$*"; }

# Log niveau ERROR
# Usage: log_error "message"
log_error() { phalanx_log "ERROR" "$*"; }

# Log niveau FATAL (termine le script)
# Usage: log_fatal "message"
log_fatal() { phalanx_log "FATAL" "$*"; }

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions utilitaires de logging
# ═══════════════════════════════════════════════════════════════════════════════

# Log une étape numérotée
# Usage: log_step 1 5 "Description de l'étape"
log_step() {
    local current="$1"
    local total="$2"
    local description="$3"
    echo -e "${PHALANX_GOLD}[${current}/${total}]${RST} ${STY_BOLD}${description}${RST}"
}

# Log le début d'une opération
# Usage: log_start "Opération en cours..."
log_start() {
    echo -e "${PHALANX_AZURE}${ICO_ARROW}${RST} ${1}..."
}

# Log la fin d'une opération avec durée
# Usage: log_done [secondes]
log_done() {
    local duration="${1:-}"
    if [[ -n "$duration" ]]; then
        echo -e "${PHALANX_EMERALD}${ICO_CHECK}${RST} Terminé ${PHALANX_SLATE}(${duration}s)${RST}"
    else
        echo -e "${PHALANX_EMERALD}${ICO_CHECK}${RST} Terminé"
    fi
}

# Log un item de liste
# Usage: log_item "Item description"
log_item() {
    echo -e "  ${PHALANX_SLATE}${ICO_BULLET}${RST} ${1}"
}

# Log une paire clé-valeur
# Usage: log_kv "Clé" "Valeur"
log_kv() {
    local key="$1"
    local value="$2"
    printf "  ${PHALANX_SLATE}%-20s${RST} ${STY_BOLD}%s${RST}\n" "${key}:" "${value}"
}

# Log une commande exécutée
# Usage: log_cmd "commande"
log_cmd() {
    echo -e "${PHALANX_SLATE}  \$ ${PHALANX_AZURE}${1}${RST}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions de configuration
# ═══════════════════════════════════════════════════════════════════════════════

# Configure le niveau de log
# Usage: phalanx_set_log_level "DEBUG"
phalanx_set_log_level() {
    local level="${1:-INFO}"
    level="${level^^}"  # Uppercase
    
    if [[ -n "${PHALANX_LOG_LEVELS[${level}]:-}" ]]; then
        PHALANX_LOG_LEVEL="$level"
        log_debug "Niveau de log défini à: ${level}"
    else
        log_warn "Niveau de log invalide: ${level}. Utilisation de INFO."
        PHALANX_LOG_LEVEL="INFO"
    fi
}

# Configure le fichier de log
# Usage: phalanx_set_log_file "/path/to/file.log"
phalanx_set_log_file() {
    local file="$1"
    
    if [[ -n "$file" ]]; then
        PHALANX_LOG_FILE="$file"
        log_debug "Fichier de log défini à: ${file}"
    else
        PHALANX_LOG_FILE=""
        log_debug "Logging fichier désactivé"
    fi
}

# Active/désactive les timestamps
# Usage: phalanx_set_timestamp true|false
phalanx_set_timestamp() {
    PHALANX_LOG_TIMESTAMP="${1:-true}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Barre de progression
# ═══════════════════════════════════════════════════════════════════════════════

# Affiche une barre de progression
# Usage: phalanx_progress 50 100 "Téléchargement"
phalanx_progress() {
    local input_current="${1:-0}"
    local input_total="${2:-100}"
    local label="${3:-Progression}"
    
    # ── Protection et Nettoyage (Anti-Crash) ───────────────────────────────────
    # 1. Ne garde que les chiffres (supprime lettres, symboles, espaces)
    local c="${input_current//[^0-9]/}"
    local t="${input_total//[^0-9]/}"

    # 2. Si vide après nettoyage (ex: ""), force à 0 ou 100
    c="${c:-0}"
    t="${t:-100}"

    # 3. Protection division par zéro absolue
    # Si t vaut 0, on le force à 1 pour éviter le crash
    if (( t == 0 )); then t=1; fi
    # ───────────────────────────────────────────────────────────────────────────
    
    local width=40
    local percentage=$((c * 100 / t))
    local filled=$((width * c / t))
    
    # Protection largeur négative (si c > t)
    if (( filled > width )); then filled=$width; fi
    local empty=$((width - filled))
    
    # Couleur selon progression
    local color="${PHALANX_CRIMSON}"
    if (( percentage >= 30 )); then color="${PHALANX_BRONZE}"; fi
    if (( percentage >= 70 )); then color="${PHALANX_EMERALD}"; fi
    
    # Construction de la barre
    local bar=""
    bar+="${color}"
    bar+=$(printf '%*s' "$filled" '' | tr ' ' '█')
    bar+="${PHALANX_SLATE}"
    bar+=$(printf '%*s' "$empty" '' | tr ' ' '░')
    bar+="${RST}"
    
    # Affichage avec retour chariot
    printf "\r  ${PHALANX_SLATE}${label}${RST} [${bar}] ${STY_BOLD}%3d%%${RST}" "$percentage"
    
    # Nouvelle ligne si terminé (ou dépassé)
    if (( c >= t )); then echo ""; fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Spinner pour opérations longues
# ═══════════════════════════════════════════════════════════════════════════════

# Variable globale pour le PID du spinner
declare -g _PHALANX_SPINNER_PID=""

# Démarre un spinner
# Usage: phalanx_spinner_start "Message..."
phalanx_spinner_start() {
    local message="${1:-Chargement}"
    local spinstr='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    
    (
        while true; do
            for (( i=0; i<${#spinstr}; i++ )); do
                printf "\r  ${PHALANX_AZURE}${spinstr:$i:1}${RST} ${message}..."
                sleep 0.1
            done
        done
    ) &
    _PHALANX_SPINNER_PID=$!
    disown $_PHALANX_SPINNER_PID 2>/dev/null || true
}

# Arrête le spinner
# Usage: phalanx_spinner_stop [success=true]
phalanx_spinner_stop() {
    local success="${1:-true}"
    
    if [[ -n "${_PHALANX_SPINNER_PID}" ]]; then
        kill "${_PHALANX_SPINNER_PID}" 2>/dev/null || true
        wait "${_PHALANX_SPINNER_PID}" 2>/dev/null || true
        _PHALANX_SPINNER_PID=""
    fi
    
    # Efface la ligne
    printf "\r%80s\r" ""
    
    # Affiche le résultat
    if [[ "$success" == "true" ]]; then
        echo -e "  ${PHALANX_EMERALD}${ICO_SUCCESS}${RST} Terminé"
    else
        echo -e "  ${PHALANX_CRIMSON}${ICO_ERROR}${RST} Échec"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Export pour sous-shells
# ═══════════════════════════════════════════════════════════════════════════════
export PHALANX_LOG_LEVEL PHALANX_LOG_FILE PHALANX_LOG_TIMESTAMP PHALANX_LOG_PREFIX
export -f phalanx_log log_debug log_info log_success log_warn log_error log_fatal
export -f log_step log_start log_done log_item log_kv log_cmd
export -f phalanx_progress phalanx_spinner_start phalanx_spinner_stop

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: logger.sh
# ═══════════════════════════════════════════════════════════════════════════════
