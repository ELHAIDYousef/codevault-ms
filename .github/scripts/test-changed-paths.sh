#!/usr/bin/env bash
# Tests for .github/scripts/changed-paths.sh (the path filters of the CI workflow).
# Run: bash .github/scripts/test-changed-paths.sh
set -u

SCRIPT="$(cd "$(dirname "$0")" && pwd)/changed-paths.sh"

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}

# run_filter <changed files, one per line> [RUN_ALL value]: prints the two outputs on one line.
run_filter() {
  printf '%s' "$1" | RUN_ALL="${2:-false}" bash "$SCRIPT" 2>&1 | tr '\n' ' ' | sed 's/ $//'
}

NONE="discovery=false claude=false"
check "a docs-only change runs nothing"       "$NONE"                          "$(run_filter $'docs/SPEC.md\nREADME.md')"
check "a change in services/discovery"        "discovery=true claude=false"    "$(run_filter $'services/discovery/src/main/java/A.java')"
check "a change in the discovery pom"         "discovery=true claude=false"    "$(run_filter $'services/discovery/pom.xml')"
check "a change in .claude/hooks"             "discovery=false claude=true"    "$(run_filter $'.claude/hooks/fast-tests.sh')"
check "a change in .claude/tests"             "discovery=false claude=true"    "$(run_filter $'.claude/tests/test-reviewer.sh')"
check "a change in the CI workflow runs all"  "discovery=true claude=true"     "$(run_filter $'.github/workflows/ci.yml')"
check "a change in both areas"                "discovery=true claude=true"     "$(run_filter $'services/discovery/pom.xml\n.claude/settings.json')"
check "a similar folder name does not match"  "$NONE"                          "$(run_filter $'services/discovery-extra/x.txt\nfoo/.claude/x')"
check "an empty change list runs nothing"     "$NONE"                          "$(run_filter '')"
check "RUN_ALL=true runs everything"          "discovery=true claude=true"     "$(run_filter $'docs/SPEC.md' true)"
check "RUN_ALL=true with an empty list"       "discovery=true claude=true"     "$(run_filter '' true)"
check "other infra changes run nothing here"  "$NONE"                          "$(run_filter $'infra/docker-compose.yml')"

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
