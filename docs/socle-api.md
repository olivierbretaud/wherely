# Socle de l'API

Ce document explique comment fonctionne le socle de l'API (`apps/api`) et renvoie vers le code. Il s'adresse à un développeur qui arrive sur le projet. Les conventions à respecter sont dans [`.claude/rules/api.md`](../.claude/rules/api.md), et les choix d'architecture dans le [cahier des charges](https://app.notion.com/p/41db1edbc9ba804f8f7be5d2f9aa96f0) (7.4).

État au sprint 1 : l'API n'expose que `/actuator/health`. Il n'y a encore ni module métier, ni connexion (JWT), ni entité JPA. Ce qui est décrit ci-dessous est ce que les prochains endpoints utiliseront.

## Démarrer l'API

Depuis la racine du dépôt :

```sh
docker compose -f infra/docker-compose.dev.yml up -d   # PostgreSQL et Mailpit
cd apps/api
./gradlew bootRun
curl http://localhost:8080/actuator/health             # {"groups":["liveness","readiness"],"status":"UP"}
```

Si le port 8080 est déjà pris, lancer `SERVER_PORT=18081 ./gradlew bootRun`, ou fixer `SERVER_PORT` dans `apps/api/.env`. Les autres ports sont dans le [README](../README.md).

## Trajet d'une requête

```txt
requête HTTP
  → Tomcat
  → filtres Spring Security (SecurityConfig) : CORS, en-têtes de sécurité, route ouverte ou connexion exigée
  → controller   core/<module>/controller : lit et valide l'entrée (*Payload, @Valid), aucune règle métier
  → service      core/<module>/service : règles métier et droits, lève les exceptions métier
  → repository   engine/repositories : accès à PostgreSQL (Spring Data JPA)
  ← le service renvoie un *Dto, le controller le sérialise en JSON
```

En cas d'erreur, à n'importe quelle étape après Tomcat, la réponse est construite par `GlobalExceptionHandler` (voir ci-dessous).

Où regarder :

- Packages : `core/<module>/` pour le métier (controller, service, dto, mapper), `engine/` pour le socle technique (`config`, `exceptions`, `entities`, `repositories`, `pagination`, `utils`). Aujourd'hui, seuls `engine/config` et `engine/exceptions` contiennent du code
- Sécurité : [`SecurityConfig.java`](../apps/api/src/main/java/app/wherely/engine/config/SecurityConfig.java)
- Erreurs : [`engine/exceptions/`](../apps/api/src/main/java/app/wherely/engine/exceptions/)

## Format des erreurs

Toute erreur est renvoyée au format Problem Details (RFC 9457), avec le type `application/problem+json` et un champ `code` stable que le front traduit. Exemple réel, une requête sans connexion sur une route qui n'existe pas encore :

```sh
curl -i http://localhost:8080/api/travels
```

```http
HTTP/1.1 401
Content-Type: application/problem+json

{"detail":"Authentication is required.","instance":"/api/travels","status":401,"title":"Unauthorized","type":"about:blank","code":"unauthorized"}
```

Une route fermée répond 401 avant même de savoir si elle existe : un appelant non connecté ne peut pas découvrir les routes de l'API.

Ce qu'il faut savoir :

- **Le message d'une exception n'est jamais renvoyé.** `detail` est un texte fixe, propre au code d'erreur. Le message va dans les logs : il peut servir au diagnostic, mais ne doit contenir aucune donnée personnelle
- **Erreurs métier** : `ResourceNotFoundException` donne 404 (`not_found`), `AccessForbiddenException` 403 (`forbidden`) et `ConflictException` 409 (`conflict`). Où et comment les lever : `.claude/rules/api.md`, « Conventions »
- **Erreurs de validation** : 400, code `validation_failed`, avec une liste `errors` qui donne pour chaque valeur refusée le champ (`field`) et la règle non respectée (`code`, par exemple `not_blank`). Aucun endpoint ne valide encore d'entrée ; le format est vérifié par `invalidFieldsReturn400WithEveryRejectedField` dans [`GlobalExceptionHandlerTests.java`](../apps/api/src/test/java/app/wherely/engine/exceptions/GlobalExceptionHandlerTests.java)
- **Erreurs de Spring MVC** (méthode non supportée, corps illisible, format refusé…) : même format, par exemple `405` et `method_not_allowed` pour `curl -i -X DELETE http://localhost:8080/actuator/health`
- **Exceptions** : un refus CORS répond 403 en texte simple, et une erreur née dans Tomcat ou dans un filtre autre que Spring Security ne passe pas par `GlobalExceptionHandler`. Une adresse refusée par le pare-feu HTTP de Spring Security (par exemple avec `//`) répond bien en Problem Details (400, `malformed_request`), mais sans les en-têtes de sécurité, car ce refus précède les filtres

### Ajouter un code d'erreur

