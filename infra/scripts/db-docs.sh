#!/usr/bin/env bash
# Génère la documentation du schéma de la base (docs/database/schema/) à partir des changesets Liquibase.
# Demande Docker. Lancé à la main après un nouveau changeset, et par .github/workflows/api.yml, qui échoue
# si la documentation versionnée n'est pas à jour.
#
# Tout se passe dans un réseau Docker dédié, sans port publié : la base de développement et le port 5432
# ne sont jamais touchés. Conteneurs et réseau sont supprimés à la fin, même en cas d'échec.
set -euo pipefail

# Images fixées par leur empreinte : une étiquette peut être remplacée par une version piégée.
# Liquibase : même version que liquibase-core dans apps/api/gradle.lockfile (vérifié plus bas).
LIQUIBASE_VERSION=5.0.5
LIQUIBASE=liquibase/liquibase@sha256:215960c6d9530618ebd13d89fdd350df624b99c6f553d91a8ca4656baea2df1f
# tbls 1.97.0
TBLS=ghcr.io/k1low/tbls@sha256:4d602901a7f47821735d4cf75faf528ee300c40a4ed56dcd88c4cabf8403d1c3

# Pilote PostgreSQL : l'image de Liquibase 5 n'en contient plus. Même version que l'API, vérifié par sa somme
DRIVER_VERSION=42.7.15
DRIVER_SHA256=9776fca62dfc84f312d5c1aff9791f6f3cf56d518a8eca4a3a8dca7a95ef8881

cd "$(dirname "$0")/../.."
lockfile=apps/api/gradle.lockfile
changelog=apps/api/src/main/resources/db/changelog
output=docs/database/schema
compose=infra/docker-compose.dev.yml

# Les versions doivent suivre celles de l'API, sinon la documentation décrirait un autre schéma
for dependency in "org.liquibase:liquibase-core:$LIQUIBASE_VERSION=" "org.postgresql:postgresql:$DRIVER_VERSION="; do
  if ! grep -qF "$dependency" "$lockfile"; then
    echo "Version différente de $lockfile pour ${dependency%:*=} : mettre à jour $0." >&2
    exit 1
  fi
done

# PostgreSQL : même image que la base de développement, qui doit être la seule image postgres du Compose
postgres=$(sed -nE 's/^[[:space:]]*image:[[:space:]]*(postgres:[^[:space:]]+).*/\1/p' "$compose")
if [[ -z $postgres || $postgres == *$'\n'* ]]; then
  echo "Une seule image postgres attendue dans $compose." >&2
  exit 1
fi

if command -v sha256sum >/dev/null; then
  sha256() { sha256sum "$@"; }
else
  sha256() { shasum -a 256 "$@"; }
fi

# Noms uniques : deux lancements en parallèle ne se gênent pas. Tous les conteneurs sont nommés, pour être
# supprimés même si le client docker a été tué pendant un « docker run --rm »
id="wherely-db-docs-$$"
work=$(mktemp -d)
cleanup() {
  docker rm -f "$id-postgres" "$id-ready" "$id-liquibase" "$id-tbls" >/dev/null 2>&1 || true
  docker network rm "$id" >/dev/null 2>&1 || true
  # Dossier plat : pilote et pages générées, rien d'autre
  rm -f "$work"/*
  rmdir "$work" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

curl -fsSL -o "$work/postgresql.jar" \
  "https://repo1.maven.org/maven2/org/postgresql/postgresql/$DRIVER_VERSION/postgresql-$DRIVER_VERSION.jar"
if ! echo "$DRIVER_SHA256  $work/postgresql.jar" | sha256 -c - >/dev/null; then
  echo "Somme de contrôle inattendue pour le pilote PostgreSQL $DRIVER_VERSION." >&2
  exit 1
fi

docker network create "$id" >/dev/null
docker run -d --name "$id-postgres" --network "$id" --network-alias db \
  -e POSTGRES_DB=wherely -e POSTGRES_USER=wherely -e POSTGRES_PASSWORD=wherely \
  "$postgres" >/dev/null

# Par TCP : le serveur temporaire de l'initialisation n'écoute que sur le socket local
ready=false
for _ in $(seq 1 30); do
  if docker run --rm --name "$id-ready" --network "$id" "$postgres" pg_isready -q -h db -U wherely -d wherely; then
    ready=true
    break
  fi
  sleep 1
done
if [[ $ready != true ]]; then
  echo "PostgreSQL n'a pas démarré." >&2
  exit 1
fi

# Statistiques d'usage de Liquibase coupées : aucun appel sortant depuis le poste ou la CI
docker run --rm --name "$id-liquibase" --network "$id" \
  -e LIQUIBASE_ANALYTICS_ENABLED=false \
  -v "$PWD/$changelog:/liquibase/changelog:ro" \
  -v "$work/postgresql.jar:/liquibase/lib/postgresql.jar:ro" \
  "$LIQUIBASE" --show-banner=false --log-level=warning --search-path=/liquibase/changelog \
  update --changelog-file=db.changelog-master.yaml \
  --url=jdbc:postgresql://db:5432/wherely --username=wherely --password=wherely >/dev/null

# Écrit d'abord dans un dossier temporaire : docs/database/schema/ ne change que si tbls réussit
docker run --rm --name "$id-tbls" --network "$id" --user "$(id -u):$(id -g)" \
  -v "$PWD/infra/tbls.yml:/tbls.yml:ro" \
  -v "$work:/out" \
  -e TBLS_DSN="postgres://wherely:wherely@db:5432/wherely?sslmode=disable" \
  -e TBLS_DOC_PATH=/out \
  "$TBLS" doc --config /tbls.yml --force >/dev/null

# Le dossier est entièrement généré : tout autre fichier en est retiré (la CI signale alors sa
# suppression), et un sous-dossier, que ce script ne retire pas, le fait échouer
mkdir -p "$output"
for path in "$output"/* "$output"/.[!.]*; do
  if [[ -d $path ]]; then
    echo "Sous-dossier inattendu dans $output : $path. Ce dossier est entièrement généré." >&2
    exit 1
  fi
done
# Vérifié avant : rien n'est supprimé si le script échoue
for path in "$output"/* "$output"/.[!.]*; do
  [[ -e $path ]] && rm -f "$path"
done
cp "$work"/*.md "$output"/
echo "Documentation du schéma générée dans $output/."
