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

Les versions exactes des dépendances sont figées dans `apps/api/gradle.lockfile` (hors plugins Gradle), `apps/web/pnpm-lock.yaml` et `.claude/mcp/pnpm-lock.yaml` (serveurs MCP de l'agent). Les mises à jour se font à la main. Après un changement de dépendance dans `apps/api/build.gradle.kts`, mettre le fichier à jour et le commiter :

```sh
(cd apps/api && ./gradlew dependencies --write-locks)
```

La CI cherche les failles connues dans ces trois fichiers, sur chaque PR qui change des dépendances et une fois par semaine. Elle échoue sur une faille haute ou critique qui a un correctif. Ne sont pas contrôlés : les outils de développement du front (`devDependencies`) et les plugins Gradle. Même contrôle en local, avec Docker, depuis la racine :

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

## Serveurs MCP de l'agent

`.mcp.json` déclare quatre serveurs pour Claude Code : trois lancés par les scripts de `.claude/mcp/`, et le serveur hébergé de Notion. Claude Code demande d'approuver chacun au premier lancement ; `/mcp` affiche leur état. Ensuite, l'agent utilise `sonarqube` et `postgres` sans confirmation, puisqu'ils ne font que lire. `notion` aussi, écritures comprises : ses droits sont limités par le partage des pages dans Notion, et les suppressions sont refusées. `playwright` n'est pas autorisé d'office, et ouvrir une adresse, exécuter du code dans la page ou y envoyer un fichier demande toujours une confirmation (`.claude/settings.json`).

| Serveur | Rôle | Demande |
| --- | --- | --- |
| `sonarqube` | Lire les alertes, le quality gate et la couverture sur SonarCloud, en lecture seule | Docker, un token SonarCloud |
| `postgres` | Interroger la base locale de développement, en lecture seule | la base de `infra/docker-compose.dev.yml` |
| `notion` | Lire et mettre à jour le backlog ; lire le cahier des charges, les spécifications et les ADR dans Notion | un compte Notion dédié à l'agent, invité sur les seules pages du projet |
| `playwright` | Ouvrir l'application locale dans Google Chrome, avec un profil vide à chaque lancement ; seules les adresses locales du front, de l'API et de Mailpit sont chargées | Google Chrome |

Installation, une fois, puis après chaque changement de `.claude/mcp/package.json` :

```sh
(cd .claude/mcp && pnpm install)
```

**Token SonarCloud.** Le créer dans SonarCloud (My Account → Security, type « User token »), puis le ranger dans le trousseau macOS. La commande demande le token sans l'afficher ni le garder dans l'historique :

```sh
security add-generic-password -s wherely-sonarqube -a "$USER" -w
```

Ailleurs que sur macOS, ou pour un autre token, définir `SONARQUBE_TOKEN` dans l'environnement de Claude Code : cette variable passe avant le trousseau, mais elle est visible par toutes les commandes que lance l'agent. Préférer le trousseau. L'agent n'a pas le droit de lire le trousseau (`security find-generic-password`), ni d'inspecter un conteneur (`docker inspect`, `docker exec`), où le token est visible. Ne jamais écrire le token dans un fichier du dépôt.

**Rôle en lecture seule de la base.** Le serveur `postgres` se connecte avec le rôle `wherely_readonly`, qui peut lire toutes les tables, y compris celles créées plus tard, et n'en modifier aucune. Il est créé automatiquement avec une base neuve. Sur une base déjà créée, le créer une fois, depuis la racine, sans toucher aux données :

```sh
docker compose -f infra/docker-compose.dev.yml exec -T postgres psql -U wherely -d wherely < infra/postgres/init/readonly-role.sql
```

Le serveur `postgres` prend le même port que l'API : `POSTGRES_PORT` du terminal, sinon celui de `infra/.env`, sinon 5432.

**Notion.** Le serveur `notion` est le serveur hébergé de Notion (`https://mcp.notion.com/mcp`). Il agit avec le compte Notion qui s'y connecte, et c'est Notion qui décide de ce que l'agent voit et modifie. Le dépôt n'ajoute que deux règles : aucune suppression, et le connecteur Notion de claude.ai refusé. L'agent utilise donc **un compte Notion dédié**, jamais le compte personnel d'un membre, qui verrait tout son workspace.

1. Créer un compte Notion pour l'agent, avec sa propre adresse e-mail.
2. Ne pas l'ajouter comme membre du workspace : un membre voit les teamspaces ouverts. Le **partager comme invité** sur les seules pages utiles, avec « Partager » en haut de chaque page :

   | Page ou base | Accès |
   | --- | --- |
   | Backlog (avec la base « Tâches Wherely » et les pages des sprints) | Peut modifier |
   | Cahier des charges (la référence reste `docs/spec.md`) | Peut lire |
   | Décisions d'architecture (ADR) | Peut lire |
   | Spécifications | Peut lire |

   Un partage s'étend aux sous-pages. Tout ce qui n'est pas partagé reste invisible pour l'agent, même avec son lien. Notion n'a pas de niveau qui permette de modifier sans permettre de supprimer : seules les suppressions sont donc interdites dans Claude Code (`.claude/settings.json` refuse `notion-delete-pages`, `notion-delete-databases` et `notion-delete-comment`). Une suppression se fait à la main, dans Notion.
3. Pour donner ou retirer un accès plus tard, changer le partage dans Notion : rien à modifier dans le dépôt.
4. Dans Claude Code, `/mcp`, puis `notion` et « Authenticate » : se connecter avec le compte de l'agent, et choisir le workspace du projet.
5. Vérifier : demander à l'agent d'ouvrir une page non partagée ; Notion doit répondre qu'elle est introuvable.

Aucun jeton : la connexion se fait par OAuth et reste sur le poste. Le connecteur Notion de claude.ai est interdit dans ce projet (`.claude/settings.json`), car il utilise le compte personnel de la personne connectée, avec tous ses droits.

Si le serveur Notion était déjà déclaré pour ce dossier (`claude mcp list` l'affiche deux fois), retirer l'ancienne déclaration : `claude mcp remove notion -s local`. Cette commande ne touche pas au connecteur Notion de l'application Claude (Desktop, claude.ai), qui garde ses propres réglages.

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
