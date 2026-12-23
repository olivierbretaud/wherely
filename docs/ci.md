# Intégration continue

Ce document explique comment fonctionne la CI (GitHub Actions) et quoi faire quand une vérification échoue. Il s'adresse à un développeur qui arrive sur le projet. Les workflows sont dans [`.github/workflows/`](../.github/workflows/) : leurs commentaires expliquent chaque choix, ce document n'en recopie pas le contenu. Les règles de branches, de commits et de PR sont dans [CONTRIBUTING.md](../CONTRIBUTING.md).

## Vue d'ensemble

| Workflow | Déclencheurs | Ce qu'il vérifie | Obligatoire sur `main` |
| --- | --- | --- | --- |
| [`api.yml`](../.github/workflows/api.yml) | Chaque PR vers `main`, chaque push sur `main` | Build, tests, formatage, documentation du schéma, contrat OpenAPI, quality gate SonarCloud de l'API | Oui (`api`) |
| [`web.yml`](../.github/workflows/web.yml) | Chaque PR vers `main`, chaque push sur `main` | Client de l'API, lint, tests avec couverture, build, quality gate SonarCloud du front | Oui (`web`) |
| [`dependencies.yml`](../.github/workflows/dependencies.yml) | Chaque PR vers `main`, chaque lundi, lancement à la main | Failles connues dans les dépendances (Trivy, par `infra/scripts/check-dependencies.sh`) | Oui (`dependencies`) |
| [`pr-title.yml`](../.github/workflows/pr-title.yml) | Ouverture, réouverture ou modification d'une PR vers `main` (titre compris), nouveau commit | Tests des règles de commitlint, puis titre de PR conforme à la convention de commits (configuration dans `.github/commitlint/`) | Oui (`pr-title`) |

Les quatre vérifications obligatoires sont fixées par le ruleset `protect-main`, réglé dans GitHub par un humain. Ce ruleset exige aussi :

- une branche à jour avec `main` avant la fusion ;
- une fusion en squash ;
- des discussions résolues.

Sur une PR, une nouvelle exécution annule la précédente du même workflow (`concurrency`).

## Un job `changes` plutôt qu'un filtre `paths`

Une PR qui ne touche que le front ne doit pas relancer les tests de l'API, et inversement. Le moyen habituel, un filtre `paths` sur le déclencheur, ne convient pas ici : `api` et `web` sont obligatoires, et GitHub attendrait sans fin la vérification d'un workflow qui n'a pas été déclenché. La PR resterait bloquée.

Chaque workflow se lance donc sur toutes les PR, et un premier job, `changes`, compare la PR à `main` :

- `api / changements` : `apps/api`, `infra/docker-compose.dev.yml`, `infra/scripts/db-docs.sh`, `infra/tbls.yml`, `docs/database/schema` et le workflow lui-même
- `web / changements` : `apps/web`, `apps/api/openapi.json` et le workflow lui-même

Si rien n'a changé, le job principal est ignoré par une condition, et GitHub compte un job ignoré comme réussi. Si la détection échoue, le job principal tourne quand même : il ne doit pas passer pour réussi sans avoir vérifié.

`dependencies.yml` suit la même logique au niveau de ses étapes : sur une PR, le contrôle ne tourne que si un lockfile (`gradle.lockfile`, les deux `pnpm-lock.yaml`), le script ou le workflow change. Une faille publiée entre-temps ne bloque donc pas les autres PR ; elle est détectée par l'exécution du lundi.

Sur un push vers `main`, `HEAD^1` est le commit précédent : les jobs ne tournent que si la fusion a changé l'application.

## Job `api`

Dans `apps/api`, avec Java 25 :

1. **Build, tests et formatage** : `./gradlew build` compile, vérifie le formatage (`spotlessCheck`), lance les tests (Testcontainers démarre un PostgreSQL) et produit le rapport de couverture JaCoCo
2. **Documentation du schéma à jour** : `infra/scripts/db-docs.sh` applique les changesets à une base temporaire et régénère `docs/database/schema/`. Échec si le résultat diffère de ce qui est versionné
3. **Contrat OpenAPI à jour** : démarre le PostgreSQL de `infra/docker-compose.dev.yml`, puis `./gradlew generateOpenApiDocs`. Échec si `openapi.json` diffère de ce qui est versionné
4. **Analyse SonarCloud** : voir plus bas

## Job `web`

Dans `apps/web`, avec la version de Node de `.nvmrc` :

1. `pnpm install --frozen-lockfile` : échec si `pnpm-lock.yaml` ne correspond pas à `package.json`
2. **Client de l'API à jour** : `pnpm gen:api`. Échec si `src/api/generated/` diffère de ce qui est versionné
3. `pnpm lint`, `pnpm test:coverage`, `pnpm build`
4. **Analyse SonarCloud** : voir plus bas

Le contrat et le client sont contrôlés séparément : une PR qui modifie un endpoint doit régénérer les deux, et `web` tourne aussi quand seul `openapi.json` change.

## SonarCloud

