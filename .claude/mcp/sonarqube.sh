#!/usr/bin/env bash
# Serveur MCP SonarQube officiel, en lecture seule sur SonarCloud. Lancé par .mcp.json ; demande Docker.
set -euo pipefail

# 1.35.0.6306, fixée par son empreinte : une étiquette peut être remplacée par une version piégée.
# Versions et empreintes : https://hub.docker.com/r/sonarsource/sonarqube-mcp/tags
IMAGE=sonarsource/sonarqube-mcp@sha256:1268cc67f0f435c15499906dc912f3af740727f0c29661ec561bbff202d3e9c0

# Token : variable SONARQUBE_TOKEN, sinon trousseau macOS (README.md, « Serveurs MCP de l'agent »)
if [[ -z "${SONARQUBE_TOKEN:-}" ]] && command -v security >/dev/null; then
  SONARQUBE_TOKEN=$(security find-generic-password -s wherely-sonarqube -w 2>/dev/null || true)
fi
if [[ -z "${SONARQUBE_TOKEN:-}" ]]; then
  echo "SonarQube : aucun token. Le ranger dans le trousseau (README.md, « Serveurs MCP de l'agent »)." >&2
  exit 1
fi

# Lecture seule : accepter ou fermer une alerte reste une décision humaine. Outils limités pour
# encombrer moins le contexte (le jeu « projects » est toujours actif). Télémétrie coupée.
export SONARQUBE_TOKEN
export SONARQUBE_ORG=${SONARQUBE_ORG:-olivierbretaud}
export SONARQUBE_TOOLSETS=issues,quality-gates,measures,coverage
export SONARQUBE_READ_ONLY=true
export TELEMETRY_DISABLED=true

# -e sans valeur : le token passe par l'environnement, jamais par la ligne de commande
exec docker run --init -i --rm \
  -e SONARQUBE_TOKEN -e SONARQUBE_ORG -e SONARQUBE_TOOLSETS -e SONARQUBE_READ_ONLY -e TELEMETRY_DISABLED \
  "$IMAGE"
