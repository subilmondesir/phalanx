#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🔓 PHALANX Command :: disconnect.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Révocation des règles SSH du Security Group
# Usage: phalanx disconnect [options]
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail
IFS=$'\n\t'

# ── Guard : évite l'exécution directe ──────────────────────────────────────────
if [[ -z "${PHALANX_ROOT:-}" ]]; then
    echo "Ce script doit être exécuté via 'phalanx disconnect'" >&2
    exit 1
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Aide de la commande
# ═══════════════════════════════════════════════════════════════════════════════

_disconnect_help() {
    cat << EOF
${STY_BOLD}PHALANX DISCONNECT${RST} — Révocation des règles SSH

${STY_BOLD}USAGE${RST}
    phalanx disconnect [options]

${STY_BOLD}DESCRIPTION${RST}
    Révoque les règles SSH précédemment autorisées dans le Security Group.
    
    Par défaut, révoque l'IP qui a été autorisée lors de la dernière
    connexion avec 'phalanx connect'.

${STY_BOLD}OPTIONS${RST}
    ${PHALANX_AZURE}--ip CIDR${RST}            IP/CIDR spécifique à révoquer
    ${PHALANX_AZURE}--sg ID${RST}              Security Group ID
    ${PHALANX_AZURE}--port PORT${RST}          Port SSH (défaut: 22)
    ${PHALANX_AZURE}--all${RST}                Révoque toutes les règles SSH /32
    ${PHALANX_AZURE}--force${RST}              Force sans confirmation
    ${PHALANX_AZURE}-h, --help${RST}           Affiche cette aide

${STY_BOLD}EXEMPLES${RST}
    ${PHALANX_SLATE}# Révoque la dernière IP autorisée${RST}
    phalanx disconnect

    ${PHALANX_SLATE}# Révoque une IP spécifique${RST}
    phalanx disconnect --ip 203.0.113.42/32

    ${PHALANX_SLATE}# Révoque toutes les règles SSH /32${RST}
    phalanx disconnect --all --force

EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonction principale
# ═══════════════════════════════════════════════════════════════════════════════

phalanx_cmd_disconnect() {
    local specific_ip=""
    local specific_sg=""
    local specific_port=""
    local revoke_all=false
    local force=false
    
    # ── Parse des arguments ────────────────────────────────────────────────────
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                _disconnect_help
                return 0
                ;;
            --ip)
                specific_ip="$2"
                shift 2
                ;;
            --sg)
                specific_sg="$2"
                shift 2
                ;;
            --port)
                specific_port="$2"
                shift 2
                ;;
            --all)
                revoke_all=true
                shift
                ;;
            --force)
                force=true
                shift
                ;;
            *)
                log_error "Option inconnue: $1"
                _disconnect_help
                return 1
                ;;
        esac
    done
    
    # ── Affichage header ───────────────────────────────────────────────────────
    phalanx_header
    
    phalanx_section "Révocation SSH"
    
    # ══════════════════════════════════════════════════════════════════════════
    # Mode: Révocation de toutes les règles /32
    # ══════════════════════════════════════════════════════════════════════════
    if [[ "$revoke_all" == "true" ]]; then
        log_info "Mode: Révocation de toutes les règles SSH /32"
        
        # Détermine le Security Group
        local target_sg="${specific_sg:-}"
        if [[ -z "$target_sg" ]]; then
            target_sg=$(phalanx_state_get "last_sg_id" "")
        fi
        if [[ -z "$target_sg" ]]; then
            target_sg="${AWS_SG_ID:-}"
        fi
        if [[ -z "$target_sg" ]]; then
            target_sg=$(phalanx_sg_resolve 2>/dev/null)
        fi
        
        if [[ -z "$target_sg" ]]; then
            log_error "Aucun Security Group spécifié ou détecté"
            log_info "Utilisez --sg ID pour spécifier"
            return 1
        fi
        
        log_kv "Security Group" "$target_sg"
        
        # Récupère toutes les règles SSH /32
        local port="${specific_port:-22}"
        local opts
        opts=$(_phalanx_aws_opts 2>/dev/null || echo "")
        
        # shellcheck disable=SC2086
        local rules
        rules=$(aws ec2 describe-security-groups $opts \
            --group-ids "$target_sg" \
            --query "SecurityGroups[0].IpPermissions[?FromPort==\`${port}\` && ToPort==\`${port}\`].IpRanges[].CidrIp" \
            --output text 2>/dev/null | tr '\t' '\n' | grep '/32' || echo "")
        
        if [[ -z "$rules" ]]; then
            log_info "Aucune règle SSH /32 trouvée sur le port ${port}"
            return 0
        fi
        
        # Compte les règles
        local rule_count
        rule_count=$(echo "$rules" | wc -l)
        log_warn "${rule_count} règle(s) /32 trouvée(s) sur le port ${port}"
        
        # Confirmation
        if [[ "$force" != "true" ]]; then
            echo ""
            echo -e "${PHALANX_BRONZE}Règles à révoquer:${RST}"
            echo "$rules" | while read -r cidr; do
                echo -e "  ${PHALANX_SLATE}•${RST} ${cidr}"
            done
            echo ""
            read -rp "Confirmer la révocation ? (y/N) " confirm
            if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
                log_info "Opération annulée"
                return 0
            fi
        fi
        
        # Révoque chaque règle
        local revoked=0
        local failed=0
        echo "$rules" | while read -r cidr; do
            if [[ -n "$cidr" ]]; then
                if phalanx_sg_revoke_ssh "$target_sg" "$cidr" "$port"; then
                    ((revoked++))
                else
                    ((failed++))
                fi
            fi
        done
        
        log_success "Révocation terminée"
        
        # Nettoie l'état
        phalanx_state_delete "last_authorized_cidr"
        phalanx_state_delete "last_sg_id"
        phalanx_state_delete "last_ssh_port"
        
        return 0
    fi
    
    # ══════════════════════════════════════════════════════════════════════════
    # Mode: Révocation d'une IP spécifique ou de la dernière autorisée
    # ══════════════════════════════════════════════════════════════════════════
    
    local target_cidr=""
    local target_sg=""
    local target_port=""
    
    # Détermine l'IP à révoquer
    if [[ -n "$specific_ip" ]]; then
        # IP spécifiée en argument
        target_cidr="$specific_ip"
        
        # Valide le format
        if ! phalanx_validate_cidr "$target_cidr"; then
            # Peut-être juste une IP sans /32
            if phalanx_validate_ipv4 "$target_cidr"; then
                target_cidr="${target_cidr}/32"
            else
                log_error "Format IP/CIDR invalide: ${specific_ip}"
                return 1
            fi
        fi
    else
        # Récupère depuis l'état
        target_cidr=$(phalanx_state_get "last_authorized_cidr" "")
    fi
    
    if [[ -z "$target_cidr" ]]; then
        log_info "Aucune IP à révoquer"
        log_info "Utilisez --ip CIDR pour spécifier une IP"
        return 0
    fi
    
    # Détermine le Security Group
    if [[ -n "$specific_sg" ]]; then
        target_sg="$specific_sg"
    else
        target_sg=$(phalanx_state_get "last_sg_id" "")
    fi
    
    if [[ -z "$target_sg" ]]; then
        target_sg="${AWS_SG_ID:-}"
    fi
    
    if [[ -z "$target_sg" ]]; then
        target_sg=$(phalanx_sg_resolve 2>/dev/null) || {
            log_error "Aucun Security Group trouvé"
            log_info "Utilisez --sg ID pour spécifier"
            return 1
        }
    fi
    
    # Détermine le port
    if [[ -n "$specific_port" ]]; then
        target_port="$specific_port"
    else
        target_port=$(phalanx_state_get "last_ssh_port" "22")
    fi
    
    # Affiche les informations
    log_kv "IP/CIDR" "$target_cidr"
    log_kv "Security Group" "$target_sg"
    log_kv "Port" "$target_port"
    
    # Confirmation si pas de force
    if [[ "$force" != "true" && -z "$specific_ip" ]]; then
        echo ""
        read -rp "Confirmer la révocation ? (Y/n) " confirm
        if [[ "$confirm" =~ ^[Nn]$ ]]; then
            log_info "Opération annulée"
            return 0
        fi
    fi
    
    # Révoque la règle
    echo ""
    if phalanx_sg_revoke_ssh "$target_sg" "$target_cidr" "$target_port"; then
        # Nettoie l'état si c'était la dernière IP autorisée
        local last_cidr
        last_cidr=$(phalanx_state_get "last_authorized_cidr" "")
        if [[ "$last_cidr" == "$target_cidr" ]]; then
            phalanx_state_delete "last_authorized_cidr"
            phalanx_state_delete "last_sg_id"
            phalanx_state_delete "last_ssh_port"
        fi
        
        echo ""
        log_success "Accès SSH fermé pour ${target_cidr}"
        return 0
    else
        log_error "Échec de la révocation"
        return 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# EOF :: disconnect.sh
# ═══════════════════════════════════════════════════════════════════════════════
