#!/usr/bin/env bash
# Serveur MCP Playwright : navigateur piloté par l'agent. Lancé par .mcp.json ; utilise Google Chrome.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../.." && pwd -P)

bin=$here/node_modules/.bin/playwright-mcp
if [[ ! -x "$bin" ]]; then
  echo "Playwright : serveur absent. Lancer « pnpm install » dans .claude/mcp." >&2
  exit 1
fi

# Profil isolé : aucun cookie ni session conservé entre deux lancements. Captures dans .playwright-mcp/,
# ignoré par Git.
# Origines limitées à l'application locale (front, API, Mailpit) : coupe le cas courant d'un lien vers un
# site tiers. Ce n'est pas une frontière de sécurité (redirections non couvertes, selon Playwright).
origins="http://localhost:5173;http://localhost:8080;http://localhost:8025"
exec "$bin" --isolated --output-dir "$root/.playwright-mcp" --allowed-origins "$origins"
