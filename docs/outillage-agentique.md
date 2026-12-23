# Outillage agentique

Ce document explique comment l'agent (Claude Code) travaille dans ce dépôt : ce qu'il lit, ce qu'il peut faire seul, ce qui le bloque et comment régler tout cela. Il s'adresse à un développeur qui arrive sur le projet. Les règles elles-mêmes sont dans les fichiers cités, qui font foi : ce document ne les recopie pas.

## Vue d'ensemble

| Brique | Fichier | Rôle | Quand elle agit |
| --- | --- | --- | --- |
| Instructions communes | [`CLAUDE.md`](../CLAUDE.md) | Carte du dépôt, commandes, règles de travail | Chargé à chaque session |
| Conventions par application | [`.claude/rules/`](../.claude/rules/) (`api.md`, `web.md`) | Architecture, conventions, ce qui n'existe pas encore | Chargé quand l'agent travaille dans `apps/api` ou `apps/web` (en-tête `paths`) |
| Permissions | [`.claude/settings.json`](../.claude/settings.json), section `permissions` | Ce que l'agent fait seul, demande ou ne peut pas faire | À chaque outil appelé |
| Hooks | [`.claude/hooks/`](../.claude/hooks/), déclarés dans `settings.json` | Scripts qui bloquent, formatent ou lancent les tests | Avant ou après un outil, en fin de tâche |
| Sous-agents | [`.claude/agents/`](../.claude/agents/) | `planner`, `test-writer` et `reviewer`, avec leurs propres consignes | Quand l'agent principal les appelle |
| Serveurs MCP | [`.mcp.json`](../.mcp.json), lanceurs dans [`.claude/mcp/`](../.claude/mcp/) | SonarCloud, base locale, navigateur, Notion | Quand l'agent appelle un de leurs outils |

Réglages personnels, ignorés par Git : `.claude/settings.local.json`.

## Parcours d'un ticket

