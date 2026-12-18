# Carnet de voyage (nom provisoire)

> Le nom définitif du produit n'est pas encore arrêté (voir ADR-25).

Application de carnet de voyage : à partir des photos d'un voyage, l'application lit les données EXIF (position GPS, date de prise de vue), reconstitue l'itinéraire sur une carte et une timeline jour par jour, et permet de partager le voyage avec ses compagnons.

## Organisation du dépôt

Monorepo d'applications indépendantes (ADR-5) : chaque application s'installe, se teste et se construit depuis son propre dossier, sans outillage commun à la racine. Leur seul lien est le contrat OpenAPI, généré par l'API.

```txt
apps/
  api/            backend Java / Spring Boot (Gradle), contrat openapi.json
  web/            front React + Vite (PWA), client TypeScript généré depuis le contrat
infra/            Docker Compose, Caddy, Ansible, scripts d'exploitation
docs/             cahier des charges, spécifications, modèle de données
.github/workflows CI : une vérification par application, les dépendances et le titre de PR
```

Les décisions d'architecture (ADR) sont tenues dans Notion : [Décisions d'architecture](https://app.notion.com/p/41eb1edbc9ba8105aeefcab6150fee3c).

## Prérequis

| Outil | Version |
| --- | --- |
| Java | 25 (LTS) |
| Node.js | 24.15 ou plus (LTS) ; avec nvm : `nvm install` dans `apps/web` |
| pnpm | 10 |
| Docker + Docker Compose | récent |
| jq | récent, pour les hooks de Claude Code uniquement ; fourni avec macOS récent, sinon `brew install jq` ou `apt install jq` |

## Démarrage

### API

Depuis la racine du dépôt :

```sh
docker compose -f infra/docker-compose.dev.yml up -d  # PostgreSQL et Mailpit
cd apps/api
./gradlew bootRun                                     # API
```

L'API répond sur <http://localhost:8080/actuator/health>. Si le port 8080 est déjà pris, définir `SERVER_PORT` dans `apps/api/.env`. Si le port 5432 est déjà pris, voir [Dépannage](#dépannage). Au démarrage, l'API applique les changesets Liquibase à la base. Les e-mails de développement sont visibles dans Mailpit : <http://localhost:8025>.

Tests et build, depuis `apps/api` : `./gradlew build`. Docker doit tourner : les tests démarrent leur propre PostgreSQL. Image Docker, depuis la racine : `docker build apps/api`.

### Web

Dans un autre terminal, depuis la racine du dépôt :

```sh
cd apps/web
pnpm install
pnpm dev
```

Le front répond sur <http://localhost:5173>. Il n'appelle pas encore l'API.

Vérifications, depuis `apps/web` : `pnpm lint`, `pnpm test` et `pnpm build`. Image Docker, depuis la racine : `docker build apps/web`.

### Contrat OpenAPI

Après une modification d'endpoint, régénérer le contrat puis les types du front, et commiter les deux fichiers. La CI échoue s'ils ne sont pas à jour. PostgreSQL doit être démarré, comme pour lancer l'API.

```sh
(cd apps/api && ./gradlew generateOpenApiDocs)   # apps/api/openapi.json
(cd apps/web && pnpm gen:api)                    # apps/web/src/api/generated/schema.ts
```

### Dépendances

Les versions exactes des dépendances sont figées dans `apps/api/gradle.lockfile` (hors plugins Gradle) et `apps/web/pnpm-lock.yaml`. Les mises à jour se font à la main. Après un changement de dépendance dans `apps/api/build.gradle.kts`, mettre le fichier à jour et le commiter :

```sh
(cd apps/api && ./gradlew dependencies --write-locks)
```

La CI cherche les failles connues dans ces deux fichiers, sur chaque PR qui change des dépendances et une fois par semaine. Elle échoue sur une faille haute ou critique qui a un correctif. Ne sont pas contrôlés : les outils de développement du front (`devDependencies`) et les plugins Gradle. Même contrôle en local, avec Docker, depuis la racine :

```sh
infra/scripts/check-dependencies.sh
```

## Configuration locale

Aucun fichier `.env` à la racine : chaque application porte ses variables.

| Fichier versionné | Rôle | Fichier local, jamais versionné |
| --- | --- | --- |
| `apps/api/.env.example` | Modèle des variables de l'API, avec des valeurs fictives | `apps/api/.env` |
| `apps/web/.env` | Valeurs publiques du front (`VITE_BRAND_*`), sans secret | `apps/web/.env.local` |
| `infra/.env.example` | Modèle des secrets de production | `/opt/wherely/.env` sur le serveur |
| aucun | Port local de PostgreSQL (`POSTGRES_PORT`), seulement si 5432 est déjà pris | `infra/.env` |

`.claude/settings.local.json` est aussi propre à chaque poste et n'est jamais versionné.

## Dépannage

### Le port 5432 est déjà pris

Symptômes, quand un autre PostgreSQL tourne sur le poste :

- `docker compose … up` échoue avec `address already in use` ou `port is already allocated`, et Mailpit ne démarre pas non plus ;
- l'API s'arrête au démarrage, pendant l'étape Liquibase, avec `FATAL: password authentication failed for user "wherely"`. Les identifiants sont bons : l'API s'est connectée à l'autre PostgreSQL.

Voir qui occupe le port, et l'état des conteneurs :

```sh
sudo lsof -nP -iTCP:5432 -sTCP:LISTEN
docker ps -a
```

Deux solutions : arrêter l'autre PostgreSQL, ou choisir un autre port pour celui du projet. Dans ce cas, créer `infra/.env` avec une seule ligne, sans partir de `infra/.env.example`, réservé à la production :

```properties
POSTGRES_PORT=5433
```

Docker Compose et l'API lisent tous les deux ce fichier. Relancer ensuite `docker compose -f infra/docker-compose.dev.yml up -d`, depuis la racine, puis l'API. Les données sont conservées.

Si le mauvais port est toujours utilisé, vérifier que :

- `apps/api/.env` ne contient ni `DATABASE_URL`, ni un ancien `POSTGRES_PORT` ;
- ni l'une ni l'autre n'est définie dans le terminal, qui l'emporte sur les fichiers ;
- l'API est lancée depuis `apps/api`, y compris par l'IDE : les fichiers `.env` sont cherchés à partir de ce dossier.
