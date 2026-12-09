#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🛡️ PHALANX Installer
# ═══════════════════════════════════════════════════════════════════════════════
# Script d'installation automatique pour PHALANX
# Usage: git clone https://github.com/subilmondesir/phalanx && cd phalanx && less install.sh && sudo ./install.sh --local   (pas de « curl | bash » : relire avant d'exécuter)
#    ou: ./install.sh [options]
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# ═══════════════════════════════════════════════════════════════════════════════
# Configuration
# ═══════════════════════════════════════════════════════════════════════════════

VERSION="0.1.0"
REPO_URL="https://github.com/subilmondesir/phalanx"
INSTALL_DIR="${INSTALL_DIR:-/usr/local/share/phalanx}"
BIN_DIR="${BIN_DIR:-/usr/local/bin}"
MAN_DIR="${MAN_DIR:-/usr/local/share/man/man1}"

# Couleurs
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
BLUE=$'\033[0;34m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
DIM=$'\033[2m'
RST=$'\033[0m'

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions utilitaires
# ═══════════════════════════════════════════════════════════════════════════════

print_banner() {
    echo ""
    echo "${CYAN}╔═══════════════════════════════════════════════════════════════════════════════╗${RST}"
    echo "${CYAN}║${RST}              ${BOLD}🛡️ PHALANX Installer v${VERSION}${RST}                                 ${CYAN}║${RST}"
    echo "${CYAN}║${RST}              ${DIM}Audit et durcissement Linux          ${RST}                          ${CYAN}║${RST}"
    echo "${CYAN}╚═══════════════════════════════════════════════════════════════════════════════╝${RST}"
    echo ""
}

log_info() {
    echo "${BLUE}ℹ${RST} $1"
}

log_success() {
    echo "${GREEN}✓${RST} $1"
}

log_warn() {
    echo "${YELLOW}⚠${RST} $1"
}

log_error() {
    echo "${RED}✗${RST} $1" >&2
}

log_step() {
    echo ""
    echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RST}"
    echo "${BOLD}▶ $1${RST}"
    echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RST}"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "Ce script nécessite les droits root"
        log_info "Relancez avec: sudo $0"
        exit 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Vérification des prérequis
# ═══════════════════════════════════════════════════════════════════════════════