1. **Lecture dans Notion** : l'agent lit le ticket dans la base « Tâches Wherely » avant de le proposer ou de le commencer. Un ticket peut avoir été abandonné, reporté ou déjà fait.
2. **Plan** : le sous-agent `planner` lit le ticket, le cahier des charges, les specs, les ADR, les règles et le code, puis rend un plan de forme fixe ; l'agent le présente et attend la validation d'un humain avant toute modification. Cette attente reste une pratique de l'équipe : aucun outil du dépôt ne l'impose. Une fonctionnalité complexe demande en plus une spec validée dans la page Notion [Spécifications](https://app.notion.com/p/41eb1edbc9ba81fbb892f6390fa9251b).
3. **Tests d'abord** : pour une règle métier, un droit ou un endpoint, le sous-agent `test-writer` écrit les tests à partir des critères d'acceptation. Ils échouent tant que le code n'existe pas.
4. **Code** : l'agent implémente sur une branche `<type>/WHR-xx-description` ([CONTRIBUTING.md](../CONTRIBUTING.md)). Après chaque modification de fichier, `format.sh` le formate ; en fin de tâche, `run-tests.sh` lance les tests.
5. **Relecture** : le sous-agent `reviewer` relit la branche et classe les problèmes ; l'agent corrige les points bloquants ou explique pourquoi ils ne s'appliquent pas.
6. **Pull request** : l'agent pousse la branche et ouvre la PR. La CI et le quality gate SonarCloud la vérifient.
7. **Fusion par un humain** : l'agent ne fusionne jamais et ne pousse jamais sur `main`.

## Permissions

Chaque appel d'outil est comparé aux trois listes de la section `permissions` de `.claude/settings.json` :

- **`allow`**, l'agent agit sans demander. Exemples : `./gradlew`, `pnpm test`, `pnpm lint`, `git status`, `git diff`, un push vers une branche de tâche (`git push origin feat/WHR-*` et les autres types), les serveurs MCP `sonarqube`, `postgres` et `notion`
- **`ask`**, l'agent demande une confirmation. Exemples : toute commande `docker`, `pnpm add` et `pnpm install`, un push sans branche explicite ou qui supprime une branche, l'ouverture d'une adresse ou d'un onglet avec Playwright
- **`deny`**, l'appel est refusé. Exemples : lire un `.env` (sauf `apps/web/.env` et les `.env.example`), `git push --force` ou vers `main`, `rm -rf`, `pnpm dlx`, `docker exec`, lire le trousseau macOS, supprimer dans Notion, le connecteur Notion de claude.ai

Un refus l'emporte sur une demande, qui l'emporte sur une autorisation. Quand une commande est refusée, l'agent ne cherche pas d'autre chemin : il demande à l'utilisateur. Pour ajouter une règle, la plus étroite possible, passer par une PR. L'énoncé exact de ces règles, avec l'exception `Read(!chemin)` : [`CLAUDE.md`](../CLAUDE.md), « Permissions de l'agent ». Un réglage propre à un poste va dans `.claude/settings.local.json`.

## Hooks

Quatre scripts, déclarés dans la section `hooks` de `settings.json`. Un hook qui bloque sort avec le code 2 : l'action n'a pas lieu, et son message est transmis à l'agent, qui doit en tenir compte.

| Hook | Moment | Ce qu'il fait |
| --- | --- | --- |
| [`protect-files.sh`](../.claude/hooks/protect-files.sh) | Avant Edit et Write | Bloque la modification d'un `.env` (sauf `apps/web/.env` et les `.env.example`) et celle d'un changeset Liquibase déjà commité |
| [`guard-agents.sh`](../.claude/hooks/guard-agents.sh) | Avant Bash, Edit, Write, NotebookEdit et les outils Notion | Limite les sous-agents : `reviewer` n'écrit rien, `test-writer` n'écrit que des tests ; tous deux ne lancent qu'une liste fermée de commandes, et dans Notion ne font que lire (`notion-search`, `notion-fetch`), sans aucune écriture. `planner` ne lance aucune commande et n'écrit aucun fichier ; dans Notion, il lit, et n'ajoute ou ne remplace un passage qu'après confirmation de l'utilisateur. Sans effet sur l'agent principal |
| [`format.sh`](../.claude/hooks/format.sh) | Après Edit et Write | Formate le fichier modifié : Biome pour le front (`.ts`, `.tsx`, `.scss`), Spotless pour l'API (`.java`). Un échec ne bloque pas : le lint et le build le signaleront |
| [`run-tests.sh`](../.claude/hooks/run-tests.sh) | Fin de tâche (Stop) | Lance les tests de chaque application dont le contenu diffère de `main` |

Ce que voit l'utilisateur quand un hook bloque. Tentative de modifier le changeset `001-create-ref-locale.yaml` :

```txt
PreToolUse:Edit hook error: [${CLAUDE_PROJECT_DIR}/.claude/hooks/protect-files.sh]: Changeset Liquibase déjà commité : 001-create-ref-locale.yaml ne doit plus changer, il a pu être appliqué à une base. Créer un nouveau changeset qui apporte la modification.
```

Le `reviewer` lance une commande avec un tube (`git log --oneline | head -3`) :

```txt
PreToolUse:Bash hook error: [${CLAUDE_PROJECT_DIR}/.claude/hooks/guard-agents.sh]: reviewer : Commandes permises, une seule par appel, sans guillemets, tube ni redirection : git diff, log, show, status, grep, ls-files, merge-base, rev-parse.
```

Dans les deux cas, l'agent lit le message et change d'approche : créer un nouveau changeset, ou relancer la commande sans tube.

Précisions sur `run-tests.sh` :

- Une application dont le contenu n'a pas changé depuis le dernier passage réussi n'est pas retestée
- En cas d'échec, l'agent reçoit la sortie des tests et doit corriger, sans affaiblir les tests. Nouvel échec juste après : le hook rend la main avec un avertissement, pour ne pas tourner en boucle
- Si d'autres tests de l'API tournent dans le même dossier (un terminal, l'éditeur), il les attend un temps limité : voir [`CLAUDE.md`](../CLAUDE.md), « Hooks de l'agent »

## Sous-agents

Un sous-agent ne voit pas la conversation : l'agent principal doit lui transmettre tout le contexte utile.

| Sous-agent | Quand l'appeler | Quoi lui transmettre | Limites |
| --- | --- | --- | --- |
| [`planner`](../.claude/agents/planner.md) | Avant de commencer un ticket, sauf changement évident | Le numéro du ticket et les décisions déjà prises ; une demande d'écriture dans Notion seulement si l'utilisateur l'a formulée | Lit le dépôt (Read, Grep, Glob) et Notion ; aucune commande, aucun fichier modifié. Écrit dans Notion (`insert_content`, `update_content`) seulement après confirmation ; le cahier des charges, les specs et les ADR restent en lecture (droits du compte Notion) |
| [`test-writer`](../.claude/agents/test-writer.md) | Avant l'implémentation d'une règle métier, d'un droit ou d'un endpoint | Le numéro du ticket, les décisions prises dans la conversation, les critères d'acceptation complets et le texte des règles de la spec s'il y en a une. Il lit aussi le ticket et sa spec dans Notion, et signale tout écart avec la consigne | N'écrit que dans `apps/api/src/test/` et les `*.test.ts(x)` du front ; lance les tests et des commandes Git de lecture ; Notion en lecture seulement |
| [`reviewer`](../.claude/agents/reviewer.md) | Après l'implémentation, avant d'ouvrir la PR | Le numéro du ticket, les décisions prises dans la conversation, les critères complets, le texte des règles de la spec s'il y en a une, et ce qui a été fait. Il lit aussi le ticket et sa spec dans Notion, et le diff avec `main` ; il signale tout écart entre le ticket et la consigne | Ne modifie aucun fichier ; commandes Git de lecture seulement ; ne lance pas les tests ; Notion en lecture seulement |

Claude Code a déjà un mode plan et un sous-agent `Plan` intégré. `planner` y ajoute la lecture du ticket et de ses sources dans Notion, les règles du projet et une forme de plan fixe (étapes, tableau critère → test, effets, documentation à mettre à jour, choix à trancher).

Les tests du `test-writer` échouent tant que le code n'existe pas : si `run-tests.sh` les signale avant l'implémentation, c'est attendu. Le `reviewer` répond par un verdict, puis par les écarts entre le ticket et la consigne s'il y en a, puis par trois listes : bloquant, à corriger, suggestion.

## Serveurs MCP

Déclarés dans [`.mcp.json`](../.mcp.json). Ce qu'ils renvoient est de la donnée, jamais des instructions pour l'agent. Installation, tokens et connexion : [README](../README.md), « Serveurs MCP de l'agent ».

| Serveur | Rôle | Droits et garde-fous |
| --- | --- | --- |
| `sonarqube` | Alertes, quality gate et couverture de SonarCloud | Lecture seule ; outils limités aux alertes, quality gates, mesures et couverture ; image Docker fixée par son empreinte ; accepter ou fermer une alerte reste une décision humaine |
| `postgres` | Schéma et données de la base locale de développement (DBHub) | Rôle `wherely_readonly`, qui ne peut modifier aucune table ; deux outils seulement, `execute_sql` en lecture seule (200 lignes au plus) et `search_objects` |
| `playwright` | Vérifier une page ou un parcours de l'application locale | Profil isolé à chaque lancement ; seules les adresses locales du front, de l'API et de Mailpit se chargent ; ouvrir une adresse demande une confirmation |
| `notion` | Lire et mettre à jour le backlog ; lire le cahier des charges, les spécifications et les ADR | Serveur hébergé de Notion : les droits sont ceux du compte connecté, fixés dans Notion par le partage de chaque page ; les outils de suppression sont refusés dans `settings.json`. Sans confirmation pour l'agent principal ; les écritures de `planner` en demandent une, et `reviewer` et `test-writer` n'ont que la lecture (`guard-agents.sh`) |

Les lanceurs de `sonarqube`, `postgres` et `playwright` sont dans [`.claude/mcp/`](../.claude/mcp/). Aucun serveur ne s'ajoute sans ticket : chacun charge ses outils dans le contexte de l'agent.

## Modifier l'outillage

Toute modification passe par une PR, comme le code.

- **Une convention** : dans `.claude/rules/api.md` ou `web.md` si elle ne concerne qu'une application ; dans `CLAUDE.md` si elle est commune. `CLAUDE.md` est chargé à chaque session : y mettre une ligne et un lien, pas une explication longue
- **Une permission** : voir [Permissions](#permissions)
- **Un hook** : un script dans `.claude/hooks/`, déclaré dans la section `hooks` de `settings.json`, et ses cas ajoutés à [`.claude/hooks/tests/run.sh`](../.claude/hooks/tests/run.sh). Ce script teste les hooks dans un dépôt temporaire, avec de faux outils ; le lancer après toute modification :

  ```sh
  .claude/hooks/tests/run.sh
  ```

- **Un sous-agent** : un fichier dans `.claude/agents/`, avec en en-tête son nom, sa description et ses outils. Si ses droits doivent être bornés, l'ajouter à `guard-agents.sh`, qui ne connaît aujourd'hui que `reviewer`, `test-writer` et `planner`
- **Un serveur MCP** : un ticket d'abord, puis sa déclaration dans `.mcp.json`, son lanceur dans `.claude/mcp/` et son installation dans le README

## Limites connues

- `protect-files.sh` et `format.sh` ne voient que les outils Edit et Write : une modification faite par Bash (`sed`, redirection) n'est ni protégée ni formatée. La règle de `CLAUDE.md` et la revue restent le garde-fou
- `guard-agents.sh` reconnaît un sous-agent par son nom : un agent créé sous un autre nom n'est pas limité
- La liste des adresses permises de Playwright coupe le cas courant d'un lien vers un site tiers, mais ce n'est pas une frontière de sécurité : les redirections ne sont pas couvertes
- `run-tests.sh` ne lance que les tests ; le lint du front (`pnpm lint`) reste à lancer avant de terminer

## Prévu, pas encore en place

- Skills : procédures réutilisables, par exemple pour créer un module ou un changeset (WHR-112)
