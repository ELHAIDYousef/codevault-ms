#!/usr/bin/env bash
# Tests that .claude/settings.json registers the Stop hook, and that the registered
# command blocks the stop when tests fail. Run: bash .claude/hooks/test-settings-hook.sh
set -u

PROJECT="$(cd "$(dirname "$0")/../.." && pwd)"
SETTINGS="$PROJECT/.claude/settings.json"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}

# 1. The file is valid JSON.
jq -e . "$SETTINGS" >/dev/null 2>&1
check "settings.json parses" 0 $?

# 2. One Stop hook, type command, pointing at fast-tests.sh, timeout 300.
cmd="$(jq -r '.hooks.Stop[0].hooks[0].command // empty' "$SETTINGS")"
check "Stop hook type is command" "command" "$(jq -r '.hooks.Stop[0].hooks[0].type // empty' "$SETTINGS")"
case "$cmd" in
  *.claude/hooks/fast-tests.sh*) check "command points to fast-tests.sh" 0 0 ;;
  *) check "command points to fast-tests.sh" 0 1 ;;
esac
check "timeout is 300 seconds" 300 "$(jq -r '.hooks.Stop[0].hooks[0].timeout // empty' "$SETTINGS")"
check "only one Stop hook registered" 1 "$(jq -r '[.hooks.Stop[].hooks[]] | length' "$SETTINGS")"

# 3. Existing permissions are still there.
check "permissions allow list kept" 8 "$(jq -r '.permissions.allow | length' "$SETTINGS")"
check "permissions deny list kept" 2 "$(jq -r '.permissions.deny | length' "$SETTINGS")"

# 4. Run the registered command with a deliberately failing stub: the stop is blocked.
REPO="$WORK/repo"
mkdir -p "$REPO/services/discovery/src"
cat > "$REPO/services/discovery/mvnw" <<'EOF'
#!/usr/bin/env bash
echo "stub: tests failed"
exit 1
EOF
chmod +x "$REPO/services/discovery/mvnw"
echo "class A {}" > "$REPO/services/discovery/src/A.java"
# The hook only runs inside its own repo, so the temp repo is the project and holds a copy of the hook.
mkdir -p "$REPO/.claude/hooks"
cp "$PROJECT/.claude/hooks/fast-tests.sh" "$REPO/.claude/hooks/fast-tests.sh"
git -C "$REPO" init -q -b main
git -C "$REPO" -c user.name=t -c user.email=t@t add -A
git -C "$REPO" -c user.name=t -c user.email=t@t commit -q -m init
echo "class A { int x; }" > "$REPO/services/discovery/src/A.java"

printf '{"session_id":"s1","cwd":"%s","hook_event_name":"Stop","stop_hook_active":false}' "$REPO" |
  CLAUDE_PROJECT_DIR="$REPO" bash -c "$cmd" >"$WORK/out.txt" 2>"$WORK/err.txt"
check "registered command blocks the stop (exit 2)" 2 $?
grep -q "stub: tests failed" "$WORK/err.txt"
check "test failure is shown on stderr" 0 $?

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
