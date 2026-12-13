# CodeVault Microservices

CodeVault is a place to save, share and search code snippets. This repository rebuilds the [CodeVault monolith](https://github.com/ELHAIDYousef/codevault) as six services behind an API gateway, with Kafka events and Keycloak for identity. The rebuild keeps every current feature and adds notifications, trending and moderation.

**Status:** Phase 0 (foundations). Phases are listed in [docs/SPEC.md](docs/SPEC.md#build-phases).

## Quick start

You need Java 21 and Docker.

1. Create your local settings. Never commit `.env`.

   ```bash
   cp .env.example .env
   # then put your own values in .env
   ```

2. Start the infrastructure: PostgreSQL (six databases), Redis, Kafka (KRaft, single node) and Keycloak (dev mode, stored in PostgreSQL). The first start takes a few minutes. Run it from the repo root: the `.env` file is there, not in `infra/`.

   ```bash
   docker compose --env-file .env -f infra/docker-compose.yml up -d
   ```

   Every port is published on `127.0.0.1` only. If a port is busy on your machine (for example a system PostgreSQL on 5432), set its `*_HOST_PORT` variable in `.env`, such as `POSTGRES_HOST_PORT=5433`. Then connect to that port from the host.

   | Service | From your machine (defaults) | From another container |
   | --- | --- | --- |
   | PostgreSQL | `127.0.0.1:5432` (`POSTGRES_HOST_PORT`) | `postgres:5432` |
   | Redis | `127.0.0.1:6379` (`REDIS_HOST_PORT`) | `redis:6379` |
   | Kafka | `localhost:9092` (`KAFKA_HOST_PORT`) | `kafka:29092` |
   | Keycloak | `http://127.0.0.1:8180` (`KEYCLOAK_HOST_PORT`), user `admin`, password `KEYCLOAK_ADMIN_PASSWORD` from `.env` | `keycloak:8080` |

   To check that everything works: `bash infra/postgres/test-postgres.sh` and `bash infra/test-infra.sh`.

3. Run the fast tests of one service. Today there is one service: `discovery` (Eureka).

   ```bash
   cd services/<name> && ./mvnw -B test
   ```

4. Run the full build, with the `*IT` integration tests.

   ```bash
   cd services/<name> && ./mvnw -B verify
   ```

The React frontend comes in Phase 1 and later.

## Repository layout

Each service is an independent Maven project with its own `pom.xml` and `./mvnw`. Folders appear as the phases are built. Today the repository holds `docs/`, `infra/`, `services/discovery/` and `CLAUDE.md`.

```text
codevault-ms/
├── services/               one folder per service (gateway, discovery, user-service, ...)
├── frontend/               React app (Phase 1 and later)
├── infra/                  Compose file, Keycloak realm and theme, Postgres init script
├── docs/
│   ├── SPEC.md             the full spec
│   ├── adr/                architecture decision records
│   └── specs/              one spec per phase
├── README.md
└── .github/workflows/      CI
```

## Architecture decisions

Each decision that shapes the code has a short record: context, decision, consequences. Start from the [template](docs/adr/template.md) for a new one.

| ADR | Title | Status |
| --- | --- | --- |
| 0001 | [Keycloak instead of a custom auth service](docs/adr/0001-keycloak-instead-of-a-custom-auth-service.md) | Accepted |
| 0002 | [REST between frontend and services; GraphQL BFF deferred](docs/adr/0002-rest-between-frontend-and-services-graphql-bff-deferred.md) | Accepted |
| 0003 | [Eureka for service discovery](docs/adr/0003-eureka-for-service-discovery.md) | Accepted |
| 0004 | [Elasticsearch for search](docs/adr/0004-elasticsearch-for-search.md) | Accepted |
| 0005 | [Outbox through Spring Modulith's event publication registry](docs/adr/0005-outbox-through-spring-modulith-event-publication-registry.md) | Accepted |
| 0006 | [Collections owned by snippet-service](docs/adr/0006-collections-owned-by-snippet-service.md) | Accepted |
| 0007 | [Spring Boot 4.1 as the baseline](docs/adr/0007-spring-boot-4-1-as-the-baseline.md) | Accepted |

## More

- [docs/SPEC.md](docs/SPEC.md): goals, architecture, events, security, testing and build phases.
- [CLAUDE.md](CLAUDE.md): stack, commands and project rules for Claude Code.
