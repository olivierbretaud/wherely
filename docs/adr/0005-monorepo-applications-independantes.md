---
status: accepté
date: 2026-12-01
domaine: Organisation
sections-cdc: "6.7, 6.8, 7.3, 7.4, 7.6, 7.7, 8.2, 8.3"
source: https://app.notion.com/p/41eb1edbc9ba8158bb21c8b02d30d5cd
---

# ADR-5 : Monorepo d'applications indépendantes, contrat OpenAPI porté par l'API

**Décision** : Un seul dépôt sans outillage commun à la racine : pas de workspace pnpm, pas de packages/, pas de contracts/. apps/api et apps/web sont autonomes ; le contrat apps/api/openapi.json, généré par l'API et versionné, est leur seul lien.

## Contexte

Une fonctionnalité touche souvent l'API, le contrat OpenAPI, le client généré et le front, et le projet sert aussi de terrain d'apprentissage du développement agentique : l'agent doit avoir tout le contexte, ce qui justifie un seul dépôt. Une première version de cette décision (20 novembre 2026) prévoyait un workspace pnpm à la racine, des packages partagés (`packages/api-client`, `packages/core`, `packages/config`) et un dossier `contracts/`. En pratique :

- l'API est en Java (Gradle) : le workspace pnpm ne concerne qu'une seule application, `apps/web` ;
- `packages/api-client` n'a qu'un consommateur, le front ; `packages/core` a déjà été retiré ;
- le workspace impose un `package.json` et un lockfile à la racine, un contexte de build Docker à la racine pour le front et des filtres de CI plus larges ;
- les deux applications sont considérées comme indépendantes, même si elles restent dans le même dépôt.

## Options étudiées

1. Plusieurs dépôts (front, API, infra)
2. Monorepo avec un orchestrateur (Turborepo, Nx)
3. Monorepo avec workspace pnpm, packages partagés et `contracts/`
4. Monorepo d'applications indépendantes, contrat porté par l'API (`apps/api/openapi.json`)
5. Monorepo d'applications indépendantes sans fichier de contrat : le front génère son client depuis l'API lancée (`/v3/api-docs`)

## Décision

Option 4.

- Le dépôt est un monorepo, mais **sans outillage commun à la racine** : ni `package.json`, ni `pnpm-workspace.yaml`, ni `packages/`, ni `contracts/`
- `apps/api` est autonome : Gradle wrapper, `Dockerfile`, `CLAUDE.md`. La tâche Gradle `generateOpenApiDocs` (springdoc-openapi-gradle-plugin) produit `apps/api/openapi.json`, versionné
- `apps/web` est autonome : son `package.json`, son `pnpm-lock.yaml`, sa configuration Biome et TypeScript, son `Dockerfile` construit depuis son propre dossier. Le script `pnpm gen:api` génère le client dans `apps/web/src/api/generated/` à partir de `../api/openapi.json`
- Les commandes sont celles de chaque outil (`./gradlew`, `pnpm`, `docker compose`) ; les commandes d'exploitation sont des scripts dans `infra/scripts/`
- CI : `api.yml` sur `apps/api/**` (vérifie que `openapi.json` est à jour) ; `web.yml` sur `apps/web/**` et `apps/api/openapi.json` (vérifie que le client généré est à jour)

L'option 5 a été écartée : elle oblige à lancer l'API et PostgreSQL pour compiler le front, rend invisibles dans les PR les changements d'API et empêche de définir le contrat avant le code.

## Conséquences

- ✅ Une évolution de bout en bout tient dans une seule PR
- ✅ Chaque application s'installe, se teste et se construit seule ; un agent qui travaille sur une application n'a besoin que de son dossier
- ✅ Plus de lockfile ni de configuration JavaScript à la racine ; image Docker du front construite depuis `apps/web`
- ✅ Les changements d'API restent visibles dans le diff de `apps/api/openapi.json` et la CI détecte toute dérive
- ✅ Un `CLAUDE.md` racine et un par application
- ⚠️ Pas de commande unique pour tout le dépôt : les commandes de chaque application sont documentées dans les `CLAUDE.md` et le `README.md`
- ⚠️ Pas de hook `commit-msg` (commitlint) local : la convention est contrôlée en CI sur le titre de PR, qui devient le commit final en squash
- 🔁 À l'arrivée d'une deuxième application JavaScript (`apps/mobile`), réévaluer dans un nouvel ADR le partage du client généré (copie générée par application ou retour d'un workspace)
