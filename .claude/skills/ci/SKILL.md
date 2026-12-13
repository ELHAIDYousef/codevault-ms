---
name: ci
description: How CodeVault's GitHub Actions CI works and how to change it. Add a service job, path filters, what runs, the pinning rule. Use when editing .github/workflows/ci.yml, adding a service, or updating an action or gitleaks.
---

# CI for CodeVault

One workflow: `.github/workflows/ci.yml`. One job per area. Path filters decide which jobs run.
Helper scripts and their tests live in `.github/scripts/`.

## What runs

| Job | Runs when | What it does |
| --- | --- | --- |
| `changes` | always | Tests the filter scripts and the workflow rules, then finds the changed areas. |
| `discovery` | `services/discovery/**` or `ci.yml` changed | `./mvnw -B -ntp verify` (fast tests and `*IT`), then `bash test-image.sh` (builds the jar and the image, checks non-root, heap cap, port 8761). |
| `claude-tests` | `.claude/**` or `ci.yml` changed | Runs every `.claude/tests/test-*.sh` (hooks, reviewer agent, settings, this skill). |
| `gitleaks` | every pull request and every push | Installs the pinned gitleaks CLI, scans the git history, then plants a fake key outside the repo to prove the scanner works. |

## Path filters

`.github/scripts/changed-paths.sh` reads the changed file names and prints `<area>=true` or `<area>=false`.
The `changes` job writes that to its outputs. A job uses `needs: changes` and an `if:` on its output.
A new branch, or a base commit that cannot be found, turns every area on. A change to `ci.yml` itself does too.
Skipped jobs count as passed for required checks.

## Add a service job

Do these in order. Write the failing test first.

1. Add a case for the new area to `.github/scripts/test-changed-paths.sh`. Run it: it fails.
2. Add the area to `.github/scripts/changed-paths.sh` (a rule for `services/<name>/`). The test passes.
3. Add `<name>` to the `outputs:` of the `changes` job.
4. Copy the `discovery` job and change the name, the `if:`, and `working-directory`. Keep `needs: changes`, `timeout-minutes`, and `persist-credentials: false` on checkout.
5. Keep `./mvnw -B -ntp verify` as the build step. Add `bash test-image.sh` only if the service has a Dockerfile.
6. Add the job name to the job list in `.github/scripts/test-ci-workflow.sh`, and describe the job in the table above.
7. Run the checks below.

## Rules

- **Read-only token.** `permissions:` at the top is `contents: read`. No job asks for more.
- **Pin every action by full commit SHA**, 40 hex characters, with the version in a comment: `uses: owner/repo@<40 hex> # v1.2.3`. Never a tag or a branch alone.
- **No `${{ }}` inside a `run:` script.** That is script injection. Put the value in `env:` and read `"$VAR"` in the script.
- **Every job has `timeout-minutes`**, and every checkout sets `persist-credentials: false`.
- **No third-party action** unless the user approves it. Prefer a script in `.github/scripts/`.

To find the SHA of the newest release of an action:

```bash
gh api repos/<owner>/<repo>/releases/latest --jq .tag_name
gh api repos/<owner>/<repo>/commits/<tag> --jq .sha
```

Paste the SHA, then the tag in the comment. Show the version to the user.

## gitleaks

`.github/scripts/install-gitleaks.sh` downloads one fixed version and checks its SHA-256 before use.
To update: download the new Linux x64 tarball and the release's checksums file, check that they agree,
then change the version and the checksum in the script together. Never use "latest".
`.github/scripts/test-gitleaks.sh` plants a random fake key in a temp folder outside the repo. It is never committed.

## Check your change

```bash
bash .github/scripts/test-changed-paths.sh
bash .github/scripts/test-ci-workflow.sh
for t in .claude/tests/test-*.sh; do bash "$t"; done
docker run --rm -v "$PWD":/repo -w /repo rhysd/actionlint:1.7.12
```

Install gitleaks into a folder, put it on `PATH`, and run `bash .github/scripts/test-gitleaks.sh`.
actionlint must print nothing and exit 0.
