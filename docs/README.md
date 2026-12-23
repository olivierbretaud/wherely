# Documentation

Point d'entrée de la documentation du projet. Pour installer et démarrer les applications : [README](../README.md) à la racine.

## Projet

- [Cahier des charges](spec.md) : besoins, règles de gestion, architecture et planning. Volumineux : chercher la section utile (6.8 tests, 7.4 API, 7.5 front, 7.6 dépôt)
- [Spécifications fonctionnelles](specs/README.md) : règles exactes d'une fonctionnalité complexe, écrites et validées avant son développement
- [Décisions d'architecture (ADR)](https://app.notion.com/p/41eb1edbc9ba8105aeefcab6150fee3c) : tenues dans Notion seulement, pas recopiées dans le dépôt

## API

- [Socle de l'API](socle-api.md) : démarrage, trajet d'une requête, format des erreurs, routes fermées par défaut, ajout d'une table, modification d'un endpoint
- [Conventions de l'API](../.claude/rules/api.md) : architecture, conventions et tests, écrites pour l'agent mais valables pour tous
- [Contrat OpenAPI](../apps/api/openapi.json) : généré par l'API, lu par le front ; jamais modifié à la main ([README](../README.md#contrat-openapi))

## Front

- [Conventions du front](../.claude/rules/web.md) : architecture, conventions et tests
- Guide du front : prévu, pas encore écrit

## Base de données

- [Modèle de données](database/model.md) : modèle cible, tables de référence et diagramme
- [Schéma réel](database/schema/README.md) : généré par tbls depuis les changesets Liquibase, jamais modifié à la main ([README](../README.md#documentation-du-schéma))

## CI et contributions

- [Contribuer](../CONTRIBUTING.md) : branches, commits, pull requests, protection de `main`
- Workflows de [`.github/workflows/`](../.github/workflows/), sur chaque PR vers `main` :
  - `api.yml` : build, tests, formatage, documentation du schéma et contrat OpenAPI à jour, analyse SonarCloud ; seulement si l'API, le Compose de développement ou la documentation du schéma change
  - `web.yml` : client de l'API à jour, lint, tests avec couverture, build, analyse SonarCloud ; seulement si le front ou le contrat change
  - `dependencies.yml` : failles connues dans les dépendances (Trivy), sur une PR qui change des dépendances et chaque semaine
  - `pr-title.yml` : titre de PR conforme à la convention de commits (commitlint)
- Dans le [README](../README.md) : régénérer le [contrat OpenAPI](../README.md#contrat-openapi) et la [documentation du schéma](../README.md#documentation-du-schéma), contrôler les [dépendances](../README.md#dépendances)

## Outillage agentique

- [Outillage agentique](outillage-agentique.md) : comment l'agent travaille dans le dépôt, permissions, hooks, sous-agents, serveurs MCP
- Installation des serveurs MCP : [README](../README.md#serveurs-mcp-de-lagent)
