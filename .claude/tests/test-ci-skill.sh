#!/usr/bin/env bash
# Tests that .claude/skills/ci/SKILL.md is valid and matches the real workflow (Phase 0, chunk 17).
# Run: bash .claude/tests/test-ci-skill.sh
set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SKILL="$ROOT/.claude/skills/ci/SKILL.md"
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

[ -f "$SKILL" ]
check "SKILL.md exists" 0 $?
[ -f "$SKILL" ] || { echo; echo "passed: $pass, failed: $fail"; exit 1; }

# 1. Front matter: the block between the first two '---' lines.
check "file starts with ---" "---" "$(head -n 1 "$SKILL")"
fm="$(awk 'NR==1 && $0=="---"{f=1; next} f && $0=="---"{exit} f{print}' "$SKILL")"
field() { printf '%s\n' "$fm" | sed -n "s/^$1:[[:space:]]*//p" | head -n 1; }
check "name is ci" "ci" "$(field name)"
[ "$(printf '%s' "$(field description)" | wc -c)" -ge 40 ]
check "description is set and useful (40+ characters)" 0 $?
check "the folder name matches the skill name" "ci" "$(basename "$(dirname "$SKILL")")"

# 2. Every path in backticks that points into the repo exists (placeholders with < > are skipped).
missing=""
for p in $(grep -oE '`(\.github|\.claude|services|infra|docs)/[^` <>*]*`' "$SKILL" | tr -d '`' | sort -u); do
  [ -e "$ROOT/$p" ] || missing="$missing $p"
done
check "every repo path mentioned in the skill exists" "" "${missing# }"

# 3. Every 'bash <script>' command in the skill points to a real script.
bad=""
for s in $(grep -oE 'bash (\.github|\.claude|services)/[A-Za-z0-9_./-]+\.sh' "$SKILL" | sed 's/^bash //' | sort -u); do
  [ -f "$ROOT/$s" ] || bad="$bad $s"
done
check "every 'bash <script>' command in the skill exists" "" "${bad# }"

# 4. The jobs named in the skill are the jobs of ci.yml, and all of them are described.
for job in changes discovery claude-tests gitleaks; do
  grep -qE "^  $job:" "$WF"
  inwf=$?
  grep -qF "\`$job\`" "$SKILL"
  check "job '$job' is in ci.yml and described in the skill" "0 0" "$inwf $?"
done

# 5. The topics the skill must cover.
for topic in \
  "how to add a service job:Add a service" \
  "path filters:changed-paths.sh" \
  "the test for the path filters:test-changed-paths.sh" \
  "the workflow rule test:test-ci-workflow.sh" \
  "pinning by full commit SHA:40" \
  "version comment next to the SHA:# v" \
  "how to find a SHA:gh api" \
  "read-only token:contents: read" \
  "no expression inside run:env:" \
  "actionlint:actionlint" \
  "gitleaks version and checksum:install-gitleaks.sh" \
  "the image check:test-image.sh" \
  "the Claude config tests:.claude/tests"; do
  label="${topic%%:*}"; needle="${topic#*:}"
  grep -qF -- "$needle" "$SKILL"
  check "the skill covers: $label" 0 $?
done

# 6. It must not copy SHAs or versions that would go stale: pinned values live in ci.yml only.
check "the skill does not repeat a full commit SHA" 0 "$(grep -cE '[0-9a-f]{40}' "$SKILL")"

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
