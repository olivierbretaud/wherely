-- Rôle wherely_readonly, utilisé par le serveur MCP PostgreSQL de l'agent (.claude/mcp/postgres.sh).
-- Développement local uniquement : identifiants fictifs, jamais créé en production.
-- Il ne peut modifier aucune table. Comme tout rôle, il peut créer des tables temporaires et des « large
-- objects » : sans effet sur les données de l'application.
-- Lancé par PostgreSQL à la création d'une base neuve ; sur une base existante, le lancer à la main
-- (README.md, « Serveurs MCP de l'agent »). Peut être relancé sans risque.
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'wherely_readonly') THEN
    CREATE ROLE wherely_readonly LOGIN PASSWORD 'wherely_readonly';
  END IF;
END
$$;

-- Lecture seule par défaut, en plus des droits ci-dessous ; requêtes et connexions limitées
ALTER ROLE wherely_readonly SET default_transaction_read_only = on;
ALTER ROLE wherely_readonly SET statement_timeout = '15s';
ALTER ROLE wherely_readonly CONNECTION LIMIT 3;

GRANT CONNECT ON DATABASE wherely TO wherely_readonly;
GRANT USAGE ON SCHEMA public TO wherely_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO wherely_readonly;
-- Tables créées plus tard par Liquibase, avec le rôle wherely
ALTER DEFAULT PRIVILEGES FOR ROLE wherely IN SCHEMA public GRANT SELECT ON TABLES TO wherely_readonly;