- Deux projets : `olivierbretaud_wherely_api` et `olivierbretaud_wherely_web`, un par job
- Sur une PR, le job attend le résultat du quality gate et échoue s'il est rouge : la PR est bloquée. Sur un push vers `main`, l'analyse met à jour le projet sans bloquer
- Le quality gate porte sur le nouveau code, dont une couverture d'au moins 80 %
- Une PR venant d'un fork n'a pas accès au secret `SONAR_TOKEN` : l'étape d'analyse est ignorée

Avant de pousser, deux moyens de voir les alertes : l'extension SonarQube for IDE en mode connecté, ou le serveur MCP `sonarqube` de l'agent ([outillage agentique](outillage-agentique.md)).

## Sécurité des workflows

- Chaque action est épinglée par le SHA de son commit, avec la version en commentaire : une étiquette peut être déplacée vers une version piégée
- Permissions réduites à `contents: read` ; `persist-credentials: false` : le jeton GitHub n'est pas laissé dans le dépôt cloné
- Le job `dependencies` n'a aucun secret : il exécute un outil tiers
- Le titre de la PR passe par une variable d'environnement, jamais directement dans la commande : un titre piégé ne peut pas injecter de commande

## La CI échoue, que faire

Les commandes se lancent depuis la racine du dépôt, sauf indication contraire.

| Vérification en échec | Cause probable | En local |
| --- | --- | --- |
| `api`, étape « Build » sur `spotlessJavaCheck` | Java mal formaté : modification faite hors de l'agent, ou par une commande Bash, que le hook `format.sh` ne voit pas | `cd apps/api && ./gradlew spotlessApply` |
| `api`, étape « Build » sur un test | Test en échec | `cd apps/api && ./gradlew test` (Docker démarré) ; rapport dans `apps/api/build/reports/tests/test/` |
| `api`, « Documentation du schéma à jour » | Changeset ajouté sans régénérer la documentation, ou fichier de `docs/database/schema/` modifié à la main | `infra/scripts/db-docs.sh` (Docker démarré), puis versionner `docs/database/schema/` |
| `api`, « Contrat OpenAPI à jour » | Endpoint ou DTO modifié sans régénérer le contrat | `docker compose -f infra/docker-compose.dev.yml up -d postgres`, puis `cd apps/api && ./gradlew generateOpenApiDocs`, puis `cd ../web && pnpm gen:api` ; versionner les deux |
| `web`, « Client de l'API à jour » | Contrat régénéré, mais pas le client | `cd apps/web && pnpm gen:api`, puis versionner `src/api/generated/` |
| `web`, install | `pnpm-lock.yaml` pas à jour | `cd apps/web && pnpm install`, puis versionner `pnpm-lock.yaml` |
| `web`, lint, tests ou build | Erreur de lint, test en échec, erreur de type | `cd apps/web && pnpm lint`, `pnpm test:coverage`, `pnpm build` |
| `api` ou `web`, « Analyse SonarCloud » | Quality gate rouge ; le plus souvent, la couverture du nouveau code sous 80 % | Ajouter les tests manquants. Couverture locale : `apps/api/build/reports/jacoco/test/html/index.html` après `./gradlew test`, `apps/web/coverage/lcov-report/index.html` après `pnpm test:coverage`. Le détail de l'échec est dans SonarCloud, lien dans le journal du job |
| `dependencies` | Faille haute ou critique corrigée dans une version plus récente | `infra/scripts/check-dependencies.sh` (Docker démarré), puis monter la version de la dépendance ([README](../README.md#dépendances)) |
| `pr-title`, « Vérification du titre » | Titre non conforme à la convention | Corriger le titre de la PR : la vérification se relance sans nouveau commit. Tester un titre : `cd .github/commitlint && pnpm install`, puis `printf '%s' 'docs(docs): mon titre [WHR-xx]' \| pnpm lint:title` |
| `pr-title`, « Tests des règles » | Configuration de commitlint modifiée qui casse `title.test.js` | `cd .github/commitlint && pnpm install && pnpm test` |
| Fusion bloquée, CI verte | Branche en retard sur `main`, ou discussion non résolue | Mettre la branche à jour avec `main` (bouton « Update branch » ou rebase) ; résoudre les discussions |

Une erreur 429 de Maven Central (trop de requêtes) ne vient pas du code : relancer le job.

## Ajouter une vérification obligatoire

1. Dans une PR : un workflow, ou un job dans un workflow existant. S'il ne concerne qu'une partie du dépôt, utiliser un job `changes` comme `api.yml`, jamais un filtre `paths`, et donner au job un `name` court et stable : c'est ce nom que le ruleset référence
2. Après la fusion, un humain ajoute ce nom aux vérifications obligatoires du ruleset `protect-main` (Settings → Rules → Rulesets)
3. Mettre à jour ce document et la ligne « CI obligatoire » de la protection de `main` dans [CONTRIBUTING.md](../CONTRIBUTING.md)

## Prévu, pas encore en place

- release-please (PR de release, tag, `CHANGELOG.md`) et déploiement sur le VPS (WHR-119)
- Analyse des images Docker (WHR-141)
- Tests des stories Storybook (WHR-145)
