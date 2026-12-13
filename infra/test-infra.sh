#!/usr/bin/env bash
# Checks for Redis, Kafka and Keycloak (Phase 0, chunks 11 and 12), plus the port and image rules
# for the whole Compose file. Needs Docker, a ready .env at the repo root, and jq and curl on the host.
# Run: bash infra/test-infra.sh. It starts the four services if needed (the first start takes a few minutes).
# For PostgreSQL itself, see infra/postgres/test-postgres.sh.
# Secrets are never printed: the Compose config is kept in a shell variable and only filtered values are shown.
set -u

cd "$(dirname "$0")/.." || exit 1
DC=(docker compose --env-file .env -f infra/docker-compose.yml)
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}
finish() {
  echo
  echo "passed: $pass, failed: $fail"
  [ "$fail" -eq 0 ]
  exit $?
}

# 1. The Compose file is valid. (Only --quiet: the plain form prints the secrets.)
"${DC[@]}" config --quiet >/dev/null 2>&1
check "docker compose config --quiet passes" 0 $?
cfg="$("${DC[@]}" config --format json 2>/dev/null)"
cfgq() { printf '%s' "$cfg" | jq -r "$1" 2>/dev/null; }

# 2. Rules for every service: ports only on 127.0.0.1, every image pinned (a tag, never :latest).
check "every published port is bound to 127.0.0.1" "127.0.0.1" \
  "$(cfgq '[.services[].ports[]?.host_ip] | unique | join(",")')"
check "every image has a pinned tag, none is :latest" 0 \
  "$(cfgq '[.services[].image | select((contains(":") | not) or endswith(":latest"))] | length')"
check "the four services are defined" "kafka keycloak postgres redis" \
  "$(cfgq '.services | keys | join(" ")')"

# 3. Start everything and wait for the health checks.
"${DC[@]}" up -d --wait --wait-timeout 300 postgres redis kafka keycloak >/dev/null 2>&1
started=$?
check "all four services start and become healthy" 0 "$started"
if [ "$started" -ne 0 ]; then
  echo
  echo "Stopped early: a service is not healthy. See: ${DC[*]} ps -a   and   ${DC[*]} logs <service>"
  echo "Common cause: a host port is already used (ss -ltnp). Set *_HOST_PORT in .env."
  finish
fi
check "four containers report healthy" 4 \
  "$("${DC[@]}" ps --format json 2>/dev/null | jq -s 'flatten | map(select(.Health == "healthy")) | length' 2>/dev/null)"

# ---- Chunk 11: Redis ----
rport="$(cfgq '.services.redis.ports[0].published')"
check "redis is published on 127.0.0.1 and the configured port" "127.0.0.1:$rport" \
  "$("${DC[@]}" port redis 6379 2>/dev/null)"
check "redis-cli ping returns PONG" "PONG" "$("${DC[@]}" exec -T redis redis-cli ping 2>/dev/null)"

# PING through the published host port, with no redis-cli needed on the host.
host_ping() {
  ( exec 3<>"/dev/tcp/127.0.0.1/$1" || exit 1
    printf 'PING\r\n' >&3
    IFS= read -r -t 5 line <&3
    printf '%s' "${line%$'\r'}" ) 2>/dev/null
}
check "PING through 127.0.0.1:$rport returns +PONG" "+PONG" "$(host_ping "$rport")"

# ---- Chunk 11: Kafka ----
kport="$(cfgq '.services.kafka.ports[0].published')"
kimg="$(cfgq '.services.kafka.image')"
check "kafka is published on 127.0.0.1 and the configured port" "127.0.0.1:$kport" \
  "$("${DC[@]}" port kafka 9092 2>/dev/null)"

topic="chunk11-test-$$"
kt=(/opt/kafka/bin/kafka-topics.sh)
# From the host: a throwaway container on the host network uses localhost:<host port>, like a service on the host would.
docker run --rm --network host --entrypoint "${kt[0]}" "$kimg" \
  --bootstrap-server "localhost:$kport" --create --topic "$topic" --partitions 1 --replication-factor 1 >/dev/null 2>&1
