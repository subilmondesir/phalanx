#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# ☁️ PHALANX Core :: aws.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Helpers AWS CLI pour les opérations EC2, Security Groups, etc. || AWS CLI helpers for EC2, Security Groups, and other operations.
# Usage: source "${PHALANX_ROOT}/core/aws.sh"
# ═══════════════════════════════════════════════════════════════════════════════

# ── Guard : évite le double sourcing ───────────────────────────────────────────
[[ -n "${_PHALANX_AWS_LOADED:-}" ]] && return 0
declare -gr _PHALANX_AWS_LOADED=1

# ── Dépendances ────────────────────────────────────────────────────────────────
# shellcheck source=colors.sh
[[ -z "${_PHALANX_COLORS_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/colors.sh"
# shellcheck source=logger.sh
[[ -z "${_PHALANX_LOGGER_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/logger.sh"
# shellcheck source=validators.sh
[[ -z "${_PHALANX_VALIDATORS_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/validators.sh"
# shellcheck source=config.sh
[[ -z "${_PHALANX_CONFIG_LOADED:-}" ]] && source "${PHALANX_ROOT:-$(dirname "${BASH_SOURCE[0]}")/..}/core/config.sh"

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions internes || Internal Functions
# ═══════════════════════════════════════════════════════════════════════════════

# Construit les options AWS CLI communes || Builds common AWS CLI options
# Usage: opts=$(_phalanx_aws_opts)
_phalanx_aws_opts() {
    local opts=()
    
    [[ -n "${AWS_PROFILE:-}" ]] && opts+=(--profile "$AWS_PROFILE")
    [[ -n "${AWS_REGION:-}" ]] && opts+=(--region "$AWS_REGION")
    
    echo "${opts[*]}"
}

# Exécute une commande AWS avec gestion d'erreurs || Executes an AWS command with error handling
# Usage: _phalanx_aws_exec "commande" "args..."
_phalanx_aws_exec() {
    local cmd="$1"
    shift
    local opts
    opts=$(_phalanx_aws_opts)
    
    log_debug "AWS: ${cmd} ${*} ${opts}"
    
    # shellcheck disable=SC2086
    if aws "$cmd" "$@" $opts 2>&1; then
        return 0
    else
        log_error "AWS CLI failed: aws ${cmd} ${*}"
        return 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Validation AWS || AWS Validation
# ═══════════════════════════════════════════════════════════════════════════════

# Vérifie que AWS CLI est configuré et fonctionnel || Checks that AWS CLI is configured and functional
# Usage: phalanx_aws_check
# Vérifie que AWS CLI est configuré et fonctionnel || Checks that AWS CLI is configured and functional
# Usage: phalanx_aws_check
phalanx_aws_check() {
    log_debug "Vérification AWS CLI..."
    
    # Vérifie que aws est installé
    if ! command -v aws &>/dev/null; then
        log_error "AWS CLI non installé"
        log_info "Installation: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"
        return 1
    fi
    
    # Vérifie les credentials || Checks credentials
    local opts
    opts=$(_phalanx_aws_opts)
    local identity

    # shellcheck disable=SC2086
    if ! identity=$(aws sts get-caller-identity $opts --output json 2>/dev/null); then
        log_error "AWS CLI non configuré ou credentials invalides"
        log_info "Configuration: aws configure"
        return 1
    fi
    
    # Extrait les infos
    local account_id arn
    if command -v jq &>/dev/null; then
        account_id=$(echo "$identity" | jq -r '.Account')
        arn=$(echo "$identity" | jq -r '.Arn')
    else
        account_id=$(echo "$identity" | grep -o '"Account": "[^"]*"' | cut -d'"' -f4)
        arn=$(echo "$identity" | grep -o '"Arn": "[^"]*"' | cut -d'"' -f4)
    fi
    
    log_success "AWS CLI configuré"
    log_kv "Account" "$account_id"
    log_kv "Identity" "$arn"
    
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Détection IP Publique || Public IP Detection
# ═══════════════════════════════════════════════════════════════════════════════

# Récupère l'IP publique locale (multiple sources)
# Usage: ip=$(phalanx_get_public_ip)
phalanx_get_public_ip() {
    local ip=""
    local sources=(
        "https://checkip.amazonaws.com"
        "https://ipinfo.io/ip"
        "https://ifconfig.me"
        "https://api.ipify.org"
        "https://icanhazip.com"
    )
    
    for source in "${sources[@]}"; do
        ip=$(curl -s -f -m 5 "$source" 2>/dev/null | tr -d '[:space:]')
        if phalanx_validate_ipv4 "$ip"; then
            log_debug "IP publique détectée via ${source}: ${ip}"
            echo "$ip"
            return 0
        fi
    done
    
    log_error "Impossible de détecter l'IP publique"
    return 1
}

# ═══════════════════════════════════════════════════════════════════════════════
# EC2 Instances || EC2 Instances
# ═══════════════════════════════════════════════════════════════════════════════

# Liste les instances EC2 en cours d'exécution
# Usage: phalanx_ec2_list_running
phalanx_ec2_list_running() {
    log_debug "Liste des instances running..."
    
    local opts
    opts=$(_phalanx_aws_opts)
    
    # shellcheck disable=SC2086
    aws ec2 describe-instances $opts \
        --filters "Name=instance-state-name,Values=running" \
        --query 'Reservations[].Instances[].{ID:InstanceId,Name:Tags[?Key==`Name`].Value|[0],IP:PublicIpAddress,Type:InstanceType,State:State.Name}' \
        --output table 2>/dev/null
}

# Récupère l'ID d'instance par nom (tag Name) || Get instance ID by name (tag Name)
# Usage: id=$(phalanx_ec2_get_id_by_name "my-instance")
phalanx_ec2_get_id_by_name() {
    local name="$1"
    local opts
    opts=$(_phalanx_aws_opts)
    
    # shellcheck disable=SC2086
    aws ec2 describe-instances $opts \
        --filters "Name=tag:Name,Values=${name}" "Name=instance-state-name,Values=running" \
        --query 'Reservations[0].Instances[0].InstanceId' \
        --output text 2>/dev/null
}

# Récupère l'IP publique d'une instance || Get public IP of an instances
# Usage: ip=$(phalanx_ec2_get_public_ip "i-xxxxx")
phalanx_ec2_get_public_ip() {
    local instance_id="$1"
    local opts
    opts=$(_phalanx_aws_opts)
    
    if ! phalanx_validate_instance_id "$instance_id"; then
        log_error "Instance ID invalide: ${instance_id}"
        return 1
    fi
    
    # shellcheck disable=SC2086
    local ip
    ip=$(aws ec2 describe-instances $opts \
        --instance-ids "$instance_id" \
        --query 'Reservations[0].Instances[0].PublicIpAddress' \
        --output text 2>/dev/null)
    
    if [[ -z "$ip" || "$ip" == "None" || "$ip" == "null" ]]; then
        log_error "Pas d'IP publique pour: ${instance_id}"
        return 1
    fi
    
    echo "$ip"
}

# Récupère l'IP privée d'une instance || Get private IP of an instance
# Usage: ip=$(phalanx_ec2_get_private_ip "i-xxxxx")
phalanx_ec2_get_private_ip() {
    local instance_id="$1"
    local opts
    opts=$(_phalanx_aws_opts)
    
    # shellcheck disable=SC2086
    aws ec2 describe-instances $opts \
        --instance-ids "$instance_id" \
        --query 'Reservations[0].Instances[0].PrivateIpAddress' \
        --output text 2>/dev/null
}

# Récupère les Security Groups d'une instance || Get Security Groups of an instance
# Usage: sgs=$(phalanx_ec2_get_security_groups "i-xxxxx")
phalanx_ec2_get_security_groups() {
    local instance_id="$1"
    local opts
    opts=$(_phalanx_aws_opts)
    
    # shellcheck disable=SC2086
    aws ec2 describe-instances $opts \
        --instance-ids "$instance_id" \
        --query 'Reservations[0].Instances[0].SecurityGroups[].GroupId' \
        --output text 2>/dev/null
}

# Résout l'instance cible (ID direct ou par nom) || Resolves the target instance (direct ID or by name)
# Usage: id=$(phalanx_ec2_resolve_instance)
phalanx_ec2_resolve_instance() {
    local target_id=""
    
    # Priorité 1: ID direct
    if [[ -n "${AWS_INSTANCE_ID:-}" ]]; then
        if phalanx_validate_instance_id "$AWS_INSTANCE_ID"; then
            target_id="$AWS_INSTANCE_ID"
            log_debug "Instance ID direct: ${target_id}"
        fi
    fi
    
    # Priorité 2: Par nom
    if [[ -z "$target_id" && -n "${AWS_INSTANCE_NAME:-}" ]]; then
        target_id=$(phalanx_ec2_get_id_by_name "$AWS_INSTANCE_NAME")
        if [[ -n "$target_id" && "$target_id" != "None" ]]; then
            log_debug "Instance trouvée par nom '${AWS_INSTANCE_NAME}': ${target_id}"
        else
            target_id=""
        fi
    fi
    
    # Priorité 3: Unique instance running || Unique running instance
    if [[ -z "$target_id" ]]; then
        local opts
        opts=$(_phalanx_aws_opts)
        
        # shellcheck disable=SC2086
        local instances
        instances=$(aws ec2 describe-instances $opts \
            --filters "Name=instance-state-name,Values=running" \
            --query 'Reservations[].Instances[].InstanceId' \
            --output text 2>/dev/null)
        
        local count
        count=$(echo "$instances" | wc -w)
        
        if (( count == 1 )); then
            target_id="$instances"
            log_debug "Unique instance running: ${target_id}"
        elif (( count > 1 )); then
            log_warn "Plusieurs instances running, spécifiez AWS_INSTANCE_ID ou AWS_INSTANCE_NAME"
            # Prend la première par défaut
            target_id=$(echo "$instances" | awk '{print $1}')
            log_debug "Première instance sélectionnée: ${target_id}"
        fi
    fi
    
    if [[ -z "$target_id" || "$target_id" == "None" ]]; then
        log_error "Aucune instance EC2 trouvée"
        return 1
    fi
    
    echo "$target_id"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Security Groups
# ═══════════════════════════════════════════════════════════════════════════════

# Autorise une IP dans un Security Group (SSH) || Authorizes an IP in a Security Group (SSH)
# Usage: phalanx_sg_authorize_ssh "sg-xxxxx" "1.2.3.4/32" [port]
phalanx_sg_authorize_ssh() {
    local sg_id="$1"
    local cidr="$2"
    local port="${3:-22}"
    local opts
    opts=$(_phalanx_aws_opts)
    
    # Validation
    if ! phalanx_validate_sg_id "$sg_id"; then
        log_error "Security Group ID invalide: ${sg_id}"
        return 1
    fi
    
    if ! phalanx_validate_cidr "$cidr"; then
        log_error "CIDR invalide: ${cidr}"
        return 1
    fi
    
    log_info "Autorisation SSH: ${cidr} → ${sg_id}:${port}"
    
    # shellcheck disable=SC2086
    local result
    result=$(aws ec2 authorize-security-group-ingress $opts \
        --group-id "$sg_id" \
        --protocol tcp \
        --port "$port" \
        --cidr "$cidr" 2>&1)
    
    if [[ $? -eq 0 ]]; then
        log_success "Règle ajoutée: ${cidr} → port ${port}"
        return 0
    elif echo "$result" | grep -q "InvalidPermission.Duplicate"; then
        log_warn "Règle déjà existante: ${cidr}"
        return 0
    else
        log_error "Échec de l'autorisation: ${result}"
        return 1
    fi
}

# Révoque une IP d'un Security Group (SSH) || Revokes an IP from a Security Group (SSH)
# Usage: phalanx_sg_revoke_ssh "sg-xxxxx" "1.2.3.4/32" [port]
phalanx_sg_revoke_ssh() {
    local sg_id="$1"
    local cidr="$2"
    local port="${3:-22}"
    local opts
    opts=$(_phalanx_aws_opts)
    
    log_info "Révocation SSH: ${cidr} ← ${sg_id}:${port}"
    
    # shellcheck disable=SC2086
    local result
    result=$(aws ec2 revoke-security-group-ingress $opts \
        --group-id "$sg_id" \
        --protocol tcp \
        --port "$port" \
        --cidr "$cidr" 2>&1)
    
    if [[ $? -eq 0 ]]; then
        log_success "Règle révoquée: ${cidr}"
        return 0
    elif echo "$result" | grep -q "InvalidPermission.NotFound"; then
        log_warn "Règle non trouvée: ${cidr}"
        return 0
    else
        log_error "Échec de la révocation: ${result}"
        return 1
    fi
}

# Liste les règles d'un Security Group || Lists rules of a Security Group
# Usage: phalanx_sg_list_rules "sg-xxxxx"
phalanx_sg_list_rules() {
    local sg_id="$1"
    local opts
    opts=$(_phalanx_aws_opts)
    
    # shellcheck disable=SC2086
    aws ec2 describe-security-groups $opts \
        --group-ids "$sg_id" \
        --query 'SecurityGroups[0].IpPermissions[].{Protocol:IpProtocol,FromPort:FromPort,ToPort:ToPort,Sources:IpRanges[].CidrIp}' \
        --output table 2>/dev/null
}

# Résout le Security Group cible || Resolves the target Security Group
# Usage: sg_id=$(phalanx_sg_resolve)
phalanx_sg_resolve() {
    local sg_id=""
    
    # Priorité 1: ID direct
    if [[ -n "${AWS_SG_ID:-}" ]]; then
        if phalanx_validate_sg_id "$AWS_SG_ID"; then
            sg_id="$AWS_SG_ID"
        fi
    fi
    
    # Priorité 2: Depuis l'instance || From the instance
    if [[ -z "$sg_id" ]]; then
        local instance_id
        instance_id=$(phalanx_ec2_resolve_instance 2>/dev/null)
        if [[ -n "$instance_id" ]]; then
            sg_id=$(phalanx_ec2_get_security_groups "$instance_id" | awk '{print $1}')
        fi
    fi
    
    if [[ -z "$sg_id" ]]; then
        log_error "Aucun Security Group trouvé"
        return 1
    fi
    
    echo "$sg_id"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Opérations SSH combinées || Combined SSH Operations
# ═══════════════════════════════════════════════════════════════════════════════

# Autorise l'IP publique locale et retourne les infos de connexion || Authorizes the local public IP and returns connection info
# Usage: eval $(phalanx_aws_prepare_ssh)
phalanx_aws_prepare_ssh() {
    local my_ip my_cidr instance_id sg_id instance_ip
    
    # Récupère l'IP publique || Retrieves public IP
    my_ip=$(phalanx_get_public_ip) || return 1
    my_cidr="${my_ip}/32"
    
    # Résout l'instance || Resolves the instance
    instance_id=$(phalanx_ec2_resolve_instance) || return 1
    
    # Récupère l'IP de l'instance || Retrieves instance IP
    instance_ip=$(phalanx_ec2_get_public_ip "$instance_id") || return 1
    
    # Résout le Security Group || Resolves the Security Group
    sg_id=$(phalanx_sg_resolve) || return 1
    
    # Autorise l'IP || Authorizes the IP
    phalanx_sg_authorize_ssh "$sg_id" "$my_cidr" "${AWS_SSH_PORT:-22}" || return 1
    
    # Sauvegarde dans l'état pour le cleanup || Saves in state for cleanup
    phalanx_state_set "last_authorized_cidr" "$my_cidr"
    phalanx_state_set "last_sg_id" "$sg_id"
    phalanx_state_set "last_ssh_port" "${AWS_SSH_PORT:-22}"
    
    # Retourne les variables || Returns variables
    echo "PHALANX_SSH_IP='${instance_ip}'"
    echo "PHALANX_SSH_USER='${AWS_SSH_USER:-ec2-user}'"
    echo "PHALANX_SSH_PORT='${AWS_SSH_PORT:-22}'"
    echo "PHALANX_SSH_KEY='${AWS_KEY_PATH}'"
    echo "PHALANX_MY_CIDR='${my_cidr}'"
    echo "PHALANX_SG_ID='${sg_id}'"
    echo "PHALANX_INSTANCE_ID='${instance_id}'"
}

# Révoque l'IP précédemment autorisée || Revokes the previously authorized IP
# Usage: phalanx_aws_cleanup_ssh
phalanx_aws_cleanup_ssh() {
    local cidr sg_id port
    
    cidr=$(phalanx_state_get "last_authorized_cidr")
    sg_id=$(phalanx_state_get "last_sg_id")
    port=$(phalanx_state_get "last_ssh_port" "22")
    
    if [[ -n "$cidr" && -n "$sg_id" ]]; then
        phalanx_sg_revoke_ssh "$sg_id" "$cidr" "$port"
        
        # Nettoie l'état || Cleans up the state
        phalanx_state_delete "last_authorized_cidr"
        phalanx_state_delete "last_sg_id"
        phalanx_state_delete "last_ssh_port"
    else
        log_debug "Aucune règle SSH à nettoyer"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# IMDS (Instance Metadata Service) || IMDS (Instance Metadata Service)
# ═══════════════════════════════════════════════════════════════════════════════

# Requête IMDS sécurisée (IMDSv2 avec fallback v1) || Secure IMDS query (IMDSv2 with v1 fallback)
# Usage: value=$(phalanx_imds_query "/latest/meta-data/instance-id")
phalanx_imds_query() {
    local endpoint="$1"
    local imds_url="http://169.254.169.254"
    local token=""
    local result=""
    
    # Tentative IMDSv2 || Attempt IMDSv2
    token=$(curl -s -f -X PUT \
        -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" \
        -m 2 "${imds_url}/latest/api/token" 2>/dev/null) || true
    
    if [[ -n "$token" ]]; then
        result=$(curl -s -f \
            -H "X-aws-ec2-metadata-token: ${token}" \
            -m 2 "${imds_url}${endpoint}" 2>/dev/null) || true
    fi
    
    # Fallback IMDSv1
    if [[ -z "$result" ]]; then
        result=$(curl -s -f -m 2 "${imds_url}${endpoint}" 2>/dev/null) || true
    fi
    
    echo "$result"
}

# Vérifie si on est sur une instance EC2 || Checks if running on an EC2 instance
# Usage: phalanx_is_ec2_instance
phalanx_is_ec2_instance() {
    local instance_id
    instance_id=$(phalanx_imds_query "/latest/meta-data/instance-id")
    
    if [[ -n "$instance_id" && "$instance_id" =~ ^i- ]]; then
        return 0
    fi
    
    # Fallback: vérifie le vendor DMI || Fallback: checks DMI vendor
    if [[ -f /sys/class/dmi/id/sys_vendor ]]; then
        local vendor
        vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)
        [[ "$vendor" == "Amazon EC2" ]] && return 0
    fi
    
    return 1
}

# ═══════════════════════════════════════════════════════════════════════════════
# Export pour sous-shells || Export for subshells
# ═══════════════════════════════════════════════════════════════════════════════
export -f phalanx_aws_check phalanx_get_public_ip
export -f phalanx_ec2_list_running phalanx_ec2_get_id_by_name
export -f phalanx_ec2_get_public_ip phalanx_ec2_get_private_ip
export -f phalanx_ec2_get_security_groups phalanx_ec2_resolve_instance
export -f phalanx_sg_authorize_ssh phalanx_sg_revoke_ssh phalanx_sg_list_rules phalanx_sg_resolve
export -f phalanx_aws_prepare_ssh phalanx_aws_cleanup_ssh
export -f phalanx_imds_query phalanx_is_ec2_instance

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: aws.sh
# ═══════════════════════════════════════════════════════════════════════════════

