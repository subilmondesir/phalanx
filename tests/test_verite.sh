#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# 🧪 PHALANX Tests :: vérité publique — le README ne décrit que ce qui existe. Une divergence est un ÉCHEC.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHALANX_ROOT="$(dirname "$SCRIPT_DIR")"; export PHALANX_ROOT
source "${SCRIPT_DIR}/test_framework.sh"

test_commandes_du_readme() {
    test_group "Commandes du README = commandes de l'aide"
    local aide cmd
    aide="$(env -i PATH="$PATH" HOME=/nonexistent "${PHALANX_ROOT}/phalanx" --help 2>&1 | sed 's/\x1b\[[0-9;]*m//g')"
    for readme in README.md README.en.md; do
        # les noms entre `…` en première colonne du tableau « Commandes »
        while IFS= read -r cmd; do
            [[ -z "$cmd" ]] && continue
            test_case "$readme : « $cmd » figure dans phalanx --help"
            assert_contains "$aide" "    $cmd "
        done < <(sed -n 's/^| `\([a-z]*\)`\( · `\([a-z]*\)`\)\? |.*/\1\n\3/p' "${PHALANX_ROOT}/$readme" | sort -u)
    done
    # et inversement : chaque commande de l'aide est dite dans le README
    while IFS= read -r cmd; do
        test_case "commande « $cmd » de l'aide dite dans README.md"
        assert_contains "$(cat "${PHALANX_ROOT}/README.md")" "\`$cmd\`"
    done < <(printf '%s\n' "$aide" | sed -n '/^COMMANDS/,/^GLOBAL/p' | awk 'NF && $1!="COMMANDS" && $1!="GLOBAL" {print $1}')
}

test_chemins_cites() {
    test_group "Chemins cités par la documentation = fichiers présents"
    local f p
    for f in README.md README.en.md docs/README.md; do
        while IFS= read -r p; do
            test_case "$f cite ${p} : le fichier existe"
            assert_file_exists "${PHALANX_ROOT}/${p}"
        done < <(grep -o '\(core\|commands\|tests\)/[A-Za-z_]*\.sh' "${PHALANX_ROOT}/$f" | sort -u)
    done
}

test_version_unique() {
    test_group "Une seule version"
    local v c
    v="$(grep -o 'PHALANX_VERSION="[^"]*"' "${PHALANX_ROOT}/core/config.sh" | cut -d'"' -f2)"
    c="$(grep -o '^## \[[0-9.]*\]' "${PHALANX_ROOT}/CHANGELOG.md" | head -1 | tr -d '#[] ')"
    test_case "version du code ($v) = dernière entrée du CHANGELOG ($c)"
    assert_equals "$c" "$v"
    test_case "README annonce la version du code"
    assert_contains "$(cat "${PHALANX_ROOT}/README.md")" "version ${v}"
    test_case "install.sh annonce la version du code"
    assert_contains "$(cat "${PHALANX_ROOT}/install.sh")" "VERSION=\"${v}\""
}

test_licence() {
    test_group "Licence"
    test_case "LICENSE est Apache-2.0"
    assert_contains "$(head -5 "${PHALANX_ROOT}/LICENSE")" "Apache License"
    test_case "aucun README ne dit MIT"
    local mit; mit="$(grep -l 'License-MIT\|MIT License' "${PHALANX_ROOT}"/README*.md "${PHALANX_ROOT}/docs/README.md" 2>/dev/null || true)"
    assert_empty "$mit"
    test_case "chaque source porte l'en-tête SPDX"
    local sans; sans="$(grep -L 'SPDX-License-Identifier: Apache-2.0' "${PHALANX_ROOT}"/phalanx "${PHALANX_ROOT}"/install.sh "${PHALANX_ROOT}"/core/*.sh "${PHALANX_ROOT}"/commands/*.sh "${PHALANX_ROOT}"/tests/*.sh || true)"
    assert_empty "$sans"
}

test_pas_de_tube() {
    test_group "Pas d'installation par tube vers un shell"
    test_case "aucun « curl … | bash » dans README ni install.sh"
    local hit; hit="$(grep -nE 'curl[^|]*\|[[:space:]]*(sudo )?bash' "${PHALANX_ROOT}"/README*.md "${PHALANX_ROOT}"/install.sh | grep -v 'pas de «\|No more\|Plus de\|(pas de' || true)"
    assert_empty "$hit"
}

test_marque_et_promesses() {
    test_group "Marque de tiers, documents périmés, promesses (revue de licences)"
    local hit
    test_case "aucun fichier ne présente le produit comme une « suite » d'un fournisseur de nuage (suggestion d'affiliation)"
    hit="$(grep -rIl 'Guardian Infrastructure Suite' "${PHALANX_ROOT}" --exclude-dir=.git --exclude=CHANGELOG.md --exclude=test_verite.sh || true)"
    assert_empty "$hit"
    test_case "docs/README.md ne reprend pas l'ancienne version ni des options qui n'existent plus"
    hit="$(grep -nE 'v1\.0\.0|--enable-fail2ban|--firewall-only' "${PHALANX_ROOT}/docs/README.md" || true)"
    assert_empty "$hit"
    test_case "README.md dit, en tête, que le geste n'est éprouvé que sur Ubuntu 24.04"
    assert_contains "$(head -12 "${PHALANX_ROOT}/README.md")" "Ubuntu 24.04"
    test_case "README.en.md says, at the top, that it is only tested on Ubuntu 24.04"
    assert_contains "$(head -12 "${PHALANX_ROOT}/README.en.md")" "Ubuntu 24.04"
    test_case "aucune promesse d'empreinte à l'installation tant qu'install.sh n'en vérifie aucune"
    if ! grep -q 'sha256' "${PHALANX_ROOT}/install.sh"; then
        hit="$(grep -niE 'avec empreinte|with a digest' "${PHALANX_ROOT}"/README*.md || true)"
        assert_empty "$hit"
    fi
}

test_workflows_lisibles() {
    test_group "Workflows GitHub : un nom d'étape ne contient pas « : » hors guillemets"
    test_case "aucun « name: … : … » non guillemeté (YAML invalide : le workflow ne démarre pas, aucune étape ne tourne)"
    local hit; hit="$(grep -nE '^[[:space:]]*(- )?name:[[:space:]]+[^"'"'"'[:space:]].*:[[:space:]]' "${PHALANX_ROOT}"/.github/workflows/*.yml || true)"
    assert_empty "$hit"
}

main() {
    test_suite_start "PHALANX :: Vérité publique"
    test_commandes_du_readme
    test_chemins_cites
    test_version_unique
    test_licence
    test_pas_de_tube
    test_marque_et_promesses
    test_workflows_lisibles
    echo ""
    test_suite_end
}
main "$@"
