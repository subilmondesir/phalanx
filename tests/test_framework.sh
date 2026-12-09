#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🧪 PHALANX Test Framework
# ═══════════════════════════════════════════════════════════════════════════════
# Framework léger pour les tests unitaires et d'intégration
# Usage: source test_framework.sh
# ═══════════════════════════════════════════════════════════════════════════════

# IMPORTANT: Ne pas utiliser set -e dans le framework de test
# Les assertions gèrent leurs propres erreurs
set -uo pipefail

# ═══════════════════════════════════════════════════════════════════════════════
# Configuration
# ═══════════════════════════════════════════════════════════════════════════════

declare -g TEST_SUITE_NAME=""
declare -g TEST_CURRENT=""
declare -gi TEST_PASSED=0
declare -gi TEST_FAILED=0
declare -gi TEST_SKIPPED=0
declare -gi TEST_TOTAL=0
declare -ga TEST_FAILURES=()
declare -ga TEST_SKIPS=()
declare -g TEST_START_TIME=""
declare -g TEST_VERBOSE="${TEST_VERBOSE:-false}"

# Couleurs
declare -g TC_RED=$'\033[0;31m'
declare -g TC_GREEN=$'\033[0;32m'
declare -g TC_YELLOW=$'\033[1;33m'
declare -g TC_BLUE=$'\033[0;34m'
declare -g TC_CYAN=$'\033[0;36m'
declare -g TC_BOLD=$'\033[1m'
declare -g TC_DIM=$'\033[2m'
declare -g TC_RST=$'\033[0m'

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions de suite de tests
# ═══════════════════════════════════════════════════════════════════════════════

test_suite_start() {
    TEST_SUITE_NAME="$1"
    TEST_PASSED=0
    TEST_FAILED=0
    TEST_SKIPPED=0
    TEST_TOTAL=0
    TEST_FAILURES=()
    TEST_SKIPS=()
    TEST_START_TIME=$(date +%s)
    
    echo ""
    echo "${TC_CYAN}╔═══════════════════════════════════════════════════════════════════════════════╗${TC_RST}"
    echo "${TC_CYAN}║${TC_RST} ${TC_BOLD}🧪 ${TEST_SUITE_NAME}${TC_RST}"
    echo "${TC_CYAN}╚═══════════════════════════════════════════════════════════════════════════════╝${TC_RST}"
    echo ""
}

