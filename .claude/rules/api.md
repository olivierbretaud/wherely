---
paths:
  - "apps/api/**"
---

# API (Spring Boot)

Java 25, Spring Boot 4, Gradle (Kotlin DSL). Package racine : `app.wherely`. Toutes les commandes se lancent dans `apps/api`.

## Commandes

- `./gradlew bootRun` : démarre l'API ; santé sur `/actuator/health`
- `./gradlew test` : tests ; un seul : `./gradlew test --tests '*ApiApplicationTests'`
- `./gradlew build` : compilation, vérification du format, tests et jar
- `./gradlew spotlessApply` : formate le Java (palantir-java-format) ; `./gradlew spotlessCheck` : vérifie
- `./gradlew generateOpenApiDocs` : régénère le contrat `openapi.json` (démarre l'API sur le port 18080)
- `docker build .` : image de production (sans les tests)

Port 8080, modifiable par `SERVER_PORT` dans `.env` (chargé au démarrage, facultatif). Toute nouvelle variable est ajoutée à `.env.example`, sans valeur.

## Architecture

- `core/<module>/` : un package par module métier, avec `controller`, `service` (interface et implémentation), `dto`, `mapper`
- `engine/` : socle technique, avec `entities`, `repositories`, `config`, `exceptions`, `pagination`, `utils`

## Conventions

- DTO : `*Payload` en entrée, validé avec `@Valid` ; `*Dto` en sortie. Une entité JPA ne sort jamais d'un controller
- Le controller ne contient aucune règle métier : elles sont dans le service
- Erreurs : exceptions métier dans `engine/exceptions`, converties en Problem Details par `GlobalExceptionHandler`
- Droits sur un voyage : vérifiés dans le service, jamais seulement dans le controller. Non connecté : 401 ; non-membre : 404, pour ne pas révéler le voyage ; membre sans le droit : 403
- Actuator n'expose que `health` ; `/v3/api-docs` est désactivé, sauf pendant la génération du contrat

## Tests

- Controllers : `@WebMvcTest` ; repositories : `@DataJpaTest` et Testcontainers (PostgreSQL) ; services : tests unitaires avec Mockito
- Chaque endpoint lié à un voyage est testé pour chaque profil (matrice des droits, `docs/spec.md` 6.8)
- Tests déterministes : horloge et services externes contrôlés

## Prévu, pas encore en place

Le code se limite au démarrage, à `/actuator/health` et aux packages vides. N'existent pas encore : modules métier, `GlobalExceptionHandler`, politique de droits sur les voyages, Spring Data JPA, Liquibase, Spring Security, Lombok, Spring Mail et Testcontainers. Les conventions ci-dessus s'appliquent dès qu'ils arrivent ; n'ajouter une dépendance que si la tâche le demande.
