#!/usr/bin/env bash
# Path filters for the CI workflow. Reads the changed file names (one per line) on stdin and prints
# one line per area: "<area>=true" or "<area>=false". The workflow appends this output to $GITHUB_OUTPUT.
# RUN_ALL=true turns every area on (a new branch, or a base commit we cannot find).
#
# Areas:
#   discovery  services/discovery/** and the workflow file itself
#   claude     .claude/** (hooks, agents, settings, tests) and the workflow file itself
# To add a service: add its folder to the matching rule below, add its job to ci.yml, and add a case to
# .github/scripts/test-changed-paths.sh (see .claude/skills/ci/SKILL.md).
set -u

workflow='^\.github/workflows/ci\.yml$'

discovery=false
claude=false
if [ "${RUN_ALL:-false}" = "true" ]; then
  discovery=true
  claude=true
fi

while IFS= read -r path || [ -n "$path" ]; do
  [ -n "$path" ] || continue
  if [[ "$path" =~ ^services/discovery/ ]] || [[ "$path" =~ $workflow ]]; then
    discovery=true
  fi
  if [[ "$path" =~ ^\.claude/ ]] || [[ "$path" =~ $workflow ]]; then
    claude=true
  fi
done

echo "discovery=$discovery"
echo "claude=$claude"
