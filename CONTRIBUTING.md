# Contribuer à Wherely

Ce guide reprend la section 7.7 du [cahier des charges](https://app.notion.com/p/41db1edbc9ba804f8f7be5d2f9aa96f0), qui fait référence, et applique l'[ADR-13](https://app.notion.com/p/41eb1edbc9ba814ba100f70caf297261). Toute modification se fait d'abord dans le cahier des charges.

> 🌿 Une seule branche durable : **main**. Toutes les tâches sont fusionnées dans `main` ; release-please tient à jour une PR de release qui regroupe les changements, et c'est sa fusion qui crée la version et déclenche le déploiement en production (ADR-13).

> 🚧 Ce guide décrit le fonctionnement cible. Pas encore en place : release-please (WHR-119) et le skill `/open-pr`.

## Flux des branches

```txt
feat/WHR-17-auth-login ──┐
fix/WHR-52-exif-gps ─────┼── PR (squash) ──▶ main ──▶ PR de release (release-please) ──▶ tag vX.Y.Z + changelog ──▶ déploiement production
chore/WHR-3-permissions ─┘                    │                     │
                                          CI complète        tests de bout en bout
```

| Branche | Rôle | Reçoit | Déclenche |
| --- | --- | --- | --- |
| `main` | Intégration des tâches terminées ; la production correspond au dernier tag | PR des branches de tâche et PR de release de release-please | CI complète (tests, lint, SonarCloud) ; mise à jour de la PR de release |
| `release-please--branches--main` | PR de release tenue à jour par release-please | Commits générés par release-please (version, `CHANGELOG.md`) | Tests de bout en bout ; à la fusion : tag, release GitHub, build des images et déploiement sur le VPS |
| Branches de tâche | Une tâche du backlog | Commits de développement | CI sur la PR |

## Nommage des branches de tâche

Chaque branche part de `main` et porte l'ID de la tâche du backlog.

| Préfixe | Usage | Exemple |
| --- | --- | --- |
| `feat/` | Nouvelle fonctionnalité | `feat/WHR-17-auth-login` |
| `fix/` | Correction de bug, y compris un correctif urgent de production | `fix/WHR-52-exif-gps-nan` |
| `chore/` | Outillage, dépendances, CI | `chore/WHR-3-claude-permissions` |
| `docs/` | Documentation, ADR | `docs/WHR-5-adr-liquibase` |
| `refactor/` | Restructuration sans changement fonctionnel | `refactor/WHR-60-travel-service` |

## Commits : Conventional Commits

> 📝 Tous les commits et tous les titres de PR suivent la spécification **Conventional Commits 1.0**. Le type de commit détermine automatiquement le numéro de version (SemVer) et le contenu du changelog générés par release-please.

### Format

```txt
<type>(<portée>)!: <description> [WHR-xx]

<corps facultatif : pourquoi le changement, ce qui change pour l'utilisateur>

<pied facultatif : BREAKING CHANGE: … / Refs: WHR-xx>
```

- Description à l'impératif, en français, sans majuscule initiale ni point final, 72 caractères maximum pour la première ligne
- Identifiant de la tâche du backlog obligatoire (`[WHR-xx]`), sauf pour les commits générés par release-please

### Types

| Type | Usage | Effet sur la version | Dans le changelog |
| --- | --- | --- | --- |
| `feat` | Nouvelle fonctionnalité | Mineure (1.2.0 → 1.3.0) | « Fonctionnalités » |
| `fix` | Correction de bug | Correctif (1.2.0 → 1.2.1) | « Corrections » |
| `perf` | Amélioration de performance | Correctif | « Performances » |
| `refactor` | Restructuration sans changement fonctionnel | Aucun | Non |
| `test` | Ajout ou correction de tests | Aucun | Non |
| `docs` | Documentation, ADR, specs | Aucun | Non |
| `style` | Formatage, sans changement de logique | Aucun | Non |
| `build` | Gradle, pnpm, Dockerfile, dépendances | Aucun | Non |
| `ci` | Workflows GitHub Actions | Aucun | Non |
| `chore` | Maintenance diverse, configuration de l'agent | Aucun | Non |
| `revert` | Annulation d'un commit précédent | Selon le commit annulé | « Annulations » |
| `!` ou `BREAKING CHANGE:` | Changement incompatible (contrat d'API, schéma non rétrocompatible) | Majeure (1.2.0 → 2.0.0) | « Changements majeurs » |

**Portées** : `api`, `web`, `contract`, `db`, `infra`, `docs`, `claude` ; une seule portée par commit, sinon découper le commit

### Exemples

```txt
feat(api): ajoute l'inscription avec vérification de l'e-mail [WHR-17]
fix(web): conserve la saisie du formulaire après une erreur réseau [WHR-52]
perf(api): charge l'index GeoNames une seule fois au démarrage [WHR-41]
db(api): ajoute les tables de référence ref_* [WHR-63]   ← refusé : "db" est une portée, pas un type
feat(db): ajoute les tables de référence ref_* [WHR-63]
feat(contract)!: renomme startDate en startsOn dans TravelDto [WHR-70]

BREAKING CHANGE: le champ startDate n'existe plus dans TravelDto, utiliser startsOn.
```

### Outillage

- **commitlint** (`@commitlint/config-conventional`, types et portées ci-dessus) appliqué en CI au titre de PR (voir ci-dessous), configuré et testé dans `.github/commitlint/` ; plus de hook `commit-msg` local depuis la suppression du workspace pnpm (ADR-5)
- **Titre de PR vérifié en CI** : les PR vers `main` sont fusionnées en squash, c'est donc le titre de la PR qui devient le commit final ; un workflow refuse tout titre non conforme
- **release-please** (prévu, pas encore en place) lira l'historique de `main` pour calculer la version et générer `CHANGELOG.md` et la release GitHub
- **Agent** : les règles sont rappelées dans le `CLAUDE.md` racine ; l'agent choisit le type et la portée. Prévu : un skill `/open-pr` qui générera un titre de PR conforme

## Pull requests de tâche (vers main)

- Une tâche = une branche = une PR, idéalement moins de 400 lignes modifiées hors code généré
- PR en brouillon (draft) tant que le travail est en cours
- Modèle de PR (`.github/pull_request_template.md`) : lien vers la tâche WHR-xx, résumé, choix techniques, checklist (tests, contrat OpenAPI, traductions fr / en, story Storybook, changeset Liquibase, captures d'écran)
- Conditions de fusion : CI verte (tests, lint, quality gate SonarCloud), revue par l'agent `reviewer` puis relecture humaine, discussions résolues, branche à jour avec `main`. CI en échec : [docs/ci.md](docs/ci.md), « La CI échoue, que faire »
- Fusion en **squash merge** (un commit propre par tâche), branche supprimée après fusion ; la fusion ne déploie pas

## Pull request de release (release-please)

- Ouverte et mise à jour automatiquement par release-please à chaque fusion sur `main` : version calculée à partir des types de commit, `CHANGELOG.md` à jour
- Les tests de bout en bout (Playwright) tournent sur cette PR
- Fusionnée à la main quand l'ensemble des tâches est prêt à partir en production, en squash comme les autres PR
- Après fusion : release-please crée le tag SemVer (`v1.2.0`) et la release GitHub ; la publication de la release déclenche le build des images et le déploiement en production

## Correctif urgent

1. Branche `fix/WHR-xx-…` créée depuis `main`
2. PR vers `main` (CI complète + relecture), fusion en squash
3. Fusion de la PR de release, qui contient alors le correctif (version de patch, `v1.2.1`) et le déploie
4. Si `main` contient déjà des tâches qui ne doivent pas partir, les annuler par `revert` avant la release

## Protection de main (GitHub)

| Règle | main |
| --- | --- |
| Push direct interdit (PR obligatoire) | ✅ |
| CI obligatoire (workflows api / web, quality gate SonarCloud, dépendances, titre de PR) | ✅ |
| Relecture approuvée et discussions résolues | ✅ |
| Branche à jour avec `main` avant fusion | ✅ |
| Force push et suppression de la branche interdits | ✅ |
| Méthode de fusion | Squash uniquement |
