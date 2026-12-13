#!/usr/bin/env bash
# Tests for .claude/hooks/fast-tests.sh. Run: bash .claude/tests/test-fast-tests.sh
# Each case builds a temp git repo with a stub ./mvnw, then feeds the hook a Stop input.
set -u

HOOK="$(cd "$(dirname "$0")/../hooks" && pwd)/fast-tests.sh"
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
[ -n "${STUB_SLEEP:-}" ] && sleep "$STUB_SLEEP"
exit "${STUB_EXIT:-0}"
EOF
  chmod +x "$dir/services/discovery/mvnw"
  echo "base" > "$dir/docs/a.md"
  echo "class A {}" > "$dir/services/discovery/src/A.java"
  git -C "$dir" init -q -b main
  git -C "$dir" -c user.name=t -c user.email=t@t add -A
  git -C "$dir" -c user.name=t -c user.email=t@t commit -q -m init
}

BASH_BIN="$(command -v bash)"

# run_hook <cwd> <stop_hook_active> <stub_exit> [path]: prints the exit code.
# The optional 4th argument replaces PATH for the hook (to simulate a missing tool).
# CLAUDE_PROJECT_DIR is $HOOK_PROJECT if set (empty means "not set"), otherwise the cwd itself.
run_hook() {
  local cwd="$1" active="$2" stub="$3" path="${4:-$PATH}" project="${HOOK_PROJECT-$1}"
  : > "$WORK/calls.log"
  printf '{"session_id":"s1","cwd":"%s","hook_event_name":"Stop","stop_hook_active":%s}' \
    "$cwd" "$active" |
    PATH="$path" CLAUDE_PROJECT_DIR="$project" CALLS_LOG="$WORK/calls.log" STUB_EXIT="$stub" "$BASH_BIN" "$HOOK" \
      >"$WORK/out.txt" 2>"$WORK/err.txt"
  echo $?
}

# make_bin <dir> <tool...>: a folder holding only symlinks to the given tools.
make_bin() {
  local dir="$1"; shift
  mkdir -p "$dir"
  local t
  for t in "$@"; do ln -s "$(command -v "$t")" "$dir/$t"; done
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
check "worktree path works (failing gives 2)" 2 "$(HOOK_PROJECT="$R5" run_hook "$WORK/wt" false 1)"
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

# 9. A slow service is stopped by the time limit: exit 2 and a clear message.
export FAST_TESTS_BUDGET=2
start=$SECONDS
check "slow tests give exit 2" 2 "$(STUB_SLEEP=30 run_hook "$R1" false 0)"
elapsed=$((SECONDS - start))
grep -q "tests timed out in services/discovery" "$WORK/err.txt" && check "timeout message names the service" 0 0 \
  || check "timeout message names the service" 0 1
[ "$elapsed" -lt 15 ] && check "slow tests are cut short (under 15 s)" 0 0 \
  || check "slow tests are cut short (under 15 s)" 0 "took ${elapsed}s"
unset FAST_TESTS_BUDGET
grep -q 'FAST_TESTS_BUDGET:-270' "$HOOK" && check "default budget is 270 s (under the 300 s hook limit)" 0 0 \
  || check "default budget is 270 s (under the 300 s hook limit)" 0 1

# 10. Missing tools or a failing git diff give exit 1 and a message, never a quiet 0.
make_bin "$WORK/bin-nojq" cat git tail timeout mktemp rm
check "missing jq gives exit 1" 1 "$(run_hook "$R1" false 1 "$WORK/bin-nojq")"
grep -qi "jq" "$WORK/err.txt" && check "missing jq is explained on stderr" 0 0 \
  || check "missing jq is explained on stderr" 0 1

make_bin "$WORK/bin-nogit" cat jq tail timeout mktemp rm
check "missing git gives exit 1" 1 "$(run_hook "$R1" false 1 "$WORK/bin-nogit")"
grep -qi "git" "$WORK/err.txt" && check "missing git is explained on stderr" 0 0 \
  || check "missing git is explained on stderr" 0 1

R10="$WORK/r10"; mkdir -p "$R10"; git -C "$R10" init -q -b main   # no commit, so "git diff HEAD" fails
check "failing git diff gives exit 1" 1 "$(run_hook "$R10" false 1)"
grep -qi "git diff" "$WORK/err.txt" && check "git diff failure is explained on stderr" 0 0 \
  || check "git diff failure is explained on stderr" 0 1

# 12. The hook only runs inside this repository (project = CLAUDE_PROJECT_DIR).
# 12a. A changed, failing service in ANOTHER repo: exit 0, ./mvnw never called.
R12="$WORK/r12"; make_repo "$R12"
echo "class A { int z; }" > "$R12/services/discovery/src/A.java"
check "other repo gives exit 0" 0 "$(HOOK_PROJECT="$R3" run_hook "$R12" false 1)"
check "other repo: mvnw is never called" 0 "$(wc -c < "$WORK/calls.log" | tr -d ' ')"
# 12b. A worktree of the project repo, and the project's own subfolder: still runs.
check "worktree of the project repo runs" 2 "$(HOOK_PROJECT="$R5" run_hook "$WORK/wt" false 1)"
check "project dir is a subfolder of the repo: runs" 2 "$(HOOK_PROJECT="$R1/services/discovery" run_hook "$R1" false 1)"
# 12c. Same repo, project given as the worktree and cwd as the main checkout: still same repo.
echo "class A { int w; }" > "$R5/services/discovery/src/A.java"
check "main checkout with project = worktree runs" 2 "$(HOOK_PROJECT="$WORK/wt" run_hook "$R5" false 1)"
# 12d. CLAUDE_PROJECT_DIR missing or not a git repo: we cannot verify, so a visible error (exit 1).
check "empty CLAUDE_PROJECT_DIR gives exit 1" 1 "$(HOOK_PROJECT="" run_hook "$R1" false 1)"
grep -q "CLAUDE_PROJECT_DIR" "$WORK/err.txt" && check "empty project dir is explained on stderr" 0 0 \
  || check "empty project dir is explained on stderr" 0 1
check "project dir outside git gives exit 1" 1 "$(HOOK_PROJECT="$WORK/plain" run_hook "$R1" false 1)"
check "mvnw is not called when the project is unknown" 0 "$(wc -c < "$WORK/calls.log" | tr -d ' ')"

# 11. The loop guard is documented in the script.
grep -q "block once, then allow" "$HOOK" && check "loop guard comment is present" 0 0 \
  || check "loop guard comment is present" 0 1

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
