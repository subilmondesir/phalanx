#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# ═══════════════════════════════════════════════════════════════════════════════
# 🧪 PHALANX Tests :: validators.sh
# ═══════════════════════════════════════════════════════════════════════════════
# Tests unitaires complets pour le module de validation
# Couvre tous les scénarios sans dépendance AWS
# Usage: ./test_validators.sh
# ═══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# Détection du répertoire
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHALANX_ROOT="$(dirname "$SCRIPT_DIR")"
export PHALANX_ROOT

# Chargement du framework de test
source "${SCRIPT_DIR}/test_framework.sh"

# Chargement des modules à tester
source "${PHALANX_ROOT}/core/colors.sh"
source "${PHALANX_ROOT}/core/logger.sh"
source "${PHALANX_ROOT}/core/validators.sh"

# Désactive le logging pendant les tests
PHALANX_LOG_LEVEL="FATAL"

# ═══════════════════════════════════════════════════════════════════════════════
# Tests IPv4 - Couverture complète
# ═══════════════════════════════════════════════════════════════════════════════

test_ipv4_validation() {
    test_group "Validation IPv4 - Cas valides"
    
    # Adresses standards
    test_case "IPv4: 192.168.1.1 (réseau privé classe C)"
    assert_true "phalanx_validate_ipv4 '192.168.1.1'"
    
    test_case "IPv4: 10.0.0.1 (réseau privé classe A)"
    assert_true "phalanx_validate_ipv4 '10.0.0.1'"
    
    test_case "IPv4: 172.16.0.1 (réseau privé classe B)"
    assert_true "phalanx_validate_ipv4 '172.16.0.1'"
    
    # Cas limites valides
    test_case "IPv4: 0.0.0.0 (toutes interfaces)"
    assert_true "phalanx_validate_ipv4 '0.0.0.0'"
    
    test_case "IPv4: 255.255.255.255 (broadcast)"
    assert_true "phalanx_validate_ipv4 '255.255.255.255'"
    
    test_case "IPv4: 127.0.0.1 (localhost)"
    assert_true "phalanx_validate_ipv4 '127.0.0.1'"
    
    test_case "IPv4: 1.1.1.1 (Cloudflare DNS)"
    assert_true "phalanx_validate_ipv4 '1.1.1.1'"
    
    test_case "IPv4: 8.8.8.8 (Google DNS)"
    assert_true "phalanx_validate_ipv4 '8.8.8.8'"
    
    test_case "IPv4: 169.254.169.254 (AWS IMDS)"
    assert_true "phalanx_validate_ipv4 '169.254.169.254'"
    
    test_group "Validation IPv4 - Cas invalides (format)"
    
    test_case "IPv4 invalide: chaîne vide"
    assert_false "phalanx_validate_ipv4 ''"
    
    test_case "IPv4 invalide: texte simple"
    assert_false "phalanx_validate_ipv4 'not-an-ip'"
    
    test_case "IPv4 invalide: hostname"
    assert_false "phalanx_validate_ipv4 'localhost'"
    
    test_case "IPv4 invalide: 3 octets seulement"
    assert_false "phalanx_validate_ipv4 '192.168.1'"
    
    test_case "IPv4 invalide: 5 octets"
    assert_false "phalanx_validate_ipv4 '192.168.1.1.1'"
    
    test_case "IPv4 invalide: lettres mélangées"
    assert_false "phalanx_validate_ipv4 '192.168.1.abc'"
    
    test_group "Validation IPv4 - Cas invalides (plage)"
    
    test_case "IPv4 invalide: octet 256"
    assert_false "phalanx_validate_ipv4 '192.168.1.256'"
    
    test_case "IPv4 invalide: octet 300"
    assert_false "phalanx_validate_ipv4 '300.168.1.1'"
    
    test_case "IPv4 invalide: octet 999"
    assert_false "phalanx_validate_ipv4 '192.999.1.1'"
    
    test_case "IPv4 invalide: négatif"
    assert_false "phalanx_validate_ipv4 '-1.168.1.1'"
    
    test_case "IPv4 invalide: IPv6"
    assert_false "phalanx_validate_ipv4 '::1'"
    
    test_case "IPv4 invalide: avec port"
    assert_false "phalanx_validate_ipv4 '192.168.1.1:22'"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests CIDR - Couverture complète
# ═══════════════════════════════════════════════════════════════════════════════

test_cidr_validation() {
    test_group "Validation CIDR - Cas valides"
    
    test_case "CIDR: 192.168.1.0/24 (classe C)"
    assert_true "phalanx_validate_cidr '192.168.1.0/24'"
    
    test_case "CIDR: 10.0.0.0/8 (classe A)"
    assert_true "phalanx_validate_cidr '10.0.0.0/8'"
    
    test_case "CIDR: 0.0.0.0/0 (tout internet)"
    assert_true "phalanx_validate_cidr '0.0.0.0/0'"
    
    test_case "CIDR: 192.168.1.1/32 (hôte unique)"
    assert_true "phalanx_validate_cidr '192.168.1.1/32'"
    
    test_case "CIDR: masque /16"
    assert_true "phalanx_validate_cidr '172.16.0.0/16'"
    
    test_case "CIDR: masque /28 (sous-réseau)"
    assert_true "phalanx_validate_cidr '192.168.1.0/28'"
    
    test_group "Validation CIDR - Cas invalides"
    
    test_case "CIDR invalide: sans masque"
    assert_false "phalanx_validate_cidr '192.168.1.0'"
    
    test_case "CIDR invalide: masque > 32"
    assert_false "phalanx_validate_cidr '192.168.1.0/33'"
    
    test_case "CIDR invalide: masque négatif"
    assert_false "phalanx_validate_cidr '192.168.1.0/-1'"
    
    test_case "CIDR invalide: masque texte"
    assert_false "phalanx_validate_cidr '192.168.1.0/abc'"
    
    test_case "CIDR invalide: IP invalide"
    assert_false "phalanx_validate_cidr '192.168.1.256/24'"
    
    test_group "Fonction ip_to_cidr"
    
    test_case "ip_to_cidr: conversion correcte"
    local result
    result=$(phalanx_ip_to_cidr "192.168.1.1")
    assert_equals "192.168.1.1/32" "$result"
    
    test_case "ip_to_cidr: IP invalide retourne erreur"
    assert_false "phalanx_ip_to_cidr 'invalid'"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests AWS Resource IDs
# ═══════════════════════════════════════════════════════════════════════════════

test_aws_ids_validation() {
    test_group "Validation Instance IDs"
    
    test_case "Instance ID: i-0123456789abcdef0 (17 hex)"
    assert_true "phalanx_validate_instance_id 'i-0123456789abcdef0'"
    
    test_case "Instance ID: i-12345678 (8 hex, ancien format)"
    assert_true "phalanx_validate_instance_id 'i-12345678'"
    
    test_case "Instance ID invalide: sans préfixe i-"
    assert_false "phalanx_validate_instance_id '0123456789abcdef0'"
    
    test_case "Instance ID invalide: préfixe ec2-"
    assert_false "phalanx_validate_instance_id 'ec2-0123456789abcdef0'"
    
    test_case "Instance ID invalide: trop court"
    assert_false "phalanx_validate_instance_id 'i-1234'"
    
    test_case "Instance ID invalide: caractères invalides"
    assert_false "phalanx_validate_instance_id 'i-0123456789GHIJKL'"
    
    test_group "Validation Security Group IDs"
    
    test_case "SG ID: sg-0123456789abcdef0"
    assert_true "phalanx_validate_sg_id 'sg-0123456789abcdef0'"
    
    test_case "SG ID: sg-12345678"
    assert_true "phalanx_validate_sg_id 'sg-12345678'"
    
    test_case "SG ID invalide: préfixe incorrect"
    assert_false "phalanx_validate_sg_id 'security-group-123'"
    
    test_case "SG ID invalide: vide"
    assert_false "phalanx_validate_sg_id ''"
    
    test_group "Validation VPC IDs"
    
    test_case "VPC ID: vpc-0123456789abcdef0"
    assert_true "phalanx_validate_vpc_id 'vpc-0123456789abcdef0'"
    
    test_case "VPC ID: vpc-12345678"
    assert_true "phalanx_validate_vpc_id 'vpc-12345678'"
    
    test_case "VPC ID invalide: préfixe incorrect"
    assert_false "phalanx_validate_vpc_id 'v-12345678'"
    
    test_group "Validation Subnet IDs"
    
    test_case "Subnet ID: subnet-0123456789abcdef0"
    assert_true "phalanx_validate_subnet_id 'subnet-0123456789abcdef0'"
    
    test_case "Subnet ID invalide: préfixe incorrect"
    assert_false "phalanx_validate_subnet_id 'sub-12345678'"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests Régions AWS
# ═══════════════════════════════════════════════════════════════════════════════

test_aws_regions() {
    test_group "Validation Régions AWS"
    
    test_case "Région: us-east-1"
    assert_true "phalanx_validate_region 'us-east-1'"
    
    test_case "Région: eu-west-1"
    assert_true "phalanx_validate_region 'eu-west-1'"
    
    test_case "Région: ap-northeast-1"
    assert_true "phalanx_validate_region 'ap-northeast-1'"
    
    test_case "Région: sa-east-1"
    assert_true "phalanx_validate_region 'sa-east-1'"
    
    test_case "Région: eu-central-1"
    assert_true "phalanx_validate_region 'eu-central-1'"
    
    test_case "Région invalide: us-east-99"
    assert_false "phalanx_validate_region 'us-east-99'"
    
    test_case "Région invalide: vide"
    assert_false "phalanx_validate_region ''"
    
    test_case "Région invalide: texte aléatoire"
    assert_false "phalanx_validate_region 'invalid-region'"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests ARN
# ═══════════════════════════════════════════════════════════════════════════════

test_aws_arn() {
    test_group "Validation ARN AWS"
    
    test_case "ARN: EC2 instance"
    assert_true "phalanx_validate_arn 'arn:aws:ec2:us-east-1:123456789012:instance/i-1234567890abcdef0'"
    
    test_case "ARN: S3 bucket"
    assert_true "phalanx_validate_arn 'arn:aws:s3:::my-bucket'"
    
    test_case "ARN: IAM role"
    assert_true "phalanx_validate_arn 'arn:aws:iam::123456789012:role/MyRole'"
    
    test_case "ARN invalide: sans arn:"
    assert_false "phalanx_validate_arn 'aws:ec2:us-east-1:123456789012:instance'"
    
    test_case "ARN invalide: format incorrect"
    assert_false "phalanx_validate_arn 'not-an-arn'"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests Ports
# ═══════════════════════════════════════════════════════════════════════════════

test_port_validation() {
    test_group "Validation Ports - Cas valides"
    
    test_case "Port: 22 (SSH)"
    assert_true "phalanx_validate_port '22'"
    
    test_case "Port: 80 (HTTP)"
    assert_true "phalanx_validate_port '80'"
    
    test_case "Port: 443 (HTTPS)"
    assert_true "phalanx_validate_port '443'"
    
    test_case "Port: 1 (minimum)"
    assert_true "phalanx_validate_port '1'"
    
    test_case "Port: 65535 (maximum)"
    assert_true "phalanx_validate_port '65535'"
    
    test_case "Port: 8080"
    assert_true "phalanx_validate_port '8080'"
    
    test_group "Validation Ports - Cas invalides"
    
    test_case "Port invalide: 0"
    assert_false "phalanx_validate_port '0'"
    
    test_case "Port invalide: 65536"
    assert_false "phalanx_validate_port '65536'"
    
    test_case "Port invalide: négatif"
    assert_false "phalanx_validate_port '-1'"
    
    test_case "Port invalide: texte"
    assert_false "phalanx_validate_port 'ssh'"
    
    test_case "Port invalide: décimal"
    assert_false "phalanx_validate_port '22.5'"
    
    test_case "Port invalide: vide"
    assert_false "phalanx_validate_port ''"
    
    test_group "Validation Ports privilégiés"
    
    test_case "Port privilégié: 22"
    assert_true "phalanx_validate_privileged_port '22'"
    
    test_case "Port privilégié: 1023"
    assert_true "phalanx_validate_privileged_port '1023'"
    
    test_case "Port privilégié invalide: 1024"
    assert_false "phalanx_validate_privileged_port '1024'"
    
    test_case "Port privilégié invalide: 8080"
    assert_false "phalanx_validate_privileged_port '8080'"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests Protocoles
# ═══════════════════════════════════════════════════════════════════════════════

test_protocol_validation() {
    test_group "Validation Protocoles"
    
    test_case "Protocole: tcp"
    assert_true "phalanx_validate_protocol 'tcp'"
    
    test_case "Protocole: TCP (majuscules)"
    assert_true "phalanx_validate_protocol 'TCP'"
    
    test_case "Protocole: udp"
    assert_true "phalanx_validate_protocol 'udp'"
    
    test_case "Protocole: icmp"
    assert_true "phalanx_validate_protocol 'icmp'"
    
    test_case "Protocole: all"
    assert_true "phalanx_validate_protocol 'all'"
    
    test_case "Protocole: -1"
    assert_true "phalanx_validate_protocol '-1'"
    
    test_case "Protocole invalide: http"
    assert_false "phalanx_validate_protocol 'http'"
    
    test_case "Protocole invalide: vide"
    assert_false "phalanx_validate_protocol ''"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests Fichiers
# ═══════════════════════════════════════════════════════════════════════════════

test_file_validation() {
    test_group "Validation Fichiers"
    
    local TEST_TMP
    TEST_TMP=$(create_test_tmp)
    
    # Crée des fichiers de test
    touch "${TEST_TMP}/test_file.txt"
    chmod 644 "${TEST_TMP}/test_file.txt"
    mkdir -p "${TEST_TMP}/test_dir"
    
    # Crée une clé SSH simulée
    touch "${TEST_TMP}/test_key.pem"
    chmod 400 "${TEST_TMP}/test_key.pem"
    
    touch "${TEST_TMP}/bad_key.pem"
    chmod 777 "${TEST_TMP}/bad_key.pem"
    
    test_case "Fichier valide: existe et lisible"
    assert_true "phalanx_validate_file '${TEST_TMP}/test_file.txt'"
    
    test_case "Fichier invalide: n'existe pas"
    assert_false "phalanx_validate_file '${TEST_TMP}/nonexistent.txt'"
    
    test_case "Fichier invalide: est un répertoire"
    assert_false "phalanx_validate_file '${TEST_TMP}/test_dir'"
    
    test_case "Répertoire valide: existe"
    assert_true "phalanx_validate_directory '${TEST_TMP}/test_dir'"
    
    test_case "Répertoire invalide: n'existe pas"
    assert_false "phalanx_validate_directory '${TEST_TMP}/nonexistent_dir'"
    
    test_case "Répertoire invalide: est un fichier"
    assert_false "phalanx_validate_directory '${TEST_TMP}/test_file.txt'"
    
    test_case "Clé SSH valide: permissions 400"
    assert_true "phalanx_validate_ssh_key '${TEST_TMP}/test_key.pem'"
    
    test_case "Clé SSH invalide: permissions 777"
    assert_false "phalanx_validate_ssh_key '${TEST_TMP}/bad_key.pem'"
    
    test_case "Clé SSH invalide: n'existe pas"
    assert_false "phalanx_validate_ssh_key '${TEST_TMP}/nonexistent.pem'"
    
    test_case "Fix permissions SSH: corrige 777 -> 400"
    phalanx_fix_ssh_key_permissions "${TEST_TMP}/bad_key.pem" &>/dev/null
    local perms
    perms=$(stat -c '%a' "${TEST_TMP}/bad_key.pem" 2>/dev/null || stat -f '%Lp' "${TEST_TMP}/bad_key.pem" 2>/dev/null)
    assert_equals "400" "$perms"
    
    # Nettoyage
    cleanup_test_tmp "$TEST_TMP"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests Variables d'environnement
# ═══════════════════════════════════════════════════════════════════════════════

test_env_validation() {
    test_group "Validation Variables d'environnement"
    
    # Setup
    export TEST_VAR_SET="value"
    export TEST_VAR_EMPTY=""
    unset TEST_VAR_UNSET 2>/dev/null || true
    
    test_case "Variable définie: retourne succès"
    assert_true "phalanx_require_var 'TEST_VAR_SET' 'Test variable'"
    
    test_case "Variable vide: retourne erreur"
    assert_false "phalanx_require_var 'TEST_VAR_EMPTY' 'Empty variable'"
    
    test_case "Variable non définie: retourne erreur"
    assert_false "phalanx_require_var 'TEST_VAR_UNSET' 'Unset variable'"
    
    test_case "Plusieurs variables: toutes définies"
    export VAR1="a" VAR2="b" VAR3="c"
    assert_true "phalanx_require_vars 'VAR1' 'VAR2' 'VAR3'"
    
    test_case "Plusieurs variables: une manquante"
    unset VAR2
    assert_false "phalanx_require_vars 'VAR1' 'VAR2' 'VAR3'"
    
    # Cleanup
    unset TEST_VAR_SET TEST_VAR_EMPTY VAR1 VAR3 2>/dev/null || true
}

# ═══════════════════════════════════════════════════════════════════════════════
# Tests Commandes système
# ═══════════════════════════════════════════════════════════════════════════════

test_command_validation() {
    test_group "Validation Commandes système"
    
    test_case "Commande disponible: bash"
    assert_true "phalanx_require_command 'bash'"
    
    test_case "Commande disponible: ls"
    assert_true "phalanx_require_command 'ls'"
    
    test_case "Commande disponible: cat"
    assert_true "phalanx_require_command 'cat'"
    
    test_case "Commande indisponible: nonexistent_command_xyz"
    assert_false "phalanx_require_command 'nonexistent_command_xyz'"
    
    test_case "Plusieurs commandes: toutes disponibles"
    assert_true "phalanx_require_commands 'bash' 'ls' 'cat'"
    
    test_case "Plusieurs commandes: une manquante"
    assert_false "phalanx_require_commands 'bash' 'nonexistent_xyz' 'cat'"
}

# ═══════════════════════════════════════════════════════════════════════════════
# Exécution des tests
# ═══════════════════════════════════════════════════════════════════════════════

main() {
    test_suite_start "PHALANX :: Validators Tests"
    
    test_ipv4_validation
    test_cidr_validation
    test_aws_ids_validation
    test_aws_regions
    test_aws_arn
    test_port_validation
    test_protocol_validation
    test_file_validation
    test_env_validation
    test_command_validation
    
    echo ""
    test_suite_end
}

main "$@"