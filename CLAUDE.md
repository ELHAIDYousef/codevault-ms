# CodeVault Microservices

Rebuild of the CodeVault monolith as six services behind a gateway, with Kafka events and Keycloak.
Full spec: `docs/SPEC.md`. Decisions: `docs/adr/` (Phase 0, chunks 6a-8). Current plan: `PLAN.md` (local file, not committed).

## Stack
- Java 21, Spring Boot 4.1 with its matching Spring Cloud release train
- PostgreSQL (one database per service), Kafka (KRaft), Redis, Keycloak
- Elasticsearch (Phase 4)
- Frontend: React 18, TypeScript, Tailwind CSS, TanStack Query (Phase 1+)

## Commands
Services are independent Maven projects. Each has its own `pom.xml` and `./mvnw`.
- Infra up (repo root, `.env` is there): `docker compose --env-file .env -f infra/docker-compose.yml up -d` (PostgreSQL, Redis, Kafka, Keycloak)
- Infra checks (need a ready `.env`): `bash infra/postgres/test-postgres.sh`, `bash infra/test-infra.sh`
- Fast tests of one service: `cd services/<name> && ./mvnw -B test`
- Full build with `*IT` tests: `cd services/<name> && ./mvnw -B verify`
- Image of `discovery` (builds the jar and the image, checks them): `bash services/discovery/test-image.sh`
- Claude config tests: `for t in .claude/tests/test-*.sh; do bash "$t"; done`
- CI scripts tests: `bash .github/scripts/test-changed-paths.sh`, `bash .github/scripts/test-ci-workflow.sh`
- Frontend: not set up yet (Phase 1+)

## Layout
- `services/<name>/`: one folder per service. Package `com.codevault.<name>`. Today: `discovery` (Eureka, port 8761)
- `infra/`: Compose file (PostgreSQL, Redis, Kafka, Keycloak) and `postgres/init.sh`; Keycloak realm and theme (Phase 1)
- `frontend/`: React app (Phase 1+)
- `docs/`: `SPEC.md`, `adr/` (Phase 0), `specs/` (one spec per phase)
- `.github/workflows/ci.yml`: CI. Helper scripts and their tests: `.github/scripts/`. How to change it: the `ci` skill
- `.claude/`: hooks, reviewer agent, skills, and the tests of all of them in `.claude/tests/`

## Rules
- Never read `.env`. Edit `.env.example` only. Secrets live in environment variables.
- Test configs use dummy or Testcontainers credentials only, never real ones.
- Each service owns its database. No service reads another one's database.
- Flyway owns the schema. Hibernate only validates.
- Users are identified by the Keycloak `sub` (UUID). Time is `Instant` in UTC.
- Request bodies bind to DTOs with Bean Validation, never to entities.
- Check ownership on every read, update and delete. Deny by default.
- Validate Compose only with `docker compose --env-file .env -f infra/docker-compose.yml config --quiet`. Plain `docker compose config` prints the secrets from `.env`.
- Bind published ports to `127.0.0.1`, as `"127.0.0.1:${NAME_HOST_PORT:-default}:container"`. The host port can change in `.env` (the user's PostgreSQL port may be 5433). Pin image versions, never `:latest`.
- Pin GitHub Actions by full commit SHA, with the version in a comment.
- Ask before adding a dependency. Write the failing test first.
- One behavior per chunk. Stop and report after each chunk.
- Never run `git commit` or `git push`. Suggest a Conventional Commit message instead.
- Every Java class gets the author Javadoc from `~/.claude/CLAUDE.md`.
