#!/usr/bin/env bash
# Cherche les failles connues dans les dépendances de l'API, du front et des serveurs MCP de l'agent.
# Demande Docker.
# Échoue sur une faille haute ou critique qui a un correctif. Lancé par .github/workflows/dependencies.yml.
set -euo pipefail

# Trivy 0.77.0, fixé par son empreinte : une étiquette peut être remplacée par une version piégée
TRIVY=ghcr.io/aquasecurity/trivy@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36

cd "$(dirname "$0")/../.."
api=apps/api/gradle.lockfile
web=apps/web/pnpm-lock.yaml
mcp=.claude/mcp/pnpm-lock.yaml

for file in "$api" "$web" "$mcp"; do
  if [[ ! -f $file ]]; then
    echo "Fichier introuvable : $file" >&2
    exit 1
  fi
done

report=$(mktemp)
trap 'rm -f "$report"' EXIT

# Seuls ces fichiers sont montés : Trivy n'a accès ni au code ni aux .env
docker run --rm \
  -v "$PWD/$api:/src/$api:ro" \
  -v "$PWD/$web:/src/$web:ro" \
  -v "$PWD/$mcp:/src/$mcp:ro" \
  "$TRIVY" fs --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 --no-progress /src |
  tee "$report"

# Trivy ignore sans erreur un fichier vide ou illisible : le contrôle serait vert sans rien avoir vérifié
for file in "$api" "$web" "$mcp"; do
  if ! grep -qF "$file" "$report"; then
    echo "Fichier non analysé par Trivy : $file" >&2
    exit 1
  fi
done
