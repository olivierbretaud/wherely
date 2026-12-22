#!/usr/bin/env bash
# Serveur MCP PostgreSQL (DBHub), en lecture seule sur la base locale de développement. Lancé par .mcp.json.
# La protection est le rôle wherely_readonly (infra/postgres/init/readonly-role.sql) ; le mode lecture
# seule de DBHub n'est qu'un garde-fou en plus.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../.." && pwd -P)

# Même port que Docker Compose et l'API : variable du terminal, sinon POSTGRES_PORT de infra/.env, sinon 5432.
# Seule cette clé est lue dans infra/.env.
if [[ -z "${POSTGRES_PORT:-}" && -f "$root/infra/.env" ]]; then
  POSTGRES_PORT=$(sed -nE 's/^[[:space:]]*POSTGRES_PORT[[:space:]]*[=:][[:space:]]*//p' "$root/infra/.env" | tail -n 1 | tr -d "\"' \r")
fi
export POSTGRES_PORT=${POSTGRES_PORT:-5432}
if [[ ! "$POSTGRES_PORT" =~ ^[0-9]+$ ]]; then
  echo "PostgreSQL : POSTGRES_PORT invalide." >&2
  exit 1
fi

bin=$here/node_modules/.bin/dbhub
if [[ ! -x "$bin" ]]; then
  echo "PostgreSQL : DBHub absent. Lancer « pnpm install » dans .claude/mcp." >&2
  exit 1
fi

# DBHub charge le .env de son dossier courant (il n'y en a pas dans .claude/mcp) et lit DSN dans
# l'environnement : seule la configuration de dbhub.toml doit compter
cd "$here"
exec env -u DSN "$bin" --transport stdio --config "$here/dbhub.toml"
