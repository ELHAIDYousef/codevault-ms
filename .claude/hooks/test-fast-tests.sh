#!/usr/bin/env bash
# Tests for fast-tests.sh. Run: bash .claude/hooks/test-fast-tests.sh
# Each case builds a temp git repo with a stub ./mvnw, then feeds the hook a Stop input.
set -u

HOOK="$(cd "$(dirname "$0")" && pwd)/fast-tests.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0

# make_repo <dir>: git repo with services/discovery and a stub mvnw.
# The stub logs its calls to $CALLS_LOG and exits with $STUB_EXIT (default 0).
make_repo() {
  local dir="$1"
  mkdir -p "$dir/services/discovery/src" "$dir/docs"
  cat > "$dir/services/discovery/mvnw" <<'EOF'
#!/usr/bin/env bash
echo "$PWD :: $*" >> "$CALLS_LOG"
echo "stub mvnw output"
exit "${STUB_EXIT:-0}"
EOF
  chmod +x "$dir/services/discovery/mvnw"
  echo "base" > "$dir/docs/a.md"
  echo "class A {}" > "$dir/services/discovery/src/A.java"
  git -C "$dir" init -q -b main
  git -C "$dir" -c user.name=t -c user.email=t@t add -A
  git -C "$dir" -c user.name=t -c user.email=t@t commit -q -m init
}

# run_hook <cwd> <stop_hook_active> <stub_exit>: prints the exit code.
run_hook() {
  local cwd="$1" active="$2" stub="$3"
  : > "$WORK/calls.log"
  printf '{"session_id":"s1","cwd":"%s","hook_event_name":"Stop","stop_hook_active":%s}' \
    "$cwd" "$active" |
    CALLS_LOG="$WORK/calls.log" STUB_EXIT="$stub" bash "$HOOK" >"$WORK/out.txt" 2>"$WORK/err.txt"
  echo $?
}

check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected $2, got $3)"
  fi
}

# 1. Failing tests in a changed service give exit 2.
R1="$WORK/r1"; make_repo "$R1"
echo "class A { int x; }" > "$R1/services/discovery/src/A.java"
check "failing tests give exit 2" 2 "$(run_hook "$R1" false 1)"
grep -q "stub mvnw output" "$WORK/err.txt" && check "failure output goes to stderr" 0 0 \
  || check "failure output goes to stderr" 0 1
grep -q ":: -B test" "$WORK/calls.log" && check "runs ./mvnw -B test" 0 0 \
  || check "runs ./mvnw -B test" 0 1

# 2. Passing tests give exit 0.
check "passing tests give exit 0" 0 "$(run_hook "$R1" false 0)"

# 3. A change outside services/ gives exit 0 and runs nothing.
R3="$WORK/r3"; make_repo "$R3"
echo "changed" > "$R3/docs/a.md"
check "change outside services gives exit 0" 0 "$(run_hook "$R3" false 1)"
check "nothing runs for docs-only change" 0 "$(wc -c < "$WORK/calls.log" | tr -d ' ')"

# 4. stop_hook_active true gives exit 0, even with a failing change.
check "stop_hook_active true gives exit 0" 0 "$(run_hook "$R1" true 1)"

# 5. A worktree path works.
R5="$WORK/r5"; make_repo "$R5"
git -C "$R5" worktree add -q "$WORK/wt" -b feature
echo "class A { int y; }" > "$WORK/wt/services/discovery/src/A.java"
check "worktree path works (failing gives 2)" 2 "$(run_hook "$WORK/wt" false 1)"
grep -q "^$WORK/wt/services/discovery ::" "$WORK/calls.log" && check "runs inside the worktree" 0 0 \
  || check "runs inside the worktree" 0 1

# 6. cwd in a subfolder of the repo still works.
check "cwd in a subfolder works" 2 "$(run_hook "$R1/services/discovery/src" false 1)"

# 7. A new untracked file in a service counts as a change.
R7="$WORK/r7"; make_repo "$R7"
echo "class B {}" > "$R7/services/discovery/src/B.java"
check "untracked file in a service runs tests" 2 "$(run_hook "$R7" false 1)"

# 8. cwd that is not a git repo gives exit 0 (nothing to check).
mkdir -p "$WORK/plain"
check "not a git repo gives exit 0" 0 "$(run_hook "$WORK/plain" false 1)"

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
