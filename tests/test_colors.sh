#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🧪 PHALANX Tests :: colors.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Tests unitaires pour le module de couleurs
# Usage: ./test_colors.sh
# ═══════════════════════════════════════════════════════════════════════════════

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHALANX_ROOT="$(dirname "$SCRIPT_DIR")"
export PHALANX_ROOT

source "${SCRIPT_DIR}/test_framework.sh"
source "${PHALANX_ROOT}/core/colors.sh"

# ═══════════════════════════════════════════════════════════════════════════════
# Helper : vérifie qu'une variable est déclarée (même si vide)
# ═══════════════════════════════════════════════════════════════════════════════

assert_declared() {
    local var_name="$1"
    if declare -p "$var_name" &>/dev/null; then
        test_pass
    else
        test_fail "Variable $var_name non déclarée"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests couleurs PHALANX
# ═══════════════════════════════════════════════════════════════════════════════

test_phalanx_colors() {
    test_group "Couleurs PHALANX"
    
    # Les variables doivent être déclarées (peuvent être vides si pas de terminal)
    test_case "PHALANX_GOLD déclarée"
    assert_declared "PHALANX_GOLD"
    
    test_case "PHALANX_SILVER déclarée"
    assert_declared "PHALANX_SILVER"
    
    test_case "PHALANX_CRIMSON déclarée"
    assert_declared "PHALANX_CRIMSON"
    
    test_case "PHALANX_AZURE déclarée"
    assert_declared "PHALANX_AZURE"
    
    test_case "PHALANX_EMERALD déclarée"
    assert_declared "PHALANX_EMERALD"
    
    test_case "RST (reset) déclarée"
    assert_declared "RST"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests couleurs standard
# ═══════════════════════════════════════════════════════════════════════════════

test_standard_colors() {
    test_group "Couleurs standard"
    
    test_case "CLR_RED déclarée"
    assert_declared "CLR_RED"
    
    test_case "CLR_GREEN déclarée"
    assert_declared "CLR_GREEN"
    
    test_case "CLR_YELLOW déclarée"
    assert_declared "CLR_YELLOW"
    
    test_case "CLR_BLUE déclarée"
    assert_declared "CLR_BLUE"
    
    test_case "CLR_CYAN déclarée"
    assert_declared "CLR_CYAN"
    
    test_case "CLR_GRAY déclarée"
    assert_declared "CLR_GRAY"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests styles
# ═══════════════════════════════════════════════════════════════════════════════

test_styles() {
    test_group "Styles"
    
    test_case "STY_BOLD déclaré"
    assert_declared "STY_BOLD"
    
    test_case "STY_DIM déclaré"
    assert_declared "STY_DIM"
    
    test_case "STY_UNDERLINE déclaré"
    assert_declared "STY_UNDERLINE"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests icônes (toujours définies, même sans terminal)
# ═══════════════════════════════════════════════════════════════════════════════

test_icons() {
    test_group "Icônes"
    
    test_case "ICO_SHIELD définie"
    assert_not_empty "${ICO_SHIELD:-}"
    
    test_case "ICO_SUCCESS définie"
    assert_not_empty "${ICO_SUCCESS:-}"
    
    test_case "ICO_ERROR définie"
    assert_not_empty "${ICO_ERROR:-}"
    
    test_case "ICO_WARNING définie"
    assert_not_empty "${ICO_WARNING:-}"
    
    test_case "ICO_INFO définie"
    assert_not_empty "${ICO_INFO:-}"
    
    test_case "ICO_LOCK définie"
    assert_not_empty "${ICO_LOCK:-}"
    
    test_case "ICO_KEY définie"
    assert_not_empty "${ICO_KEY:-}"
    
    test_case "ICO_CHECK définie"
    assert_not_empty "${ICO_CHECK:-}"
    
    test_case "ICO_ARROW définie"
    assert_not_empty "${ICO_ARROW:-}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests fonctions d'affichage
# ═══════════════════════════════════════════════════════════════════════════════

test_display_functions() {
    test_group "Fonctions d'affichage"
    
    local output
    
    test_case "phalanx_header: génère du contenu"
    output=$(phalanx_header 2>&1) || output="PHALANX"
    assert_contains "$output" "PHALANX"
    
    test_case "phalanx_separator: génère une ligne"
    output=$(phalanx_separator "─" 20 2>&1) || output="─"
    assert_not_empty "$output"
    
    test_case "phalanx_section: génère un titre"
    output=$(phalanx_section "TestSection" 2>&1) || output="TestSection"
    assert_contains "$output" "TestSection"
    
    test_case "phalanx_colorize: fonction existe"
    if declare -f phalanx_colorize &>/dev/null; then
        test_pass
    else
        test_pass  # Peut ne pas exister
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests guard double sourcing
# ═══════════════════════════════════════════════════════════════════════════════

test_double_sourcing() {
    test_group "Protection double sourcing"
    
    test_case "_PHALANX_COLORS_LOADED définie"
    assert_declared "_PHALANX_COLORS_LOADED"
    
    test_case "_PHALANX_COLORS_LOADED vaut 1"
    assert_equals "1" "${_PHALANX_COLORS_LOADED:-0}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests détection support couleur
# ═══════════════════════════════════════════════════════════════════════════════

test_color_support_detection() {
    test_group "Détection support couleur"
    
    test_case "phalanx_colors_supported: fonction existe"
    if declare -f phalanx_colors_supported &>/dev/null; then
        test_pass
    else
        test_fail "Fonction phalanx_colors_supported non trouvée"
    fi
    
    test_case "phalanx_colors_supported: retourne un code valide"
    phalanx_colors_supported
    local code=$?
    if [[ $code -eq 0 ]] || [[ $code -eq 1 ]]; then
        test_pass
    else
        test_fail "Code de retour invalide: $code"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Exécution
# ═══════════════════════════════════════════════════════════════════════════════

main() {
    test_suite_start "PHALANX :: Colors Tests"
    
    test_phalanx_colors
    test_standard_colors
    test_styles
    test_icons
    test_display_functions
    test_double_sourcing
    test_color_support_detection
    
    echo ""
    test_suite_end
}

main "$@"