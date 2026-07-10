#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════════
# 🧪 PHALANX Test Mocks :: AWS Simulation
# ═══════════════════════════════════════════════════════════════════════════════
# Simule les appels AWS CLI et les services externes pour les tests
# Usage: source test_mocks.sh
# ═══════════════════════════════════════════════════════════════════════════════

# Guard double sourcing
[[ -n "${_PHALANX_TEST_MOCKS_LOADED:-}" ]] && return 0
declare -gr _PHALANX_TEST_MOCKS_LOADED=1

# ═══════════════════════════════════════════════════════════════════════════════
# Configuration des mocks
# ═══════════════════════════════════════════════════════════════════════════════

# Active/désactive les mocks
declare -g MOCK_AWS_ENABLED="${MOCK_AWS_ENABLED:-true}"
declare -g MOCK_NETWORK_ENABLED="${MOCK_NETWORK_ENABLED:-true}"

# Données simulées
declare -g MOCK_PUBLIC_IP="203.0.113.42"
declare -g MOCK_INSTANCE_ID="i-0123456789abcdef0"
declare -g MOCK_INSTANCE_NAME="test-instance"
declare -g MOCK_INSTANCE_IP="10.0.1.100"
declare -g MOCK_SG_ID="sg-0123456789abcdef0"
declare -g MOCK_VPC_ID="vpc-0123456789abcdef0"
declare -g MOCK_REGION="us-east-1"
declare -g MOCK_PROFILE="default"

# Comportement des mocks
declare -g MOCK_AWS_SHOULD_FAIL="${MOCK_AWS_SHOULD_FAIL:-false}"
declare -g MOCK_AWS_ERROR_MESSAGE="Mock AWS Error"
declare -g MOCK_NETWORK_SHOULD_FAIL="${MOCK_NETWORK_SHOULD_FAIL:-false}"

# Compteurs d'appels (pour vérification)
declare -gi MOCK_AWS_CALL_COUNT=0
declare -gi MOCK_CURL_CALL_COUNT=0
declare -ga MOCK_AWS_CALLS=()
declare -ga MOCK_CURL_CALLS=()

# ═══════════════════════════════════════════════════════════════════════════════
# Reset des mocks
# ═══════════════════════════════════════════════════════════════════════════════

mock_reset() {
    MOCK_AWS_CALL_COUNT=0
    MOCK_CURL_CALL_COUNT=0
    MOCK_AWS_CALLS=()
    MOCK_CURL_CALLS=()
    MOCK_AWS_SHOULD_FAIL=false
    MOCK_NETWORK_SHOULD_FAIL=false
}

# ═══════════════════════════════════════════════════════════════════════════════
# Mock AWS CLI
# ═══════════════════════════════════════════════════════════════════════════════

# Remplace la commande aws
mock_aws() {
    ((MOCK_AWS_CALL_COUNT++))
    MOCK_AWS_CALLS+=("$*")
    
    if [[ "$MOCK_AWS_SHOULD_FAIL" == "true" ]]; then
        echo "$MOCK_AWS_ERROR_MESSAGE" >&2
        return 1
    fi
    
    local service="$1"
    shift
    local action="$1"
    shift
    
    case "$service" in
        sts)
            _mock_aws_sts "$action" "$@"
            ;;
        ec2)
            _mock_aws_ec2 "$action" "$@"
            ;;
        *)
            echo "Mock: Service non supporté: $service" >&2
            return 1
            ;;
    esac
}

_mock_aws_sts() {
    local action="$1"
    shift
    
    case "$action" in
        get-caller-identity)
            cat << EOF
{
    "UserId": "AIDAEXAMPLE123456789",
    "Account": "123456789012",
    "Arn": "arn:aws:iam::123456789012:user/test-user"
}
EOF
            ;;
        *)
            return 1
            ;;
    esac
}

_mock_aws_ec2() {
    local action="$1"
    shift
    
    case "$action" in
        describe-instances)
            _mock_ec2_describe_instances "$@"
            ;;
        describe-security-groups)
            _mock_ec2_describe_security_groups "$@"
            ;;
        authorize-security-group-ingress)
            _mock_ec2_authorize_sg "$@"
            ;;
        revoke-security-group-ingress)
            _mock_ec2_revoke_sg "$@"
            ;;
        *)
            echo "Mock: Action EC2 non supportée: $action" >&2
            return 1
            ;;
    esac
}