check "a test topic is created from the host (localhost:$kport)" 0 $?
listed="$(docker run --rm --network host --entrypoint "${kt[0]}" "$kimg" \
  --bootstrap-server "localhost:$kport" --list 2>/dev/null)"
case "$listed" in
  *"$topic"*) check "the test topic is listed from the host" 0 0 ;;
  *) check "the test topic is listed from the host" 0 1 ;;
esac

# From a second container on the Compose network: kafka:29092 (the internal listener).
listed2="$("${DC[@]}" run --rm --no-deps -T --entrypoint "${kt[0]}" kafka \
  --bootstrap-server kafka:29092 --list 2>/dev/null)"
case "$listed2" in
  *"$topic"*) check "a second container reaches kafka:29092 and sees the topic" 0 0 ;;
  *) check "a second container reaches kafka:29092 and sees the topic" 0 1 ;;
esac
docker run --rm --network host --entrypoint "${kt[0]}" "$kimg" \
  --bootstrap-server "localhost:$kport" --delete --topic "$topic" >/dev/null 2>&1

# ---- Chunk 12: Keycloak ----
cport="$(cfgq '.services.keycloak.ports[0].published')"
check "keycloak is published on 127.0.0.1 and the configured port" "127.0.0.1:$cport" \
  "$("${DC[@]}" port keycloak 8080 2>/dev/null)"
check "keycloak management port 9000 is not published" "0" \
  "$(cfgq '[.services.keycloak.ports[]? | select(.target == 9000)] | length')"

# Like a browser: PKCE is required by the admin console client (the challenge below is the RFC 7636 example),
# and the cookie jar keeps the login session across Keycloak's redirect to the login form.
url="http://127.0.0.1:$cport/realms/master/protocol/openid-connect/auth?client_id=security-admin-console&redirect_uri=http%3A%2F%2F127.0.0.1%3A$cport%2Fadmin%2Fmaster%2Fconsole%2F&response_type=code&scope=openid&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&code_challenge_method=S256"
JAR="$(mktemp)"
check "keycloak login page answers (HTTP 200)" 200 \
  "$(curl -s -m 20 -L -c "$JAR" -b "$JAR" -o "$TMP" -w '%{http_code}' "$url")"
rm -f "$JAR"
grep -q 'kc-form-login' "$TMP"
check "the login page has the login form" 0 $?

# Keycloak's tables are in keycloak_db, read as its own user (over the network, so the password is checked).
kcsql() {
  "${DC[@]}" exec -T postgres bash -c \
    'PGPASSWORD="$KEYCLOAK_DB_PASSWORD" psql -h postgres -U keycloak_user -d keycloak_db -tAc "$1"' _ "$1" 2>/dev/null
}
tables="$(kcsql "select count(*) from information_schema.tables where table_schema='public'")"
[ "${tables:-0}" -gt 50 ] 2>/dev/null
check "keycloak_db holds Keycloak's tables (more than 50)" 0 $?
check "the realm table exists" "realm" "$(kcsql "select to_regclass('public.realm')")"
check "the master realm is stored in keycloak_db" 1 "$(kcsql "select count(*) from realm where name = 'master'")"
check "keycloak connects as keycloak_user to keycloak_db" "1" \
  "$("${DC[@]}" exec -T postgres psql -U postgres -d postgres -tAc \
    "select (count(*) > 0)::int from pg_stat_activity where datname = 'keycloak_db' and usename = 'keycloak_user'" 2>/dev/null)"

# ---- No secrets in files ----
# No password is written in a tracked or new file. Only ${VAR} references are allowed.
# .env is never searched. Only file names are printed.
leaks="$(git grep -l --untracked -E \
  '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_]*PASSWORD[A-Za-z_]*[[:space:]]*[:=][[:space:]]*[^$[:space:]]' \
  -- infra docs README.md CLAUDE.md .github ':!*.md' ':!infra/postgres/test-postgres.sh' ':!infra/test-infra.sh' 2>/dev/null)"
check "no literal password in infra, docs or CI files" "" "$leaks"

finish
