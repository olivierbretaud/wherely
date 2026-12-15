# Carnet de voyage (nom provisoire)

> Le nom définitif du produit n'est pas encore arrêté (voir ADR-25).

Application de carnet de voyage : à partir des photos d'un voyage, l'application lit les données EXIF (position GPS, date de prise de vue), reconstitue l'itinéraire sur une carte et une timeline jour par jour, et permet de partager le voyage avec ses compagnons.

## Organisation du dépôt

Monorepo d'applications indépendantes ([ADR-5](docs/adr/0005-monorepo-applications-independantes.md)) : chaque application s'installe, se teste et se construit depuis son propre dossier, sans outillage commun à la racine. Leur seul lien est le contrat OpenAPI, généré par l'API.

```txt
apps/
  api/            backend Java / Spring Boot (Gradle), contrat openapi.json
  web/            front React + Vite (PWA), client TypeScript généré depuis le contrat
infra/            Docker Compose, Caddy, Ansible, scripts d'exploitation
docs/             cahier des charges, spécifications, ADR
.github/workflows CI déclenchée par chemins
```

## Prérequis

| Outil | Version |
| --- | --- |
| Java | 25 (LTS) |
| Node.js | 24 ou plus |
| pnpm | 10 |
| Docker + Docker Compose | récent |

## Démarrage

> 🚧 À venir : les squelettes de l'API et du front et le fichier Docker Compose de développement n'existent pas encore. Une fois en place, la stack démarrera ainsi, depuis la racine et dans trois terminaux :

```sh
docker compose -f infra/docker-compose.dev.yml up -d  # PostgreSQL et Mailpit
(cd apps/api && ./gradlew bootRun)                    # API
(cd apps/web && pnpm install && pnpm dev)             # front
```

## Configuration locale

Aucun fichier `.env` à la racine : chaque application porte ses variables.

| Fichier versionné | Rôle | Fichier local, jamais versionné |
| --- | --- | --- |
| `apps/api/.env.example` | Modèle des variables de l'API, sans valeurs | `apps/api/.env` |
| `apps/web/.env` | Valeurs publiques du front (`VITE_BRAND_*`), sans secret | `apps/web/.env.local` |
| `infra/.env.example` | Modèle des secrets de production | `/opt/wherely/.env` sur le serveur |

`.claude/settings.local.json` est aussi propre à chaque poste et n'est jamais versionné.
