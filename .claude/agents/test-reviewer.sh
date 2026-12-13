#!/usr/bin/env bash
# Tests that .claude/agents/reviewer.md has valid front matter and is read-only.
# Run: bash .claude/agents/test-reviewer.sh
set -u

PROJECT="$(cd "$(dirname "$0")/../.." && pwd)"
FILE="$PROJECT/.claude/agents/reviewer.md"

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}

[ -f "$FILE" ]
check "reviewer.md exists" 0 $?
[ -f "$FILE" ] || { echo "passed: $pass, failed: $fail"; exit 1; }

# Front matter is the block between the first two '---' lines.
check "file starts with ---" "---" "$(head -n 1 "$FILE")"
fm="$(awk 'NR==1 && $0=="---"{f=1; next} f && $0=="---"{exit} f{print}' "$FILE")"
[ -n "$fm" ]
check "front matter is closed and not empty" 0 $?

field() { printf '%s\n' "$fm" | sed -n "s/^$1:[[:space:]]*//p" | head -n 1; }

check "name is reviewer" "reviewer" "$(field name)"
[ -n "$(field description)" ]
check "description is set" 0 $?
check "model is opus" "opus" "$(field model)"
check "tools are exactly Read, Grep, Glob" "Read, Grep, Glob" "$(field tools)"
check "skill secure-coding is listed" "secure-coding" "$(printf '%s\n' "$fm" | sed -n '/^skills:/,$p' | grep -o 'secure-coding' | head -n 1)"

# Read-only: no tool that can change files or run commands.
for t in Edit Write Bash NotebookEdit; do
  printf '%s\n' "$(field tools)" | grep -qw "$t"
  check "tools do not include $t" 1 $?
done

# The prompt body (after the front matter) is not empty.
body="$(awk 'NR==1{next} c==1{print} /^---$/ && NR>1 {c=1}' "$FILE")"
[ -n "$body" ]
check "prompt body is not empty" 0 $?

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
