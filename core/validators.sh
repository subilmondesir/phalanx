#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# ✅ PHALANX Core :: validators.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions de validation robustes pour IP, CIDR, AWS resources, etc.
# Usage: source "${PHALANX_ROOT}/core/validators.sh"
# ═══════════════════════════════════════════════════════════════════════════════

# ── Guard : évite le double sourcing ───────────────────────────────────────────
[[ -n "${_PHALANX_VALIDATORS_LOADED:-}" ]] && return 0
declare -gr _PHALANX_VALIDATORS_LOADED=1

# ── Dépendances ────────────────────────────────────────────────────────────────
# shellcheck source=colors.sh
[[ -z "${_PHALANX_COLORS_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/colors.sh"
# shellcheck source=logger.sh
[[ -z "${_PHALANX_LOGGER_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/logger.sh"

# ═══════════════════════════════════════════════════════════════════════════════
# Validation IPv4
# ═══════════════════════════════════════════════════════════════════════════════

# Valide une adresse IPv4
# Usage: phalanx_validate_ipv4 "192.168.1.1"
# Return: 0 si valide, 1 sinon
phalanx_validate_ipv4() {
    local ip="$1"
    local regex='^([0-9]{1,3}\.){3}[0-9]{1,3}$'
    
    # Vérifie le format de base
    if [[ ! "$ip" =~ $regex ]]; then
        log_debug "IPv4 invalide (format): ${ip}"
        return 1
    fi
    
    # Vérifie chaque octet (0-255)
    local IFS='.'
    read -ra octets <<< "$ip"
    
    for octet in "${octets[@]}"; do
        # Supprime les zéros en tête pour éviter l'interprétation octale
        octet=$((10#$octet))
        if (( octet < 0 || octet > 255 )); then
            log_debug "IPv4 invalide (octet hors plage): ${ip}"
            return 1
        fi
    done
    
    log_debug "IPv4 valide: ${ip}"
    return 0
}

# Valide une adresse IPv4 et affiche un message d'erreur si invalide
# Usage: phalanx_require_ipv4 "192.168.1.1" "Adresse serveur"
phalanx_require_ipv4() {
    local ip="$1"
    local label="${2:-Adresse IP}"
    
    if ! phalanx_validate_ipv4 "$ip"; then
        log_error "${label} invalide: ${ip}"
        return 1
    fi
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation CIDR
# ═══════════════════════════════════════════════════════════════════════════════

# Valide une notation CIDR IPv4
# Usage: phalanx_validate_cidr "192.168.1.0/24"
# Return: 0 si valide, 1 sinon
phalanx_validate_cidr() {
    local cidr="$1"
    local regex='^([0-9]{1,3}\.){3}[0-9]{1,3}/([0-9]|[1-2][0-9]|3[0-2])$'
    
    # Vérifie le format de base
    if [[ ! "$cidr" =~ $regex ]]; then
        log_debug "CIDR invalide (format): ${cidr}"
        return 1
    fi
    
    # Extrait l'IP et le masque
    local ip="${cidr%/*}"
    local mask="${cidr#*/}"
    
    # Valide l'IP
    if ! phalanx_validate_ipv4 "$ip"; then
        log_debug "CIDR invalide (IP): ${cidr}"
        return 1
    fi
    
    # Valide le masque (0-32)
    if (( mask < 0 || mask > 32 )); then
        log_debug "CIDR invalide (masque): ${cidr}"
        return 1
    fi
    
    log_debug "CIDR valide: ${cidr}"
    return 0
}

# Convertit une IP en CIDR /32
# Usage: ip_to_cidr "192.168.1.1" -> "192.168.1.1/32"
phalanx_ip_to_cidr() {
    local ip="$1"
    if phalanx_validate_ipv4 "$ip"; then
        echo "${ip}/32"
        return 0
    fi
    return 1
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation AWS Resources
# ═══════════════════════════════════════════════════════════════════════════════

# Valide un ID d'instance EC2
# Usage: phalanx_validate_instance_id "i-0123456789abcdef0"
phalanx_validate_instance_id() {
    local id="$1"
    local regex='^i-[0-9a-f]{8,17}$'
    
    if [[ "$id" =~ $regex ]]; then
        log_debug "Instance ID valide: ${id}"
        return 0
    fi
    
    log_debug "Instance ID invalide: ${id}"
    return 1
}

# Valide un ID de Security Group
# Usage: phalanx_validate_sg_id "sg-0123456789abcdef0"
phalanx_validate_sg_id() {
    local id="$1"
    local regex='^sg-[0-9a-f]{8,17}$'
    
    if [[ "$id" =~ $regex ]]; then
        log_debug "Security Group ID valide: ${id}"
        return 0
    fi
    
    log_debug "Security Group ID invalide: ${id}"
    return 1
}

# Valide un ID de VPC
# Usage: phalanx_validate_vpc_id "vpc-0123456789abcdef0"
phalanx_validate_vpc_id() {
    local id="$1"
    local regex='^vpc-[0-9a-f]{8,17}$'
    
    if [[ "$id" =~ $regex ]]; then
        log_debug "VPC ID valide: ${id}"
        return 0
    fi
    
    log_debug "VPC ID invalide: ${id}"
    return 1
}

# Valide un ID de subnet
# Usage: phalanx_validate_subnet_id "subnet-0123456789abcdef0"
phalanx_validate_subnet_id() {
    local id="$1"
    local regex='^subnet-[0-9a-f]{8,17}$'
    
    if [[ "$id" =~ $regex ]]; then
        log_debug "Subnet ID valide: ${id}"
        return 0
    fi
    
    log_debug "Subnet ID invalide: ${id}"
    return 1
}

# Valide une région AWS
# Usage: phalanx_validate_region "eu-west-1"
phalanx_validate_region() {
    local region="$1"
    local valid_regions=(
        "us-east-1" "us-east-2" "us-west-1" "us-west-2"
        "eu-west-1" "eu-west-2" "eu-west-3" "eu-central-1" "eu-central-2"
        "eu-north-1" "eu-south-1" "eu-south-2"
        "ap-northeast-1" "ap-northeast-2" "ap-northeast-3"
        "ap-southeast-1" "ap-southeast-2" "ap-southeast-3" "ap-southeast-4"
        "ap-south-1" "ap-south-2" "ap-east-1"
        "sa-east-1"
        "ca-central-1" "ca-west-1"
        "me-south-1" "me-central-1"
        "af-south-1"
        "il-central-1"
    )
    
    for valid in "${valid_regions[@]}"; do
        if [[ "$region" == "$valid" ]]; then
            log_debug "Région AWS valide: ${region}"
            return 0
        fi
    done
    
    log_debug "Région AWS invalide: ${region}"
    return 1
}

# Valide un ARN AWS
# Usage: phalanx_validate_arn "arn:aws:ec2:us-east-1:123456789012:instance/i-1234567890abcdef0"
phalanx_validate_arn() {
    local arn="$1"
    local regex='^arn:aws:[a-z0-9-]+:[a-z0-9-]*:[0-9]*:.+$'
    
    if [[ "$arn" =~ $regex ]]; then
        log_debug "ARN valide: ${arn}"
        return 0
    fi
    
    log_debug "ARN invalide: ${arn}"
    return 1
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation Ports et Protocoles
# ═══════════════════════════════════════════════════════════════════════════════

# Valide un numéro de port
# Usage: phalanx_validate_port "22"
phalanx_validate_port() {
    local port="$1"
    
    # Vérifie que c'est un nombre
    if [[ ! "$port" =~ ^[0-9]+$ ]]; then
        log_debug "Port invalide (non numérique): ${port}"
        return 1
    fi
    
    # Vérifie la plage (1-65535)
    if (( port < 1 || port > 65535 )); then
        log_debug "Port invalide (hors plage): ${port}"
        return 1
    fi
    
    log_debug "Port valide: ${port}"
    return 0
}

# Valide un port privilégié (1-1023)
# Usage: phalanx_validate_privileged_port "22"
phalanx_validate_privileged_port() {
    local port="$1"
    
    if ! phalanx_validate_port "$port"; then
        return 1
    fi
    
    if (( port < 1 || port > 1023 )); then
        log_debug "Port non privilégié: ${port}"
        return 1
    fi
    
    return 0
}

# Valide un protocole réseau
# Usage: phalanx_validate_protocol "tcp"
phalanx_validate_protocol() {
    local protocol="$1"
    protocol="${protocol,,}"  # lowercase
    
    case "$protocol" in
        tcp|udp|icmp|all|-1)
            log_debug "Protocole valide: ${protocol}"
            return 0
            ;;
        *)
            log_debug "Protocole invalide: ${protocol}"
            return 1
            ;;
    esac
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation Fichiers et Chemins
# ═══════════════════════════════════════════════════════════════════════════════

# Valide qu'un fichier existe et est lisible
# Usage: phalanx_validate_file "/path/to/file"
phalanx_validate_file() {
    local file="$1"
    
    if [[ ! -e "$file" ]]; then
        log_debug "Fichier inexistant: ${file}"
        return 1
    fi
    
    if [[ ! -f "$file" ]]; then
        log_debug "N'est pas un fichier: ${file}"
        return 1
    fi
    
    if [[ ! -r "$file" ]]; then
        log_debug "Fichier non lisible: ${file}"
        return 1
    fi
    
    log_debug "Fichier valide: ${file}"
    return 0
}

# Valide une clé SSH privée
# Usage: phalanx_validate_ssh_key "/path/to/key.pem"
phalanx_validate_ssh_key() {
    local key_path="$1"
    
    # Vérifie l'existence
    if ! phalanx_validate_file "$key_path"; then
        log_error "Clé SSH introuvable: ${key_path}"
        return 1
    fi
    
    # Vérifie les permissions (doit être 400 ou 600)
    local perms
    perms=$(stat -c '%a' "$key_path" 2>/dev/null || stat -f '%Lp' "$key_path" 2>/dev/null || echo "")
    
    if [[ -z "$perms" ]]; then
        log_warn "Impossible de vérifier les permissions de: ${key_path}"
        return 0
    fi
    
    case "$perms" in
        400|600)
            log_debug "Permissions SSH valides: ${perms}"
            return 0
            ;;
        *)
            log_warn "Permissions SSH non sécurisées: ${perms} (attendu: 400 ou 600)"
            return 1
            ;;
    esac
}

# Corrige les permissions d'une clé SSH
# Usage: phalanx_fix_ssh_key_permissions "/path/to/key.pem"
phalanx_fix_ssh_key_permissions() {
    local key_path="$1"
    
    if [[ ! -f "$key_path" ]]; then
        log_error "Clé SSH introuvable: ${key_path}"
        return 1
    fi
    
    if chmod 400 "$key_path" 2>/dev/null; then
        log_success "Permissions corrigées (400): ${key_path}"
        return 0
    else
        log_error "Impossible de corriger les permissions: ${key_path}"
        return 1
    fi
}

# Valide qu'un répertoire existe
# Usage: phalanx_validate_directory "/path/to/dir"
phalanx_validate_directory() {
    local dir="$1"
    
    if [[ ! -e "$dir" ]]; then
        log_debug "Répertoire inexistant: ${dir}"
        return 1
    fi
    
    if [[ ! -d "$dir" ]]; then
        log_debug "N'est pas un répertoire: ${dir}"
        return 1
    fi
    
    log_debug "Répertoire valide: ${dir}"
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation des variables d'environnement
# ═══════════════════════════════════════════════════════════════════════════════

# Vérifie qu'une variable est définie et non vide
# Usage: phalanx_require_var "VAR_NAME" "Description"
phalanx_require_var() {
    local var_name="$1"
    local description="${2:-Variable}"
    
    # Utilise la variable indirecte
    local var_value="${!var_name:-}"
    
    if [[ -z "$var_value" ]]; then
        log_error "${description} non défini(e): \$${var_name}"
        return 1
    fi
    
    log_debug "${description} défini(e): ${var_name}=${var_value:0:20}..."
    return 0
}

# Vérifie plusieurs variables à la fois
# Usage: phalanx_require_vars "VAR1" "VAR2" "VAR3"
phalanx_require_vars() {
    local missing=0
    local var
    
    for var in "$@"; do
        if ! phalanx_require_var "$var"; then
            ((missing++))
        fi
    done
    
    return $missing
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation des dépendances système
# ═══════════════════════════════════════════════════════════════════════════════

# Vérifie qu'une commande est disponible
# Usage: phalanx_require_command "aws"
phalanx_require_command() {
    local cmd="$1"
    local package="${2:-$cmd}"
    
    if command -v "$cmd" &>/dev/null; then
        log_debug "Commande disponible: ${cmd}"
        return 0
    fi
    
    log_error "Commande introuvable: ${cmd}"
    log_info "Installation suggérée: ${package}"
    return 1
}

# Vérifie plusieurs commandes à la fois
# Usage: phalanx_require_commands "aws" "jq" "curl"
phalanx_require_commands() {
    local missing=0
    local cmd
    
    for cmd in "$@"; do
        if ! phalanx_require_command "$cmd"; then
            ((missing++))
        fi
    done
    
    return $missing
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation composite (helpers haut niveau)
# ═══════════════════════════════════════════════════════════════════════════════

# Valide la configuration minimale pour PHALANX
# Usage: phalanx_validate_config
phalanx_validate_config() {
    local errors=0
    
    log_info "Validation de la configuration PHALANX..."
    
    # Commandes requises
    local required_cmds=("aws" "curl" "ssh" "jq")
    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" &>/dev/null; then
            log_error "Commande manquante: ${cmd}"
            ((errors++))
        fi
    done
    
    # Configuration AWS
    if ! aws sts get-caller-identity &>/dev/null; then
        log_error "AWS CLI non configuré ou credentials invalides"
        ((errors++))
    fi
    
    if (( errors > 0 )); then
        log_error "Configuration invalide (${errors} erreur(s))"
        return 1
    fi
    
    log_success "Configuration valide"
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Export pour sous-shells
# ═══════════════════════════════════════════════════════════════════════════════
export -f phalanx_validate_ipv4 phalanx_require_ipv4
export -f phalanx_validate_cidr phalanx_ip_to_cidr
export -f phalanx_validate_instance_id phalanx_validate_sg_id
export -f phalanx_validate_vpc_id phalanx_validate_subnet_id
export -f phalanx_validate_region phalanx_validate_arn
export -f phalanx_validate_port phalanx_validate_protocol
export -f phalanx_validate_file phalanx_validate_ssh_key
export -f phalanx_validate_directory
export -f phalanx_require_var phalanx_require_vars
export -f phalanx_require_command phalanx_require_commands

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: validators.sh
# ═══════════════════════════════════════════════════════════════════════════════
