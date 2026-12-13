#!/usr/bin/env bash
# Checks for the gitleaks setup (Phase 0, chunk 16). gitleaks must be on PATH (see install-gitleaks.sh).
# Run: bash .github/scripts/test-gitleaks.sh
# The fake keys are random, built here, and written only to a temp folder OUTSIDE the repo.
# They are never in a file of the repo and never in a commit.
set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
INSTALL="$ROOT/.github/scripts/install-gitleaks.sh"

pass=0
fail=0
check() { # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    pass=$((pass + 1)); echo "ok   - $1"
  else
    fail=$((fail + 1)); echo "FAIL - $1 (expected '$2', got '$3')"
  fi
}

# 1. The installer pins an exact version and a SHA-256, and really checks it.
[ -f "$INSTALL" ]
check "install-gitleaks.sh exists" 0 $?
grep -qE '^GITLEAKS_VERSION="[0-9]+\.[0-9]+\.[0-9]+"$' "$INSTALL" 2>/dev/null
check "the installer pins an exact version" 0 $?
grep -qE '^GITLEAKS_SHA256="[0-9a-f]{64}"' "$INSTALL" 2>/dev/null
check "the installer pins a SHA-256" 0 $?
grep -q 'sha256sum -c' "$INSTALL" 2>/dev/null
check "the installer verifies the checksum before using the file" 0 $?
grep -qE '^url=.*latest' "$INSTALL" 2>/dev/null
check "the download URL is a fixed version, never 'latest'" 1 $?

# 2. The CLI is installed and is the pinned version.
command -v gitleaks >/dev/null 2>&1
check "gitleaks is on PATH" 0 $?
command -v gitleaks >/dev/null 2>&1 || { echo; echo "passed: $pass, failed: $fail"; exit 1; }
want="$(sed -n 's/^GITLEAKS_VERSION="\(.*\)"$/\1/p' "$INSTALL" 2>/dev/null)"
check "gitleaks is the pinned version" "$want" "$(gitleaks version 2>/dev/null | tr -d 'v')"

# 3. A fake key planted outside the repo is found.
WORK="$(mktemp -d)"
REPORT="$(mktemp)"
trap 'rm -rf "$WORK" "$REPORT"' EXIT
case "$WORK/" in "$ROOT"/*) check "the planted folder is outside the repo" 0 1 ;; *) check "the planted folder is outside the repo" 0 0 ;; esac

rand() { LC_ALL=C tr -dc "$1" </dev/urandom | head -c "$2"; }
aws_key="AKIA$(rand 'A-Z2-7' 16)"
gh_token="ghp_$(rand 'A-Za-z0-9' 36)"
printf 'aws_access_key_id = %s\ngithub_token = "%s"\n' "$aws_key" "$gh_token" > "$WORK/deploy-notes.txt"

gitleaks dir "$WORK" --no-banner --redact --report-format json --report-path "$REPORT" >/dev/null 2>&1
check "a planted fake key makes gitleaks fail (exit 1)" 1 $?
[ "$(jq 'length' "$REPORT" 2>/dev/null || echo 0)" -ge 1 ]
check "the planted key is reported" 0 $?
grep -qF -e "$aws_key" -e "$gh_token" "$REPORT"
check "the report is redacted (the fake secret is not printed)" 1 $?

# 4. A folder without secrets passes.
mkdir "$WORK/clean" && echo "just text, nothing secret" > "$WORK/clean/readme.txt"
gitleaks dir "$WORK/clean" --no-banner --redact >/dev/null 2>&1
check "a clean folder passes (exit 0)" 0 $?

# 5. The repository history has no leaks. (Committed files only: a local .env is never read.)
(cd "$ROOT" && gitleaks git --no-banner --redact . >/dev/null 2>&1)
check "the repository history has no leaks" 0 $?

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
