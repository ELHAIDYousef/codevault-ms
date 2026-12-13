#!/usr/bin/env bash
# Static checks of .github/workflows/ci.yml against the project's CI rules (Phase 0, chunks 15 and 16).
# Run: bash .github/scripts/test-ci-workflow.sh
# For a full syntax check, also run actionlint (see .claude/skills/ci/SKILL.md).
set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WF="$ROOT/.github/workflows/ci.yml"

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}

[ -f "$WF" ]
check "ci.yml exists" 0 $?
[ -f "$WF" ] || { echo; echo "passed: $pass, failed: $fail"; exit 1; }

# 1. Least privilege: one top-level permissions block, contents: read only.
check "top-level permissions is contents: read only" "permissions: contents: read" \
  "$(awk '/^permissions:/{f=1; printf "permissions:"; next} f && /^  [a-z-]+:/{gsub(/^  /,""); printf " %s", $0; next} f{exit}' "$WF")"
check "no job overrides permissions" 0 "$(grep -cE '^    permissions:' "$WF")"

# 2. Every action is pinned to a full 40-character commit SHA, with the version in a comment.
uses_total="$(grep -cE '^\s*-?\s*uses:' "$WF")"
uses_pinned="$(grep -cE '^\s*-?\s*uses: [A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@[0-9a-f]{40} # v[0-9]+(\.[0-9]+)*' "$WF")"
check "every 'uses:' is pinned by SHA with a version comment" "$uses_total" "$uses_pinned"
[ "$uses_total" -gt 0 ]
check "the workflow uses at least one action" 0 $?

# 3. No ${{ }} expression inside a run: script (script injection). Use env: and "$VAR" instead.
check "no \${{ }} expression inside run: scripts" 0 "$(awk '
  /^[[:space:]]*(-[[:space:]]+)?run:/ {
    match($0, /^[[:space:]]*/); base = RLENGTH; in_run = 1
    if ($0 ~ /\$\{\{/) bad++
    next
  }
  in_run {
    match($0, /^[[:space:]]*/)
    if ($0 ~ /^[[:space:]]*$/) next
    if (RLENGTH > base) { if ($0 ~ /\$\{\{/) bad++ } else in_run = 0
  }
  END { print bad + 0 }' "$WF")"

# 4. Every job has a timeout; every checkout does not keep the token.
check "every job has timeout-minutes" "$(grep -cE '^    runs-on:' "$WF")" "$(grep -cE '^    timeout-minutes:' "$WF")"
check "every checkout sets persist-credentials: false" "$(grep -cE 'uses: actions/checkout@' "$WF")" \
  "$(grep -cE '^\s+persist-credentials: false' "$WF")"

# 5. The expected jobs exist.
for job in changes discovery claude-tests gitleaks; do
  grep -qE "^  $job:" "$WF"
  check "job '$job' exists" 0 $?
done

# 6. What each job runs.
grep -qE '\./mvnw -B -ntp verify' "$WF"
check "discovery job runs ./mvnw -B -ntp verify" 0 $?
grep -qE 'bash test-image\.sh' "$WF"
check "discovery job builds and checks the image" 0 $?
grep -qE '\.claude/tests/test-\*\.sh' "$WF"
check "claude-tests job runs the scripts in .claude/tests" 0 $?
grep -qE 'install-gitleaks\.sh' "$WF"
check "gitleaks job installs the verified gitleaks CLI" 0 $?
grep -qE 'gitleaks git ' "$WF"
check "gitleaks job scans the repository history" 0 $?
grep -qE 'test-gitleaks\.sh' "$WF"
check "gitleaks job runs the planted-key self-test" 0 $?
grep -qE 'changed-paths\.sh' "$WF"
check "the changes job uses changed-paths.sh" 0 $?

# 7. Path filters: discovery and claude-tests depend on 'changes'. gitleaks has no filter and no condition.
check "discovery waits for the path filter" 1 "$(awk '/^  discovery:/{f=1;next} /^  [a-z-]+:/{f=0} f && /needs: changes/' "$WF" | wc -l)"
check "claude-tests waits for the path filter" 1 "$(awk '/^  claude-tests:/{f=1;next} /^  [a-z-]+:/{f=0} f && /needs: changes/' "$WF" | wc -l)"
check "gitleaks has no 'if:' (runs on every pull request and push)" 0 \
  "$(awk '/^  gitleaks:/{f=1;next} /^  [a-z-]+:/{f=0} f && /^    if:/' "$WF" | wc -l)"

# 8. Triggers: every pull request and every push.
grep -qE '^  pull_request:' "$WF"
check "runs on pull_request" 0 $?
grep -qE '^  push:' "$WF"
check "runs on push" 0 $?

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
