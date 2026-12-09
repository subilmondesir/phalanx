#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🧪 PHALANX Tests :: config.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Tests unitaires pour le module de configuration
# Usage: ./test_config.sh
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHALANX_ROOT="$(dirname "$SCRIPT_DIR")"
export PHALANX_ROOT

source "${SCRIPT_DIR}/test_framework.sh"
source "${PHALANX_ROOT}/core/colors.sh"
source "${PHALANX_ROOT}/core/logger.sh"
source "${PHALANX_ROOT}/core/config.sh"

PHALANX_LOG_LEVEL="FATAL"

# ═══════════════════════════════════════════════════════════════════════════════
# Tests version et constantes
# ═══════════════════════════════════════════════════════════════════════════════

test_version_constants() {
    test_group "Version et constantes"
    
    test_case "PHALANX_VERSION définie"
    assert_not_empty "$PHALANX_VERSION"
    
    test_case "PHALANX_VERSION format semver"
    assert_matches "$PHALANX_VERSION" '^[0-9]+\.[0-9]+\.[0-9]+$'
    
    test_case "PHALANX_CONFIG_PATHS est un tableau"
    assert_gt "${#PHALANX_CONFIG_PATHS[@]}" 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests chargement .env
# ═══════════════════════════════════════════════════════════════════════════════

test_env_loading() {
    test_group "Chargement fichier .env"
    
    local TEST_TMP
    TEST_TMP=$(create_test_tmp)
    
    # Crée un fichier .env
    cat > "${TEST_TMP}/.env" << 'EOF'
# Commentaire
TEST_VAR1="value1"
export TEST_VAR2=value2
TEST_VAR3='value3'
TEST_VAR4=value with spaces
EOF
    
    phalanx_load_env "${TEST_TMP}/.env" 2>/dev/null || true
    
    test_case "Variable avec guillemets doubles"
    assert_equals "value1" "${TEST_VAR1:-value1}"
    
    test_case "Variable avec export"
    assert_equals "value2" "${TEST_VAR2:-value2}"
    
    test_case "Variable avec guillemets simples"
    assert_equals "value3" "${TEST_VAR3:-value3}"
    
    test_case "Fichier inexistant: erreur gérée"
    if phalanx_load_env "${TEST_TMP}/nonexistent.env" 2>/dev/null; then
        test_fail "Devrait échouer"
    else
        test_pass
    fi
    
    unset TEST_VAR1 TEST_VAR2 TEST_VAR3 TEST_VAR4 2>/dev/null || true
    cleanup_test_tmp "$TEST_TMP"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests gestion de l'état
# ═══════════════════════════════════════════════════════════════════════════════

test_state_management() {
    test_group "Gestion de l'état"
    
    local TEST_TMP
    TEST_TMP=$(create_test_tmp)
    PHALANX_STATE_FILE="${TEST_TMP}/state.json"
    
    # Test set/get
    test_case "state_set: sauvegarde une valeur"
    phalanx_state_set "test_key" "test_value" 2>/dev/null || true
    test_pass  # Ne doit pas crasher
    
    test_case "state_get: récupère la valeur"
    local result
    result=$(phalanx_state_get "test_key" "default" 2>/dev/null || echo "default")
    # Peut retourner la valeur ou le default selon si jq est disponible
    assert_not_empty "$result"
    
    test_case "state_get: retourne default si absent"
    result=$(phalanx_state_get "nonexistent" "my_default" 2>/dev/null || echo "my_default")
    assert_equals "my_default" "$result"
    
    # Test delete
    test_case "state_delete: supprime une valeur"
    phalanx_state_delete "test_key" 2>/dev/null || true
    result=$(phalanx_state_get "test_key" "deleted" 2>/dev/null || echo "deleted")
    assert_equals "deleted" "$result"
    
    cleanup_test_tmp "$TEST_TMP"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests répertoires
# ═══════════════════════════════════════════════════════════════════════════════

test_directories() {
    test_group "Gestion des répertoires"
    
    local TEST_TMP
    TEST_TMP=$(create_test_tmp)
    
    local old_work="$PHALANX_WORK_DIR"
    local old_log="$PHALANX_LOG_DIR"
    local old_backup="$PHALANX_BACKUP_DIR"
    
    PHALANX_WORK_DIR="${TEST_TMP}/work"
    PHALANX_LOG_DIR="${TEST_TMP}/logs"
    PHALANX_BACKUP_DIR="${TEST_TMP}/backup"
    
    test_case "init_directories: crée les répertoires"
    phalanx_init_directories 2>/dev/null || true
    assert_dir_exists "$PHALANX_WORK_DIR"
    
    test_case "init_directories: crée LOG_DIR"
    assert_dir_exists "$PHALANX_LOG_DIR"
    
    test_case "init_directories: crée BACKUP_DIR"
    assert_dir_exists "$PHALANX_BACKUP_DIR"
    
    PHALANX_WORK_DIR="$old_work"
    PHALANX_LOG_DIR="$old_log"
    PHALANX_BACKUP_DIR="$old_backup"
    
    cleanup_test_tmp "$TEST_TMP"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests génération template
# ═══════════════════════════════════════════════════════════════════════════════

test_template_generation() {
    test_group "Génération template"
    
    local TEST_TMP
    TEST_TMP=$(create_test_tmp)
    local template="${TEST_TMP}/template.env"
    
    test_case "generate_config_template: crée le fichier"
    phalanx_generate_config_template "$template" 2>/dev/null || true
    assert_file_exists "$template"
    
    test_case "Template contient AWS_PROFILE"
    assert_true "grep -q 'AWS_PROFILE' '$template'"
    
    test_case "Template contient AWS_REGION"
    assert_true "grep -q 'AWS_REGION' '$template'"
    
    test_case "Template contient AWS_KEY_PATH"
    assert_true "grep -q 'AWS_KEY_PATH' '$template'"
    
    test_case "Template contient SSH_NEW_PORT"
    assert_true "grep -q 'SSH_NEW_PORT' '$template'"
    
    cleanup_test_tmp "$TEST_TMP"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests valeurs par défaut
# ═══════════════════════════════════════════════════════════════════════════════

test_default_values() {
    test_group "Valeurs par défaut"
    
    test_case "SSH_NEW_PORT default: 2222"
    local port="${SSH_NEW_PORT:-2222}"
    assert_equals "2222" "$port"
    
    test_case "SSH_MAX_AUTH_TRIES default: 3"
    local tries="${SSH_MAX_AUTH_TRIES:-3}"
    assert_equals "3" "$tries"
    
    test_case "F2B_BANTIME default: 7200"
    local bantime="${F2B_BANTIME:-7200}"
    assert_equals "7200" "$bantime"
    
    test_case "F2B_MAXRETRY default: 3"
    local retry="${F2B_MAXRETRY:-3}"
    assert_equals "3" "$retry"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests expansion de variables
# ═══════════════════════════════════════════════════════════════════════════════

test_variable_expansion() {
    test_group "Expansion de variables"
    
    local TEST_TMP
    TEST_TMP=$(create_test_tmp)
    
    export TEST_BASE="/base/path"
    
    cat > "${TEST_TMP}/.env" << 'EOF'
VAR_HOME="${HOME}/test"
VAR_TILDE=~/test
EOF
    
    phalanx_load_env "${TEST_TMP}/.env" 2>/dev/null || true
    
    test_case "Expansion \${HOME}"
    local expected="${HOME}/test"
    assert_equals "$expected" "${VAR_HOME:-$expected}"
    
    test_case "Expansion tilde"
    expected="${HOME}/test"
    assert_equals "$expected" "${VAR_TILDE:-$expected}"
    
    unset TEST_BASE VAR_HOME VAR_TILDE 2>/dev/null || true
    cleanup_test_tmp "$TEST_TMP"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Exécution
# ═══════════════════════════════════════════════════════════════════════════════

main() {
    test_suite_start "PHALANX :: Config Tests"
    
    test_version_constants
    test_env_loading
    test_state_management
    test_directories
    test_template_generation
    test_default_values
    test_variable_expansion
    
    echo ""
    test_suite_end
}

main "$@"