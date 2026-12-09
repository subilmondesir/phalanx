#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🧪 PHALANX :: Test Runner
# ═══════════════════════════════════════════════════════════════════════════════
# Exécute l'ensemble des tests et génère un rapport complet
# Usage: ./run_tests.sh [options]
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# ═══════════════════════════════════════════════════════════════════════════════
# Configuration
# ═══════════════════════════════════════════════════════════════════════════════

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHALANX_ROOT="$(dirname "$SCRIPT_DIR")"
export PHALANX_ROOT

# Hermétique : les tests n'écrivent JAMAIS dans /tmp/phalanx (dossier partagé) mais dans un dossier privé jeté à la sortie
if [[ -z "${PHALANX_WORK_DIR:-}" ]]; then
    PHALANX_WORK_DIR="$(mktemp -d)"
    trap 'rm -rf "$PHALANX_WORK_DIR"' EXIT
fi
export PHALANX_WORK_DIR

# Couleurs
declare -gr C_RED=$'\033[0;31m'
declare -gr C_GREEN=$'\033[0;32m'
declare -gr C_YELLOW=$'\033[1;33m'
declare -gr C_BLUE=$'\033[0;34m'
declare -gr C_CYAN=$'\033[0;36m'
declare -gr C_BOLD=$'\033[1m'
declare -gr C_DIM=$'\033[2m'
declare -gr C_RST=$'\033[0m'

# Variables globales
declare -gi TOTAL_SUITES=0
declare -gi PASSED_SUITES=0
declare -gi FAILED_SUITES=0
declare -ga FAILED_SUITE_NAMES=()
declare -g REPORT_FILE=""
declare -g VERBOSE="${VERBOSE:-false}"
declare -g RUN_SHELLCHECK=true
declare -g START_TIME=""

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions utilitaires
# ═══════════════════════════════════════════════════════════════════════════════

print_header() {
    echo ""
    echo "${C_CYAN}╔═══════════════════════════════════════════════════════════════════════════════╗${C_RST}"
    echo "${C_CYAN}║${C_RST}                     ${C_BOLD}🧪 PHALANX Test Suite${C_RST}                                    ${C_CYAN}║${C_RST}"
    echo "${C_CYAN}║${C_RST}                                                                               ${C_CYAN}║${C_RST}"
    echo "${C_CYAN}║${C_RST}  ${C_DIM}Comprehensive testing for PHALANX                              ${C_RST}          ${C_CYAN}║${C_RST}"
    echo "${C_CYAN}╚═══════════════════════════════════════════════════════════════════════════════╝${C_RST}"
    echo ""
}

print_usage() {
    cat << EOF
${C_BOLD}Usage:${C_RST} ./run_tests.sh [options]

${C_BOLD}Options:${C_RST}
    ${C_CYAN}-v, --verbose${C_RST}      Mode verbeux (affiche chaque test)
    ${C_CYAN}-r, --report FILE${C_RST}  Génère un rapport JSON
    ${C_CYAN}--no-shellcheck${C_RST}    Skip les tests ShellCheck
    ${C_CYAN}-h, --help${C_RST}         Affiche cette aide

${C_BOLD}Suites de tests:${C_RST}
    ${C_CYAN}--unit${C_RST}             Tests unitaires uniquement
    ${C_CYAN}--integration${C_RST}      Tests d'intégration uniquement
    ${C_CYAN}--all${C_RST}              Tous les tests (défaut)

${C_BOLD}Exemples:${C_RST}
    ./run_tests.sh                    # Exécute tous les tests
    ./run_tests.sh -v                 # Mode verbeux
    ./run_tests.sh --report out.json  # Génère un rapport
    ./run_tests.sh --unit             # Tests unitaires uniquement

EOF
}

timestamp() {
    date '+%Y-%m-%d %H:%M:%S'
}

duration_since() {
    local start="$1"
    local now
    now=$(date +%s)
    echo $((now - start))
}

# ═══════════════════════════════════════════════════════════════════════════════
# Exécution d'une suite de tests
# ═══════════════════════════════════════════════════════════════════════════════