test_suite_end() {
    local end_time duration
    end_time=$(date +%s)
    duration=$((end_time - TEST_START_TIME))
    
    echo ""
    echo "${TC_CYAN}───────────────────────────────────────────────────────────────────────────────${TC_RST}"
    echo "${TC_BOLD}📊 Rapport: ${TEST_SUITE_NAME}${TC_RST}"
    echo "${TC_CYAN}───────────────────────────────────────────────────────────────────────────────${TC_RST}"
    echo ""
    
    local pass_rate=0
    if (( TEST_TOTAL > 0 )); then
        pass_rate=$(( (TEST_PASSED * 100) / TEST_TOTAL ))
    fi
    
    echo "  ${TC_GREEN}✅ Passés:${TC_RST}    ${TEST_PASSED}"
    echo "  ${TC_RED}❌ Échoués:${TC_RST}   ${TEST_FAILED}"
    echo "  ${TC_YELLOW}⏭️  Ignorés:${TC_RST}  ${TEST_SKIPPED}"
    echo "  ${TC_BLUE}📝 Total:${TC_RST}     ${TEST_TOTAL}"
    echo "  ${TC_DIM}⏱️  Durée:${TC_RST}     ${duration}s"
    echo ""
    
    local bar_width=50
    local filled=$(( (pass_rate * bar_width) / 100 ))
    local empty=$(( bar_width - filled ))
    
    printf "  ["
    printf "${TC_GREEN}%*s${TC_RST}" "$filled" "" | tr ' ' '#'
    printf "${TC_RED}%*s${TC_RST}" "$empty" "" | tr ' ' '-'
    printf "] ${TC_BOLD}%d%%${TC_RST}\n" "$pass_rate"
    echo ""
    
    if (( ${#TEST_FAILURES[@]} > 0 )); then
        echo "${TC_RED}${TC_BOLD}❌ Tests échoués:${TC_RST}"
        for failure in "${TEST_FAILURES[@]}"; do
            echo "  ${TC_RED}•${TC_RST} ${failure}"
        done
        echo ""
    fi
    
    if (( ${#TEST_SKIPS[@]} > 0 )) && [[ "$TEST_VERBOSE" == "true" ]]; then
        echo "${TC_YELLOW}⏭️  Tests ignorés:${TC_RST}"
        for skip in "${TEST_SKIPS[@]}"; do
            echo "  ${TC_YELLOW}•${TC_RST} ${skip}"
        done
        echo ""
    fi
    
    if (( TEST_FAILED == 0 )); then
        echo "${TC_GREEN}${TC_BOLD}✅ SUITE RÉUSSIE${TC_RST}"
        return 0
    else
        echo "${TC_RED}${TC_BOLD}❌ SUITE ÉCHOUÉE${TC_RST}"
        return 1
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Fonctions de test individuel
# ═══════════════════════════════════════════════════════════════════════════════

test_case() {
    TEST_CURRENT="$1"
    ((TEST_TOTAL++)) || true
    
    if [[ "$TEST_VERBOSE" == "true" ]]; then
        printf "  ${TC_DIM}Testing:${TC_RST} %s... " "$TEST_CURRENT"
    fi
}

test_pass() {
    local msg="${1:-}"
    ((TEST_PASSED++)) || true
    
    if [[ "$TEST_VERBOSE" == "true" ]]; then
        echo "${TC_GREEN}✓${TC_RST}"
        [[ -n "$msg" ]] && echo "    ${TC_DIM}${msg}${TC_RST}"
    else
        printf "${TC_GREEN}.${TC_RST}"
    fi
}

test_fail() {
    local reason="${1:-Assertion failed}"
    ((TEST_FAILED++)) || true
    TEST_FAILURES+=("${TEST_CURRENT}: ${reason}")
    
    if [[ "$TEST_VERBOSE" == "true" ]]; then
        echo "${TC_RED}✗${TC_RST}"
        echo "    ${TC_RED}${reason}${TC_RST}"
    else
        printf "${TC_RED}F${TC_RST}"
    fi
}

test_skip() {
    local reason="${1:-Skipped}"
    ((TEST_SKIPPED++)) || true
    TEST_SKIPS+=("${TEST_CURRENT}: ${reason}")
    
    if [[ "$TEST_VERBOSE" == "true" ]]; then
        echo "${TC_YELLOW}⏭${TC_RST}"
        echo "    ${TC_YELLOW}${reason}${TC_RST}"
    else
        printf "${TC_YELLOW}S${TC_RST}"
    fi
}

# ═══════════════════════════════════════════════════════════════════════════════
# Assertions - NE RETOURNENT JAMAIS D'ERREUR (pour compatibilité set -e)
# ═══════════════════════════════════════════════════════════════════════════════

assert_equals() {
    local expected="$1"
    local actual="$2"
    local msg="${3:-Expected '${expected}' but got '${actual}'}"
    
    if [[ "$expected" == "$actual" ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_not_equals() {
    local not_expected="$1"
    local actual="$2"
    local msg="${3:-Expected not '${not_expected}' but got it}"
    
    if [[ "$not_expected" != "$actual" ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_true() {
    local cmd="$1"
    local msg="${2:-Expected command to succeed}"
    
    if eval "$cmd" &>/dev/null; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_false() {
    local cmd="$1"
    local msg="${2:-Expected command to fail}"
    
    if eval "$cmd" &>/dev/null; then
        test_fail "$msg"
    else
        test_pass
    fi
    return 0
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local msg="${3:-Expected to contain '${needle}'}"
    
    if [[ "$haystack" == *"$needle"* ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_not_contains() {
    local haystack="$1"
    local needle="$2"
    local msg="${3:-Expected to not contain '${needle}'}"
    
    if [[ "$haystack" != *"$needle"* ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_empty() {
    local value="$1"
    local msg="${2:-Expected empty but got '${value}'}"
    
    if [[ -z "$value" ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_not_empty() {
    local value="$1"
    local msg="${2:-Expected non-empty value}"
    
    if [[ -n "$value" ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_file_exists() {
    local file="$1"
    local msg="${2:-Expected file '${file}' to exist}"
    
    if [[ -f "$file" ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_dir_exists() {
    local dir="$1"
    local msg="${2:-Expected directory '${dir}' to exist}"
    
    if [[ -d "$dir" ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_matches() {
    local string="$1"
    local pattern="$2"
    local msg="${3:-Expected to match pattern}"
    
    if [[ "$string" =~ $pattern ]]; then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_gt() {
    local actual="$1"
    local expected="$2"
    local msg="${3:-Expected ${actual} > ${expected}}"
    
    if (( actual > expected )); then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_lt() {
    local actual="$1"
    local expected="$2"
    local msg="${3:-Expected ${actual} < ${expected}}"
    
    if (( actual < expected )); then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

assert_ge() {
    local actual="$1"
    local expected="$2"
    local msg="${3:-Expected ${actual} >= ${expected}}"
    
    if (( actual >= expected )); then
        test_pass
    else
        test_fail "$msg"
    fi
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers
# ═══════════════════════════════════════════════════════════════════════════════

create_test_tmp() {
    mktemp -d "/tmp/phalanx-test-XXXXXX"
}

cleanup_test_tmp() {
    local tmp_dir="$1"
    [[ -d "$tmp_dir" ]] && rm -rf "$tmp_dir"
    return 0
}

test_group() {
    echo ""
    echo "  ${TC_BLUE}${TC_BOLD}▸ $1${TC_RST}"
}

# ═══════════════════════════════════════════════════════════════════════════════
# EOF
# ═══════════════════════════════════════════════════════════════════════════════