_mock_ec2_describe_instances() {
    local filters=""
    local instance_ids=""
    
    # Parse les arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --filters)
                filters="$2"
                shift 2
                ;;
            --instance-ids)
                instance_ids="$2"
                shift 2
                ;;
            *)
                shift
                ;;
        esac
    done
    
    # Retourne une instance mock
    cat << EOF
{
    "Reservations": [
        {
            "Instances": [
                {
                    "InstanceId": "${MOCK_INSTANCE_ID}",
                    "InstanceType": "t3.micro",
                    "State": {
                        "Code": 16,
                        "Name": "running"
                    },
                    "PublicIpAddress": "${MOCK_INSTANCE_IP}",
                    "PrivateIpAddress": "10.0.1.50",
                    "SecurityGroups": [
                        {
                            "GroupId": "${MOCK_SG_ID}",
                            "GroupName": "test-sg"
                        }
                    ],
                    "Tags": [
                        {
                            "Key": "Name",
                            "Value": "${MOCK_INSTANCE_NAME}"
                        }
                    ],
                    "VpcId": "${MOCK_VPC_ID}"
                }
            ]
        }
    ]
}
EOF
}

_mock_ec2_describe_security_groups() {
    cat << EOF
{
    "SecurityGroups": [
        {
            "GroupId": "${MOCK_SG_ID}",
            "GroupName": "test-sg",
            "Description": "Test Security Group",
            "VpcId": "${MOCK_VPC_ID}",
            "IpPermissions": [
                {
                    "IpProtocol": "tcp",
                    "FromPort": 22,
                    "ToPort": 22,
                    "IpRanges": [
                        {
                            "CidrIp": "10.0.0.0/8",
                            "Description": "Internal"
                        }
                    ]
                }
            ],
            "IpPermissionsEgress": [
                {
                    "IpProtocol": "-1",
                    "IpRanges": [
                        {
                            "CidrIp": "0.0.0.0/0"
                        }
                    ]
                }
            ]
        }
    ]
}
EOF
}

_mock_ec2_authorize_sg() {
    # Simule succès
    cat << EOF
{
    "Return": true,
    "SecurityGroupRules": [
        {
            "SecurityGroupRuleId": "sgr-0123456789abcdef0",
            "GroupId": "${MOCK_SG_ID}",
            "IpProtocol": "tcp",
            "FromPort": 22,
            "ToPort": 22,
            "CidrIpv4": "${MOCK_PUBLIC_IP}/32"
        }
    ]
}
EOF
}

_mock_ec2_revoke_sg() {
    # Simule succès
    cat << EOF
{
    "Return": true
}
EOF
}

# ═══════════════════════════════════════════════════════════════════════════════
# Mock curl (pour IP publique et IMDS)
# ═══════════════════════════════════════════════════════════════════════════════

mock_curl() {
    ((MOCK_CURL_CALL_COUNT++))
    MOCK_CURL_CALLS+=("$*")
    
    if [[ "$MOCK_NETWORK_SHOULD_FAIL" == "true" ]]; then
        return 1
    fi
    
    local url=""
    local method="GET"
    local headers=()
    
    # Parse les arguments curl
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -X)
                method="$2"
                shift 2
                ;;
            -H)
                headers+=("$2")
                shift 2
                ;;
            -s|-f|--silent|--fail|-S|-L)
                shift
                ;;
            -m|--max-time|--connect-timeout)
                shift 2
                ;;
            -o)
                shift 2
                ;;
            http*|https*)
                url="$1"
                shift
                ;;
            *)
                shift
                ;;
        esac
    done
    
    # Route selon l'URL
    case "$url" in
        *checkip.amazonaws.com*)
            echo "$MOCK_PUBLIC_IP"
            ;;
        *ipinfo.io/ip*)
            echo "$MOCK_PUBLIC_IP"
            ;;
        *ifconfig.me*)
            echo "$MOCK_PUBLIC_IP"
            ;;
        *api.ipify.org*)
            echo "$MOCK_PUBLIC_IP"
            ;;
        *icanhazip.com*)
            echo "$MOCK_PUBLIC_IP"
            ;;
        *169.254.169.254/latest/api/token*)
            # IMDS token
            echo "mock-imds-token-123456"
            ;;
        *169.254.169.254/latest/meta-data/instance-id*)
            echo "$MOCK_INSTANCE_ID"
            ;;
        *169.254.169.254/latest/meta-data/local-ipv4*)
            echo "10.0.1.50"
            ;;
        *169.254.169.254/latest/meta-data/public-ipv4*)
            echo "$MOCK_INSTANCE_IP"
            ;;
        *169.254.169.254/latest/meta-data/placement/region*)
            echo "$MOCK_REGION"
            ;;
        *169.254.169.254*)
            # IMDS générique - retourne instance-id par défaut
            echo "$MOCK_INSTANCE_ID"
            ;;
        *)
            echo "Mock curl: URL non reconnue: $url" >&2
            return 1
            ;;
    esac
}

# ═══════════════════════════════════════════════════════════════════════════════
# Mock SSH et SSHFS
# ═══════════════════════════════════════════════════════════════════════════════

