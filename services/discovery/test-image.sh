#!/usr/bin/env bash
# Checks the discovery Docker image (Phase 0, chunk 14). Needs Docker. Run: bash services/discovery/test-image.sh
# It builds the image, starts a container on a free host port bound to 127.0.0.1, checks it, and removes it.
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE="codevault/discovery:test"
NAME="codevault-discovery-test-$$"

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}
cleanup() {
  docker rm -f "$NAME" >/dev/null 2>&1
  docker rmi "$IMAGE" >/dev/null 2>&1   # leave no test image behind
}
trap cleanup EXIT

# 1. Static rules for the Dockerfile.
[ -f "$DIR/Dockerfile" ]
check "Dockerfile exists" 0 $?
froms="$(grep -E '^FROM ' "$DIR/Dockerfile" 2>/dev/null | awk '{print $2}')"
[ -n "$froms" ]
check "Dockerfile has FROM lines" 0 $?
bad=0
for f in $froms; do
  case "$f" in
    *:latest | *:) bad=$((bad + 1)) ;;
    *:*) ;;
    *) bad=$((bad + 1)) ;;
  esac
done
check "every base image has a pinned tag, none is :latest" 0 "$bad"
grep -qE '^USER +[^ ]+' "$DIR/Dockerfile" 2>/dev/null
check "Dockerfile sets a USER" 0 $?
grep -q 'SERVER_ADDRESS=0.0.0.0' "$DIR/Dockerfile" 2>/dev/null
check "Dockerfile overrides server.address with 0.0.0.0" 0 $?
grep -q -- '-Xmx' "$DIR/Dockerfile" 2>/dev/null
check "Dockerfile caps the heap (-Xmx)" 0 $?

# 2. The jar is built with the wrapper (tests are not repeated here), then the image is built from it.
(cd "$DIR" && ./mvnw -B -ntp -q -DskipTests package >/dev/null 2>&1)
check "the jar builds with ./mvnw" 0 $?
docker build -q -t "$IMAGE" "$DIR" >/dev/null 2>&1
check "docker build works" 0 $?

# 3. Run it. Host port 0 lets Docker pick a free port, bound to 127.0.0.1 only.
docker run -d --name "$NAME" -p 127.0.0.1::8761 "$IMAGE" >/dev/null 2>&1
check "container starts" 0 $?
hostport="$(docker port "$NAME" 8761/tcp 2>/dev/null | head -n 1 | sed 's/.*://')"
code=000
for _ in $(seq 1 60); do
  code="$(curl -s -m 2 -o /dev/null -w '%{http_code}' "http://127.0.0.1:${hostport:-0}/actuator/health" 2>/dev/null)"
  [ "$code" = "200" ] && break
  sleep 1
done
check "the container answers on 8761 (health, through the published port)" 200 "$code"
check "the Eureka dashboard answers" 200 "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:${hostport:-0}/" 2>/dev/null)"

# 4. Not root, heap capped, listening on all interfaces inside the container.
uid="$(docker exec "$NAME" id -u 2>/dev/null)"
[ -n "$uid" ] && [ "$uid" != "0" ]
check "the container does not run as root (uid $uid)" 0 $?
check "the image has a non-root USER" "0" "$(docker image inspect -f '{{.Config.User}}' "$IMAGE" 2>/dev/null | grep -Ec '^(0|root)?(:.*)?$')"
cmdline="$(docker exec "$NAME" cat /proc/1/cmdline 2>/dev/null | tr '\0' ' ')"
case "$cmdline" in
  *-Xmx*) check "the running JVM has a heap cap (-Xmx)" 0 0 ;;
  *) check "the running JVM has a heap cap (-Xmx)" 0 1 ;;
esac
check "the host port is bound to 127.0.0.1 only" "127.0.0.1" "$(docker port "$NAME" 8761/tcp 2>/dev/null | head -n 1 | sed 's/:[0-9]*$//')"

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
