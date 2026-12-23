---
paths:
  - "apps/api/**"
---

# API (Spring Boot)

Java 25, Spring Boot 4, Gradle (Kotlin DSL). Package racine : `app.wherely`. Toutes les commandes se lancent dans `apps/api`.

## Commandes

- `./gradlew bootRun` : démarre l'API ; santé sur `/actuator/health`. Demande le PostgreSQL de `infra/docker-compose.dev.yml`
- `./gradlew test` : tests, Docker démarré (Testcontainers) ; un seul : `./gradlew test --tests '*ApiApplicationTests'`. Jamais deux commandes qui lancent les tests (`test`, `check`, `build`) en même temps dans ce dossier : elles écrivent dans le même `build/` et échouent toutes les deux. `bootRun` peut tourner pendant les tests
- `./gradlew build` : compilation, vérification du format, tests et jar
- `./gradlew spotlessApply` : formate le Java (palantir-java-format) ; `./gradlew spotlessCheck` : vérifie
- `./gradlew generateOpenApiDocs` : régénère le contrat `openapi.json` (démarre l'API sur le port 18080, avec le même PostgreSQL que `bootRun`)
- `./gradlew dependencies --write-locks` : met à jour `gradle.lockfile`, après tout changement de dépendance dans `build.gradle.kts`
- `docker build .` : image de production (sans les tests)

Port 8080, modifiable par `SERVER_PORT` dans `.env` (chargé au démarrage, facultatif). Port de PostgreSQL : `POSTGRES_PORT` dans `infra/.env` seulement, lu par l'API et par Docker Compose. Toute nouvelle variable est ajoutée à `.env.example` avec une valeur fictive, jamais une vraie. Ne pas y laisser vide une variable qui a une valeur par défaut dans `application.yml` : le vide la remplacerait.

## Architecture

- `core/<module>/` : un package par module métier, avec `controller`, `service` (interface et implémentation), `dto`, `mapper`
- `engine/` : socle technique, avec `entities`, `repositories`, `config`, `exceptions`, `pagination`, `utils`

## Conventions

- DTO : `*Payload` en entrée, validé avec `@Valid` ; `*Dto` en sortie. Une entité JPA ne sort jamais d'un controller
- Le controller ne contient aucune règle métier : elles sont dans le service
- Erreurs : lever `ResourceNotFoundException` (404), `AccessForbiddenException` (403) ou `ConflictException` (409) depuis le service ; `GlobalExceptionHandler` les convertit en Problem Details. Leur message va dans les logs, jamais dans la réponse : ne pas y mettre de donnée personnelle
- Chaque erreur a un `code` stable, traduit par le front (`ErrorCode`). Ajouter une valeur change le contrat ; ne jamais en renommer une
- Les refus de Spring Security passent aussi par `GlobalExceptionHandler` ; les autres erreurs nées avant Spring MVC (autres filtres, Tomcat), non
- Un paramètre HTTP porte le nom de sa variable Java, sans `@RequestParam("autre")` : ce nom est renvoyé dans `errors[].field`. Le nom d'une contrainte maison est renvoyé dans `errors[].code` : ne pas la renommer
- Le contrat annonce le format d'erreur sur chaque endpoint (`OpenApiConfig`) : ne pas le déclarer dans le controller
- Toute route est fermée par défaut (401). En ouvrir une : dans `SecurityConfig`, avec un test ; jamais `permitAll` sur un motif large
- CORS n'accepte que l'origine `APP_URL` ; un refus répond 403 en texte simple, sans Problem Details
- Droits sur un voyage : vérifiés dans le service, jamais seulement dans le controller. Non connecté : 401 ; non-membre : 404, pour ne pas révéler le voyage ; membre sans le droit : 403
- Actuator n'expose que `health` ; `/v3/api-docs` est désactivé, sauf pendant la génération du contrat

## Base de données

- Schéma géré par Liquibase seul ; Hibernate est en `validate`. Changelog maître : `src/main/resources/db/changelog/db.changelog-master.yaml`
- Un changeset par fichier, `changes/NNN-description.yaml`, ajouté à la fin du changelog maître ; `id` identique au nom du fichier, `author: wherely`
- Commenter chaque table et chaque colonne (`remarks`) ; nommer les contraintes (`pk_<table>`). Modèle : `001-create-ref-locale.yaml`
- Un changeset commité ne se modifie plus
- Un changeset ne mentionne jamais `wherely_readonly` : ce rôle n'existe qu'en développement, et ses droits sur les nouvelles tables viennent de `ALTER DEFAULT PRIVILEGES` (`infra/postgres/init/readonly-role.sql`)
- Après tout changeset : `infra/scripts/db-docs.sh` depuis la racine du dépôt (Docker démarré), puis versionner `docs/database/schema/`, jamais modifié à la main. Après un changement de version de Liquibase ou du pilote PostgreSQL, mettre à jour les versions en tête du script

## Tests

- Test qui démarre le contexte avec la base : `@Import(PostgresTestConfiguration.class)`
- Controllers : `@WebMvcTest`, avec `@Import(SecurityConfig.class)`, sinon les réglages par défaut de Spring Security s'appliquent (CSRF), et `@WithMockUser` pour un appel connecté ; repositories : `@DataJpaTest` et Testcontainers (PostgreSQL) ; services : tests unitaires avec Mockito
- Chaque endpoint lié à un voyage est testé pour chaque profil (matrice des droits, `docs/droits-voyages.md`)
- Tests déterministes : horloge et services externes contrôlés

## Prévu, pas encore en place

Le code se limite au démarrage, à `/actuator/health`, à la table `ref_locale` et aux packages vides. N'existent pas encore : modules métier, entités et repositories, politique de droits sur les voyages, connexion (JWT), Lombok et Spring Mail. Les conventions ci-dessus s'appliquent dès qu'ils arrivent ; n'ajouter une dépendance que si la tâche le demande.
