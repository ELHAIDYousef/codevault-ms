#!/usr/bin/env bash
# Stop hook: run fast tests of every service that has changes.
# Input: Stop hook JSON on stdin. The project folder comes from "cwd", not CLAUDE_PROJECT_DIR.
# Exit 0: allow the stop. Exit 2: block the stop (test output goes to stderr for Claude).
set -u

input="$(cat)"

# Avoid an endless loop: if we already blocked once, let Claude stop.
if [ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false')" = "true" ]; then
  exit 0
fi

cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0

# Works for a normal checkout, a subfolder and a git worktree.
root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || exit 0

# Changed files (tracked changes and new files), NUL-separated, paths relative to the root.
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
done < <(
  git -C "$root" diff --name-only -z HEAD 2>/dev/null
  git -C "$root" ls-files --others --exclude-standard -z 2>/dev/null
)

failed=0
for name in "${!services[@]}"; do
  dir="$root/services/$name"
  [ -x "$dir/mvnw" ] || continue
  if ! output="$(cd "$dir" && ./mvnw -B test 2>&1)"; then
    {
      echo "Fast tests failed in services/$name. Fix them before stopping."
      printf '%s\n' "$output" | tail -n 60
    } >&2
    failed=1
  fi
done

[ "$failed" -eq 0 ] || exit 2
exit 0