1. Ajouter la valeur dans [`ErrorCode.java`](../apps/api/src/main/java/app/wherely/engine/exceptions/ErrorCode.java), avec son statut HTTP et son `detail` en anglais. Le code renvoyé est le nom de la constante en minuscules (`NOT_FOUND` → `not_found`) ; le front le traduit, d'où la règle de `.claude/rules/api.md` sur les renommages. Pour les erreurs levées par Spring, `ErrorCode.of` prend la première valeur qui a le statut voulu : une nouvelle valeur placée avant une autre de même statut changerait leur `code`
2. Si une nouvelle exception métier est nécessaire, la créer dans `engine/exceptions/` et ajouter son `@ExceptionHandler` dans `GlobalExceptionHandler`, sur le modèle de `ConflictException`
3. Tester la réponse (statut, `code`, absence du message) dans `GlobalExceptionHandlerTests`
4. Le contrat OpenAPI liste tous les codes (`OpenApiConfig`) : régénérer le contrat et le client du front (voir « Modifier un endpoint »)

## Routes fermées par défaut

Dans `SecurityConfig`, toute route exige une connexion (`anyRequest().authenticated()`). Seules sont ouvertes :

- `/actuator/health`
- `/v3/api-docs`, et seulement pendant la génération du contrat (`springdoc.api-docs.enabled`)
- la page d'erreur interne de Spring Boot, pour les seuls renvois internes

Un endpoint oublié n'est donc jamais public. L'API ne crée pas de session (`STATELESS`), n'accepte en CORS que l'origine `APP_URL` et ajoute ses en-têtes de sécurité (CSP, `Referrer-Policy`, `X-Content-Type-Options`, HSTS en HTTPS) aux réponses qui passent par ses filtres.

### Ouvrir une route

1. Ajouter un `requestMatchers` avant `anyRequest()`, par exemple `routes.requestMatchers(HttpMethod.POST, "/api/auth/register").permitAll();` ; les limites à respecter sont dans `.claude/rules/api.md`, « Conventions »
2. Ajouter un test qui vérifie que la route répond sans connexion, et que ses voisines restent fermées. Modèle : [`SecurityTests.java`](../apps/api/src/test/java/app/wherely/SecurityTests.java)

Les droits sur un voyage ne se règlent pas ici, mais dans le service (voir `.claude/rules/api.md`).

## Ajouter une table

Le schéma est géré par Liquibase seul ; Hibernate ne fait que le valider (`validate`). Les changesets sont appliqués au démarrage de l'API.

1. Créer un fichier dans `apps/api/src/main/resources/db/changelog/changes/`, en partant du modèle [`001-create-ref-locale.yaml`](../apps/api/src/main/resources/db/changelog/changes/001-create-ref-locale.yaml). Nommage, `id`, commentaires et contraintes : `.claude/rules/api.md`, « Base de données »
2. L'ajouter à la fin de [`db.changelog-master.yaml`](../apps/api/src/main/resources/db/changelog/db.changelog-master.yaml), qui fixe l'ordre d'application
3. Pour changer une table existante, écrire un nouveau changeset : Liquibase garde la trace de ceux déjà appliqués, et le hook `protect-files.sh` empêche l'agent de modifier un changeset commité
4. Tester : [`DatabaseMigrationTests.java`](../apps/api/src/test/java/app/wherely/DatabaseMigrationTests.java) montre comment lire la base après les migrations. Les tests utilisent un vrai PostgreSQL (Testcontainers) : Docker doit être démarré
5. Régénérer la documentation du schéma depuis la racine du dépôt, avec Docker démarré : `infra/scripts/db-docs.sh`, puis versionner [`docs/database/schema/`](database/schema/README.md). La CI échoue si elle n'est pas à jour
6. Mettre à jour le modèle de conception, [`docs/database/model.md`](database/model.md), et le cahier des charges dans Notion (7.4) si le modèle change

Une liste de valeurs (rôle, statut, type) devient une table de référence `ref_*`, dont les codes sont en majuscules (ADR-23, voir [`model.md`](database/model.md)).

Pour lire le schéma réel : [`docs/database/schema/`](database/schema/README.md), une page par table avec les commentaires des colonnes. Pour consulter la base locale : `psql` sur le PostgreSQL de Docker Compose, ou, pour l'agent, le serveur MCP `postgres` en lecture seule (rôle `wherely_readonly`).

## Modifier un endpoint

Le contrat OpenAPI [`apps/api/openapi.json`](../apps/api/openapi.json) est le seul lien entre l'API et le front. Il est généré, jamais modifié à la main.

```sh
cd apps/api
./gradlew generateOpenApiDocs   # démarre l'API sur le port 18080 avec le PostgreSQL local, écrit openapi.json
cd ../web
pnpm gen:api                    # régénère src/api/generated/schema.ts
```

Le contrat, le client généré et le code de l'endpoint vont dans la même PR. La CI échoue si `openapi.json` ou le client généré ne sont pas à jour.

Le format d'erreur est ajouté à chaque opération par `OpenApiConfig` : un controller ne le déclare pas lui-même.

## Prévu, pas encore en place

- Connexion par JWT et refresh token en cookie (sprint 3) ; la protection CSRF, désactivée tant que l'API n'utilise aucun cookie, sera revue à ce moment-là
- Modules métier, entités, repositories et pagination
- Spring Mail