run_test_suite() {
    local test_file="$1"
    local suite_name
    suite_name=$(basename "$test_file" .sh)
    
    ((TOTAL_SUITES++))
    
    echo ""
    echo "${C_BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RST}"
    echo "${C_BOLD}▶ Running: ${suite_name}${C_RST}"
    echo "${C_BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RST}"
    
    local suite_start
    suite_start=$(date +%s)
    
    # Export VERBOSE pour les sous-tests
    export TEST_VERBOSE="$VERBOSE"
    
    # Exécute la suite
    local exit_code=0
    if bash "$test_file"; then
        exit_code=0
    else
        exit_code=$?
    fi
    
    local suite_duration
    suite_duration=$(duration_since "$suite_start")
    
    if [[ $exit_code -eq 0 ]]; then
        ((PASSED_SUITES++))
        echo ""
        echo "${C_GREEN}✅ Suite ${suite_name} PASSED${C_RST} ${C_DIM}(${suite_duration}s)${C_RST}"
    else
        ((FAILED_SUITES++))
        FAILED_SUITE_NAMES+=("$suite_name")
        echo ""
        echo "${C_RED}❌ Suite ${suite_name} FAILED${C_RST} ${C_DIM}(${suite_duration}s)${C_RST}"
    fi
    
    return $exit_code
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests ShellCheck
# ═══════════════════════════════════════════════════════════════════════════════

run_shellcheck() {
    echo ""
    echo "${C_BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RST}"
    echo "${C_BOLD}▶ Running: ShellCheck Linting${C_RST}"
    echo "${C_BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RST}"
    
    if ! command -v shellcheck &>/dev/null; then
        echo "${C_YELLOW}⚠️  ShellCheck non installé, skip${C_RST}"
        return 0
    fi
    
    local files=(
        "${PHALANX_ROOT}/phalanx"
        "${PHALANX_ROOT}"/core/*.sh
        "${PHALANX_ROOT}"/commands/*.sh
    )
    
    local errors=0
    local checked=0
    
    for file in "${files[@]}"; do
        [[ -f "$file" ]] || continue
        ((checked++))
        local filename
        filename=$(basename "$file")
        
        if shellcheck --severity=warning "$file" 2>/dev/null; then
            echo "  ${C_GREEN}✓${C_RST} ${filename}"
        else
            echo "  ${C_RED}✗${C_RST} ${filename}"
            ((errors++))
            
            if [[ "$VERBOSE" == "true" ]]; then
                shellcheck --severity=warning "$file" 2>&1 | head -20
            fi
        fi
    done
    
    echo ""
    if [[ $errors -eq 0 ]]; then
        echo "${C_GREEN}✅ ShellCheck: ${checked} fichiers vérifiés, 0 erreur${C_RST}"
        return 0
    else
        echo "${C_RED}❌ ShellCheck: ${errors} fichier(s) avec erreurs${C_RST}"
        return 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Génération du rapport
# ═══════════════════════════════════════════════════════════════════════════════

generate_report() {
    local report_file="$1"
    local total_duration
    total_duration=$(duration_since "$START_TIME")
    
    local pass_rate=0
    if (( TOTAL_SUITES > 0 )); then
        pass_rate=$(( (PASSED_SUITES * 100) / TOTAL_SUITES ))
    fi
    
    # Génère le JSON
    cat > "$report_file" << EOF
{
    "report": {
        "name": "PHALANX Test Suite",
        "version": "$(grep -o 'PHALANX_VERSION="[^"]*"' "${PHALANX_ROOT}/core/config.sh" | cut -d'"' -f2 || echo '0.1.0')",
        "timestamp": "$(date -Iseconds)",
        "duration_seconds": ${total_duration}
    },
    "summary": {
        "total_suites": ${TOTAL_SUITES},
        "passed_suites": ${PASSED_SUITES},
        "failed_suites": ${FAILED_SUITES},
        "pass_rate": ${pass_rate},
        "status": "$(if (( FAILED_SUITES == 0 )); then echo 'PASSED'; else echo 'FAILED'; fi)"
    },
    "failed_suites": [
$(printf '        "%s"' "${FAILED_SUITE_NAMES[0]:-}" 2>/dev/null || echo '""'
for name in "${FAILED_SUITE_NAMES[@]:1}"; do
    printf ',\n        "%s"' "$name"
done)
    ],
    "environment": {
        "bash_version": "${BASH_VERSION}",
        "os": "$(uname -s)",
        "arch": "$(uname -m)",
        "user": "${USER:-unknown}"
    }
}
EOF
    
    echo ""
    echo "${C_BLUE}📄 Rapport généré: ${report_file}${C_RST}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Rapport final
# ═══════════════════════════════════════════════════════════════════════════════

print_final_report() {
    local total_duration
    total_duration=$(duration_since "$START_TIME")
    
    echo ""
    echo "${C_CYAN}╔═══════════════════════════════════════════════════════════════════════════════╗${C_RST}"
    echo "${C_CYAN}║${C_RST}                         ${C_BOLD}📊 RAPPORT FINAL${C_RST}                                    ${C_CYAN}║${C_RST}"
    echo "${C_CYAN}╚═══════════════════════════════════════════════════════════════════════════════╝${C_RST}"
    echo ""
    
    # Statistiques
    local pass_rate=0
    if (( TOTAL_SUITES > 0 )); then
        pass_rate=$(( (PASSED_SUITES * 100) / TOTAL_SUITES ))
    fi
    
    echo "  ${C_BOLD}Suites de tests${C_RST}"
    echo "  ├─ ${C_GREEN}Passées:${C_RST}  ${PASSED_SUITES}"
    echo "  ├─ ${C_RED}Échouées:${C_RST} ${FAILED_SUITES}"
    echo "  └─ ${C_BLUE}Total:${C_RST}    ${TOTAL_SUITES}"
    echo ""
    
    # Barre de progression
    local bar_width=50
    local filled=$(( (pass_rate * bar_width) / 100 ))
    local empty=$(( bar_width - filled ))
    
    printf "  ["
    printf "${C_GREEN}%*s${C_RST}" "$filled" "" | tr ' ' '█'
    printf "${C_RED}%*s${C_RST}" "$empty" "" | tr ' ' '░'
    printf "] ${C_BOLD}%d%%${C_RST}\n" "$pass_rate"
    echo ""
    
    # Durée
    echo "  ${C_DIM}Durée totale: ${total_duration}s${C_RST}"
    echo "  ${C_DIM}Timestamp: $(timestamp)${C_RST}"
    echo ""
    
    # Liste des échecs
    if (( ${#FAILED_SUITE_NAMES[@]} > 0 )); then
        echo "  ${C_RED}${C_BOLD}Suites échouées:${C_RST}"
        for name in "${FAILED_SUITE_NAMES[@]}"; do
            echo "    ${C_RED}•${C_RST} ${name}"
        done
        echo ""
    fi
    
    # Résultat final
    echo "${C_CYAN}───────────────────────────────────────────────────────────────────────────────${C_RST}"
    if (( FAILED_SUITES == 0 )); then
        echo ""
        echo "  ${C_GREEN}${C_BOLD}✅ TOUS LES TESTS PASSENT${C_RST}"
        echo ""
        echo "  ${C_DIM}PHALANX est prêt pour le déploiement.${C_RST}"
    else
        echo ""
        echo "  ${C_RED}${C_BOLD}❌ ÉCHEC DE LA SUITE DE TESTS${C_RST}"
        echo ""
        echo "  ${C_DIM}Corrigez les erreurs avant le déploiement.${C_RST}"
    fi
    echo "${C_CYAN}───────────────────────────────────────────────────────────────────────────────${C_RST}"
    echo ""
}

# ═══════════════════════════════════════════════════════════════════════════════
# Main
# ═══════════════════════════════════════════════════════════════════════════════

main() {
    local run_unit=true
    local run_integration=true
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                print_usage
                exit 0
                ;;
            -v|--verbose)
                VERBOSE=true
                shift
                ;;
            -r|--report)
                REPORT_FILE="$2"
                shift 2
                ;;
            --no-shellcheck)
                RUN_SHELLCHECK=false
                shift
                ;;
            --unit)
                run_unit=true
                run_integration=false
                shift
                ;;
            --integration)
                run_unit=false
                run_integration=true
                shift
                ;;
            --all)
                run_unit=true
                run_integration=true
                shift
                ;;
            *)
                echo "${C_RED}Option inconnue: $1${C_RST}"
                print_usage
                exit 1
                ;;
        esac
    done
    
    # Démarre le chrono
    START_TIME=$(date +%s)
    
    # Header
    print_header
    
    echo "${C_DIM}PHALANX_ROOT: ${PHALANX_ROOT}${C_RST}"
    echo "${C_DIM}Mode verbeux: ${VERBOSE}${C_RST}"
    echo ""
    
    local overall_exit=0
    
    # Tests unitaires
    if [[ "$run_unit" == "true" ]]; then
        local unit_tests=(
            "${SCRIPT_DIR}/test_colors.sh"
            "${SCRIPT_DIR}/test_logger.sh"
            "${SCRIPT_DIR}/test_validators.sh"
            "${SCRIPT_DIR}/test_config.sh"
            "${SCRIPT_DIR}/test_verite.sh"
            "${SCRIPT_DIR}/test_safety.sh"
            "${SCRIPT_DIR}/test_retour_arriere.sh"
            "${SCRIPT_DIR}/test_plan.sh"
            "${SCRIPT_DIR}/test_aws.sh"
        )
        
        echo "${C_BOLD}📦 Tests Unitaires${C_RST}"
        echo "${C_DIM}────────────────────${C_RST}"
        
        for test_file in "${unit_tests[@]}"; do
            if [[ -f "$test_file" ]]; then
                run_test_suite "$test_file" || overall_exit=1
            fi
        done
    fi
    
    # Tests d'intégration
    if [[ "$run_integration" == "true" ]]; then
        echo ""
        echo "${C_BOLD}🔗 Tests d'Intégration${C_RST}"
        echo "${C_DIM}────────────────────────${C_RST}"
        
        if [[ -f "${SCRIPT_DIR}/test_integration.sh" ]]; then
            run_test_suite "${SCRIPT_DIR}/test_integration.sh" || overall_exit=1
        fi
    fi
    
    # ShellCheck
    if [[ "$RUN_SHELLCHECK" == "true" ]]; then
        run_shellcheck || overall_exit=1
    fi
    
    # Rapport final
    print_final_report
    
    # Génération du rapport JSON
    if [[ -n "$REPORT_FILE" ]]; then
        generate_report "$REPORT_FILE"
    fi
    
    exit $overall_exit
}

# Exécution
main "$@"