#!/usr/bin/env bash
# Stop hook: run fast tests of every service that has changes.
# Input: Stop hook JSON on stdin. The project folder comes from "cwd", not CLAUDE_PROJECT_DIR.
# Exit 0: allow the stop. Exit 2: block the stop (test output goes to stderr for Claude).
# Exit 1: the hook itself is broken (missing tool, git error). Visible error, does not block.
#
# Time: the hook has a 300 s limit in settings.json. FAST_TESTS_BUDGET (default 270 s)
# is shared by all services, so we stop ourselves and say so, instead of being killed quietly.
# The first ./mvnw run downloads Maven and dependencies, so a cold cache can hit the limit.
set -u

# A broken hook must be visible: exit 1 with a message. Exit 0 would look like "tests passed".
die() {
  echo "fast-tests hook error: $*" >&2
  exit 1
}

for tool in jq git timeout mktemp; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed or not in PATH. Tests were NOT run."
done

input="$(cat)"

# Loop guard: "block once, then allow" is intended. After we block once, Claude gets one
# chance to fix the tests. On the next stop (stop_hook_active is true) we let it stop,
# so the hook can never trap the session in an endless loop.
if [ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false')" = "true" ]; then
  exit 0
fi

cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0

# Works for a normal checkout, a subfolder and a git worktree.
root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || exit 0

# Only run inside THIS repository. We never run ./mvnw from some other repo's folder.
# Compare the git common dir (the shared .git), not the folder: a worktree has its own
# folder but the same common dir, so comparing with CLAUDE_PROJECT_DIR directly would break it.
project="${CLAUDE_PROJECT_DIR:-}"
[ -n "$project" ] || die "CLAUDE_PROJECT_DIR is not set, cannot tell if this is our repository. Tests were NOT run."
project_common="$(git -C "$project" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
  || die "CLAUDE_PROJECT_DIR ($project) is not a git repository. Tests were NOT run."
cwd_common="$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || exit 0
[ "$cwd_common" = "$project_common" ] || exit 0

# Changed files (tracked changes and new files), NUL-separated, paths relative to the root.
# Written to a temp file so we can check that git really worked.
list="$(mktemp)" || die "cannot create a temp file. Tests were NOT run."
trap 'rm -f "$list"' EXIT
git -C "$root" diff --name-only -z HEAD >"$list" 2>/dev/null \
  || die "git diff failed in $root (no commit yet?). Tests were NOT run."
git -C "$root" ls-files --others --exclude-standard -z >>"$list" 2>/dev/null \
  || die "git ls-files failed in $root. Tests were NOT run."

# Collect unique service names from paths like services/<name>/...
declare -A services=()
while IFS= read -r -d '' path; do
  case "$path" in
    services/*/*)
      name="${path#services/}"
      name="${name%%/*}"
      # Only plain folder names. Blocks odd names before we use them in a path.
      [[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] && [ "$name" != "." ] && [ "$name" != ".." ] && services["$name"]=1
      ;;
  esac
done <"$list"

# Time left for all services together. Each service gets an equal share of what is left.
budget="${FAST_TESTS_BUDGET:-270}"
[[ "$budget" =~ ^[0-9]+$ ]] || budget=270
deadline=$((SECONDS + budget))
left=${#services[@]}

failed=0
for name in "${!services[@]}"; do
  dir="$root/services/$name"
  if [ ! -x "$dir/mvnw" ]; then
    left=$((left - 1))
    continue
  fi

  remaining=$((deadline - SECONDS))
  [ "$remaining" -ge 1 ] || remaining=1
  limit=$((remaining / left))
  [ "$limit" -ge 1 ] || limit=1
  left=$((left - 1))

  # timeout signals its whole process group, so Maven and the JVM stop too.
  output="$(cd "$dir" && timeout --kill-after=2 "$limit" ./mvnw -B test 2>&1)"
  status=$?
  if [ "$status" -eq 124 ] || [ "$status" -eq 137 ]; then
    {
      echo "tests timed out in services/$name (limit ${limit}s). Run them by hand or raise the limit."
      printf '%s\n' "$output" | tail -n 20
    } >&2
    failed=1
  elif [ "$status" -ne 0 ]; then
    {
      echo "Fast tests failed in services/$name. Fix them before stopping."
      printf '%s\n' "$output" | tail -n 60
    } >&2
    failed=1
  fi
done

[ "$failed" -eq 0 ] || exit 2
exit 0