mock_ssh() {
    MOCK_SSH_CALLS+=("$*")
    
    if [[ "$MOCK_SSH_SHOULD_FAIL" == "true" ]]; then
        return 1
    fi
    
    # Simule une connexion réussie
    # Si la commande contient "echo OK", retourne OK
    if [[ "$*" == *"echo OK"* ]]; then
        echo "OK"
    fi
    
    return 0
}

mock_sshfs() {
    MOCK_SSHFS_CALLS+=("$*")
    
    if [[ "$MOCK_SSHFS_SHOULD_FAIL" == "true" ]]; then
        return 1
    fi
    
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Mock systemctl
# ═══════════════════════════════════════════════════════════════════════════════

mock_systemctl() {
    local action="$1"
    local service="$2"
    
    case "$action" in
        is-active)
            case "$service" in
                sshd|ssh)
                    echo "active"
                    return 0
                    ;;
                fail2ban)
                    echo "active"
                    return 0
                    ;;
                *)
                    echo "inactive"
                    return 1
                    ;;
            esac
            ;;
        is-enabled)
            return 0
            ;;
        *)
            return 0
            ;;
    esac
}

# ═══════════════════════════════════════════════════════════════════════════════
# Installation des mocks
# ═══════════════════════════════════════════════════════════════════════════════

install_mocks() {
    # Crée des fonctions qui remplaceront les commandes
    if [[ "$MOCK_AWS_ENABLED" == "true" ]]; then
        # Override aws command
        aws() { mock_aws "$@"; }
        export -f aws
    fi
    
    if [[ "$MOCK_NETWORK_ENABLED" == "true" ]]; then
        # Override curl command
        curl() { mock_curl "$@"; }
        export -f curl
    fi
}

uninstall_mocks() {
    unset -f aws 2>/dev/null || true
    unset -f curl 2>/dev/null || true
}

# ═══════════════════════════════════════════════════════════════════════════════
# Helpers de vérification
# ═══════════════════════════════════════════════════════════════════════════════

# Vérifie qu'un appel AWS a été fait
mock_assert_aws_called() {
    local pattern="${1:-}"
    
    if (( MOCK_AWS_CALL_COUNT == 0 )); then
        echo "Assertion failed: AWS n'a pas été appelé"
        return 1
    fi
    
    if [[ -n "$pattern" ]]; then
        for call in "${MOCK_AWS_CALLS[@]}"; do
            if [[ "$call" == *"$pattern"* ]]; then
                return 0
            fi
        done
        echo "Assertion failed: Aucun appel AWS ne contient '$pattern'"
        return 1
    fi
    
    return 0
}

# Vérifie le nombre d'appels AWS
mock_assert_aws_call_count() {
    local expected="$1"
    
    if (( MOCK_AWS_CALL_COUNT != expected )); then
        echo "Assertion failed: Attendu $expected appels AWS, obtenu $MOCK_AWS_CALL_COUNT"
        return 1
    fi
    
    return 0
}

# Vérifie qu'un appel curl a été fait
mock_assert_curl_called() {
    local pattern="${1:-}"
    
    if (( MOCK_CURL_CALL_COUNT == 0 )); then
        echo "Assertion failed: curl n'a pas été appelé"
        return 1
    fi
    
    if [[ -n "$pattern" ]]; then
        for call in "${MOCK_CURL_CALLS[@]}"; do
            if [[ "$call" == *"$pattern"* ]]; then
                return 0
            fi
        done
        echo "Assertion failed: Aucun appel curl ne contient '$pattern'"
        return 1
    fi
    
    return 0
}

# ═══════════════════════════════════════════════════════════════════════════════
# Scénarios prédéfinis
# ═══════════════════════════════════════════════════════════════════════════════

# Configure un scénario de succès total
mock_scenario_success() {
    mock_reset
    MOCK_AWS_SHOULD_FAIL=false
    MOCK_NETWORK_SHOULD_FAIL=false
}

# Configure un scénario d'échec AWS
mock_scenario_aws_failure() {
    mock_reset
    MOCK_AWS_SHOULD_FAIL=true
    MOCK_AWS_ERROR_MESSAGE="${1:-AWS Error: Access Denied}"
}

# Configure un scénario d'échec réseau
mock_scenario_network_failure() {
    mock_reset
    MOCK_NETWORK_SHOULD_FAIL=true
}

# Configure un scénario sans instance trouvée
mock_scenario_no_instance() {
    mock_reset
    # Override temporaire pour retourner une liste vide
    _mock_ec2_describe_instances() {
        cat << 'EOF'
{
    "Reservations": []
}
EOF
    }
}

# ═══════════════════════════════════════════════════════════════════════════════
# EOF
# ═══════════════════════════════════════════════════════════════════════════════