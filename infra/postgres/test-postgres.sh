#!/usr/bin/env bash
# Checks for the PostgreSQL service (Phase 0, chunk 10).
# Needs Docker and a ready .env at the repo root (see .env.example). Run: bash infra/postgres/test-postgres.sh
# It starts the postgres service if needed. Passwords never leave the container and are never printed.
# If you change a password in .env after the first start, the data volume still holds the old one:
# remove it with "docker compose --env-file .env -f infra/docker-compose.yml down -v" (this deletes the data).
set -u

cd "$(dirname "$0")/../.." || exit 1
DC=(docker compose --env-file .env -f infra/docker-compose.yml)

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}

# database, owner user, name of the password variable (inside the container)
DBS=(users_db snippets_db engagement_db notifications_db audit_db keycloak_db)
USERS=(users_user snippets_user engagement_user notifications_user audit_user keycloak_user)
PWVARS=(USERS_DB_PASSWORD SNIPPETS_DB_PASSWORD ENGAGEMENT_DB_PASSWORD NOTIFICATIONS_DB_PASSWORD AUDIT_DB_PASSWORD KEYCLOAK_DB_PASSWORD)

# Connections use the service name "postgres" (the container's network address), the same path a real
# client takes through the published port. Not 127.0.0.1: inside the container, the image trusts
# the local socket and loopback without a password, so passwords would not be checked there.

# can_connect <user> <password-variable> <database>: 0 if the login works.
can_connect() {
  "${DC[@]}" exec -T postgres bash -c \
    "PGPASSWORD=\"\$$2\" psql -h postgres -U '$1' -d '$3' -tAc 'select 1'" >/dev/null 2>&1
}

# 1. The Compose file is valid. (Only --quiet: the plain form prints the secrets.)
"${DC[@]}" config --quiet >/dev/null 2>&1
check "docker compose config --quiet passes" 0 $?

# 2. The service starts and becomes healthy.
"${DC[@]}" up -d --wait postgres >/dev/null 2>&1
started=$?
check "postgres starts and is healthy" 0 "$started"
if [ "$started" -ne 0 ]; then
  # Without a running service, every "refused" check below would pass for the wrong reason.
  echo
  echo "Stopped early: the service is not healthy. See: ${DC[*]} ps -a   and   ${DC[*]} logs postgres"
  echo "Common cause: port 5432 is already used on this machine (ss -ltnp | grep 5432)."
  echo "passed: $pass, failed: $fail"
  exit 1
fi

# 3. The port is published on 127.0.0.1 only, on the host port from POSTGRES_HOST_PORT (default 5432).
#    The config is piped straight into jq, so only the address and port are ever shown, never secrets.
wanted="$("${DC[@]}" config --format json 2>/dev/null |
  jq -r '.services.postgres.ports[0] | "\(.host_ip):\(.published)"' 2>/dev/null)"
check "compose publishes postgres on 127.0.0.1 only" "127.0.0.1" "${wanted%%:*}"
actual="$("${DC[@]}" port postgres 5432 2>/dev/null)"
check "the running container uses that host port" "$wanted" "$actual"

# 4. The six databases exist.
list="$("${DC[@]}" exec -T postgres psql -U postgres -d postgres -tAc \
  "select datname from pg_database where datname like '%\_db' order by 1" 2>/dev/null)"
check "the six databases exist" "audit_db engagement_db keycloak_db notifications_db snippets_db users_db" \
  "$(echo $list)"

# 5. Each owner user connects to its own database and is refused on the five others.
for i in "${!DBS[@]}"; do
  can_connect "${USERS[$i]}" "${PWVARS[$i]}" "${DBS[$i]}"
  check "${USERS[$i]} connects to ${DBS[$i]}" 0 $?
  for j in "${!DBS[@]}"; do
    [ "$i" = "$j" ] && continue
    can_connect "${USERS[$i]}" "${PWVARS[$i]}" "${DBS[$j]}"
    [ $? -ne 0 ]
    check "${USERS[$i]} is refused on ${DBS[$j]}" 0 $?
  done
  # A wrong password is refused too.
  "${DC[@]}" exec -T postgres bash -c \
    "PGPASSWORD='wrong-password' psql -h postgres -U '${USERS[$i]}' -d '${DBS[$i]}' -tAc 'select 1'" >/dev/null 2>&1
  [ $? -ne 0 ]
  check "${USERS[$i]} is refused with a wrong password" 0 $?
done

# 6. The owner is a plain user: not a superuser, cannot create roles or databases.
bad="$("${DC[@]}" exec -T postgres psql -U postgres -d postgres -tAc \
  "select count(*) from pg_roles where rolname like '%\_user' and (rolsuper or rolcreaterole or rolcreatedb)" 2>/dev/null)"
check "owner users have no superuser, createrole or createdb right" 0 "$bad"

# 7. No password is written in a tracked or new file. Only ${VAR} references are allowed.
#    .env is never searched. Only file names are printed.
leaks="$(git grep -l --untracked -E \
  '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_]*PASSWORD[A-Za-z_]*[[:space:]]*[:=][[:space:]]*[^$[:space:]]' \
  -- infra docs README.md CLAUDE.md .github ':!*.md' ':!infra/postgres/test-postgres.sh' 2>/dev/null)"
check "no literal password in infra, docs or CI files" "" "$leaks"
git grep -q -E 'PASSWORD[A-Za-z_]*=change-me' -- .env.example
check ".env.example holds placeholders only" 0 $?

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