check_prerequisites() {
    log_step "Vérification des prérequis"
    
    local missing=()
    
    # Bash version
    local bash_major="${BASH_VERSION%%.*}"
    if (( bash_major < 4 )); then
        log_error "Bash 4.0+ requis (version actuelle: ${BASH_VERSION})"
        exit 1
    fi
    log_success "Bash ${BASH_VERSION}"
    
    # Commandes requises
    local required_cmds=("curl" "tar" "chmod")
    for cmd in "${required_cmds[@]}"; do
        if command -v "$cmd" &>/dev/null; then
            log_success "$cmd disponible"
        else
            missing+=("$cmd")
        fi
    done
    
    # Commandes recommandées
    local recommended_cmds=("aws" "jq" "ssh" "sshfs")
    for cmd in "${recommended_cmds[@]}"; do
        if command -v "$cmd" &>/dev/null; then
            log_success "$cmd disponible"
        else
            log_warn "$cmd non trouvé (recommandé)"
        fi
    done
    
    if (( ${#missing[@]} > 0 )); then
        log_error "Commandes manquantes: ${missing[*]}"
        exit 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Installation
# ═══════════════════════════════════════════════════════════════════════════════

install_phalanx() {
    log_step "Installation de PHALANX"
    
    local install_method="$1"
    
    # Crée les répertoires
    log_info "Création des répertoires..."
    mkdir -p "$INSTALL_DIR"
    mkdir -p "$BIN_DIR"
    mkdir -p "$MAN_DIR" 2>/dev/null || true
    
    case "$install_method" in
        local)
            # Installation depuis le répertoire local
            local script_dir
            script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
            
            log_info "Installation depuis: ${script_dir}"
            
            # Copie les fichiers
            cp -r "${script_dir}/core" "$INSTALL_DIR/"
            cp -r "${script_dir}/commands" "$INSTALL_DIR/"
            cp -r "${script_dir}/config" "$INSTALL_DIR/"
            cp "${script_dir}/phalanx" "$INSTALL_DIR/"
            
            # Documentation
            if [[ -d "${script_dir}/docs" ]]; then
                cp -r "${script_dir}/docs" "$INSTALL_DIR/"
            fi
            ;;
            
        remote)
            # Installation depuis GitHub
            local tmp_dir
            tmp_dir=$(mktemp -d)
            trap "rm -rf $tmp_dir" EXIT
            
            log_info "Téléchargement depuis GitHub..."
            curl -fsSL "${REPO_URL}/archive/refs/tags/v${VERSION}.tar.gz" -o "${tmp_dir}/phalanx.tar.gz"
            
            log_info "Extraction..."
            tar -xzf "${tmp_dir}/phalanx.tar.gz" -C "$tmp_dir"
            
            # Copie les fichiers
            cp -r "${tmp_dir}"/phalanx-*/core "$INSTALL_DIR/"
            cp -r "${tmp_dir}"/phalanx-*/commands "$INSTALL_DIR/"
            cp -r "${tmp_dir}"/phalanx-*/config "$INSTALL_DIR/"
            cp "${tmp_dir}"/phalanx-*/phalanx "$INSTALL_DIR/"
            
            if [[ -d "${tmp_dir}/phalanx-*/docs" ]]; then
                cp -r "${tmp_dir}"/phalanx-*/docs "$INSTALL_DIR/"
            fi
            ;;
    esac
    
    log_success "Fichiers installés dans: ${INSTALL_DIR}"
    
    # Permissions
    log_info "Configuration des permissions..."
    chmod 755 "$INSTALL_DIR"
    chmod 755 "${INSTALL_DIR}/phalanx"
    chmod 755 "${INSTALL_DIR}"/core/*.sh
    chmod 755 "${INSTALL_DIR}"/commands/*.sh
    
    log_success "Permissions configurées"
    
    # Lien symbolique
    log_info "Création du lien symbolique..."
    ln -sf "${INSTALL_DIR}/phalanx" "${BIN_DIR}/phalanx"
    log_success "Lien créé: ${BIN_DIR}/phalanx"
    
    # Man page
    if [[ -f "${INSTALL_DIR}/docs/phalanx.1" ]]; then
        log_info "Installation de la page de manuel..."
        cp "${INSTALL_DIR}/docs/phalanx.1" "$MAN_DIR/" 2>/dev/null || true
        mandb 2>/dev/null || true
        log_success "Man page installée"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Configuration initiale
# ═══════════════════════════════════════════════════════════════════════════════

setup_config() {
    log_step "Configuration initiale"
    
    local user_home="${SUDO_USER:+/home/$SUDO_USER}"
    user_home="${user_home:-$HOME}"
    local config_file="${user_home}/.phalanx.env"
    
    if [[ -f "$config_file" ]]; then
        log_warn "Configuration existante: ${config_file}"
        log_info "Préservée (pas de modification)"
    else
        log_info "Création du template de configuration..."
        
        if [[ -f "${INSTALL_DIR}/config/.phalanx.env.example" ]]; then
            cp "${INSTALL_DIR}/config/.phalanx.env.example" "$config_file"
            
            # Fixe le propriétaire si sudo
            if [[ -n "${SUDO_USER:-}" ]]; then
                chown "$SUDO_USER:$SUDO_USER" "$config_file"
            fi
            
            chmod 600 "$config_file"
            log_success "Configuration créée: ${config_file}"
        fi
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Vérification de l'installation
# ═══════════════════════════════════════════════════════════════════════════════

verify_installation() {
    log_step "Vérification de l'installation"
    
    # Test d'exécution
    if command -v phalanx &>/dev/null; then
        log_success "phalanx accessible dans le PATH"
    else
        log_warn "phalanx non trouvé dans le PATH"
        log_info "Ajoutez ${BIN_DIR} à votre PATH"
    fi
    
    # Test --version
    local version_output
    if version_output=$("${BIN_DIR}/phalanx" --version 2>&1); then
        log_success "Version: ${version_output}"
    else
        log_error "Échec de l'exécution"
        return 1
    fi
    
    # Test --help
    if "${BIN_DIR}/phalanx" --help &>/dev/null; then
        log_success "Aide disponible"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Désinstallation
# ═══════════════════════════════════════════════════════════════════════════════

uninstall_phalanx() {
    log_step "Désinstallation de PHALANX"
    
    # Supprime le lien symbolique
    if [[ -L "${BIN_DIR}/phalanx" ]]; then
        rm -f "${BIN_DIR}/phalanx"
        log_success "Lien symbolique supprimé"
    fi
    
    # Supprime le répertoire d'installation
    if [[ -d "$INSTALL_DIR" ]]; then
        rm -rf "$INSTALL_DIR"
        log_success "Répertoire d'installation supprimé: ${INSTALL_DIR}"
    fi
    
    # Supprime la man page
    if [[ -f "${MAN_DIR}/phalanx.1" ]]; then
        rm -f "${MAN_DIR}/phalanx.1"
        mandb 2>/dev/null || true
        log_success "Man page supprimée"
    fi
    
    log_info "Configuration préservée dans ~/.phalanx.env"
    log_success "PHALANX désinstallé"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Aide
# ═══════════════════════════════════════════════════════════════════════════════

print_usage() {
    cat << EOF
${BOLD}PHALANX Installer${RST}

${BOLD}Usage:${RST}
    $0 [options]

${BOLD}Options:${RST}
    ${CYAN}--local${RST}           Installe depuis le répertoire courant
    ${CYAN}--remote${RST}          Installe depuis GitHub (défaut)
    ${CYAN}--uninstall${RST}       Désinstalle PHALANX
    ${CYAN}--prefix DIR${RST}      Répertoire d'installation (défaut: /usr/local)
    ${CYAN}--help${RST}            Affiche cette aide

${BOLD}Variables d'environnement:${RST}
    ${CYAN}INSTALL_DIR${RST}       Répertoire d'installation
    ${CYAN}BIN_DIR${RST}           Répertoire des binaires
    ${CYAN}MAN_DIR${RST}           Répertoire des pages de manuel

${BOLD}Exemples:${RST}
    # Installation standard
    sudo $0

    # Installation locale (depuis un clone git)
    sudo $0 --local

    # Installation dans un préfixe personnalisé
    sudo INSTALL_DIR=/opt/phalanx BIN_DIR=/opt/bin $0

    # Désinstallation
    sudo $0 --uninstall

EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Résumé final
# ═══════════════════════════════════════════════════════════════════════════════

print_summary() {
    echo ""
    echo "${CYAN}╔═══════════════════════════════════════════════════════════════════════════════╗${RST}"
    echo "${CYAN}║${RST}                    ${GREEN}${BOLD}✓ Installation terminée !${RST}                               ${CYAN}║${RST}"
    echo "${CYAN}╚═══════════════════════════════════════════════════════════════════════════════╝${RST}"
    echo ""
    echo "  ${BOLD}Premiers pas:${RST}"
    echo ""
    echo "  1. ${DIM}Configurez PHALANX:${RST}"
    echo "     ${CYAN}nano ~/.phalanx.env${RST}"
    echo ""
    echo "  2. ${DIM}Vérifiez le statut:${RST}"
    echo "     ${CYAN}phalanx status${RST}"
    echo ""
    echo "  3. ${DIM}Consultez l'aide:${RST}"
    echo "     ${CYAN}phalanx --help${RST}"
    echo ""
    echo "  ${BOLD}Documentation:${RST} ${BLUE}${REPO_URL}${RST}"
    echo ""
}

# ═══════════════════════════════════════════════════════════════════════════════
# Main
# ═══════════════════════════════════════════════════════════════════════════════

main() {
    local install_method="local"  # Défaut à local si le script existe localement
    local do_uninstall=false
    
    # Vérifie si on est dans le repo
    if [[ ! -f "$(dirname "${BASH_SOURCE[0]}")/phalanx" ]]; then
        install_method="remote"
    fi
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --help|-h)
                print_usage
                exit 0
                ;;
            --local)
                install_method="local"
                shift
                ;;
            --remote)
                install_method="remote"
                shift
                ;;
            --uninstall)
                do_uninstall=true
                shift
                ;;
            --prefix)
                INSTALL_DIR="$2/share/phalanx"
                BIN_DIR="$2/bin"
                MAN_DIR="$2/share/man/man1"
                shift 2
                ;;
            *)
                log_error "Option inconnue: $1"
                print_usage
                exit 1
                ;;
        esac
    done
    
    print_banner
    
    # Vérifie les droits root
    check_root
    
    if [[ "$do_uninstall" == "true" ]]; then
        uninstall_phalanx
        exit 0
    fi
    
    # Installation
    check_prerequisites
    install_phalanx "$install_method"
    setup_config
    verify_installation
    print_summary
}

main "$@"
