#!/bin/bash
# Runs once, on the first start (empty data folder), through /docker-entrypoint-initdb.d.
# Creates one database per service, each with its own owner user and its own password.
# Passwords come from the container environment (set from .env). They are never written in this file.
#
# Least privilege:
#   - Each user owns exactly one database.
#   - The default right of every other user to connect (PUBLIC) is removed on each database,
#     so a user is refused on the databases it does not own.
#   - Owner users are plain users: no superuser, no createrole, no createdb.
#
# To apply changed passwords later, remove the data volume (this deletes the data):
#   docker compose --env-file .env -f infra/docker-compose.yml down -v
set -euo pipefail

# create_db <database> <owner user> <name of the password variable>
create_db() {
  local db="$1" owner="$2" pwvar="$3"
  local pw="${!pwvar:-}"
  if [ -z "$pw" ]; then
    echo "init.sh: $pwvar is empty. Set it in .env (see .env.example)." >&2
    exit 1
  fi

  # The password goes in through an environment variable and psql's \getenv, not on the command line.
  # :"name" quotes an identifier and :'name' quotes a string, so odd characters cannot break the SQL.
  # log_min_error_statement = panic keeps a failing statement (and its password) out of the server log.
  PGINIT_PW="$pw" psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
    -v db="$db" -v owner="$owner" <<'SQL'
\getenv pw PGINIT_PW
SET log_min_error_statement = panic;
CREATE ROLE :"owner" LOGIN PASSWORD :'pw';
CREATE DATABASE :"db" OWNER :"owner";
REVOKE ALL ON DATABASE :"db" FROM PUBLIC;
SQL
}

create_db users_db         users_user         USERS_DB_PASSWORD
create_db snippets_db      snippets_user      SNIPPETS_DB_PASSWORD
create_db engagement_db    engagement_user    ENGAGEMENT_DB_PASSWORD
create_db notifications_db notifications_user NOTIFICATIONS_DB_PASSWORD
create_db audit_db         audit_user         AUDIT_DB_PASSWORD
create_db keycloak_db      keycloak_user      KEYCLOAK_DB_PASSWORD

# The default "postgres" database also allows everyone to connect. Only the superuser needs it.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -c 'REVOKE ALL ON DATABASE postgres FROM PUBLIC'
