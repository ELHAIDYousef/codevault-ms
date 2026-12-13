# CodeVault Microservices — Architecture Spec

**Author:** Yousef ELHAID · **Status:** Draft · **Updated:** 2026-12-12

## Overview

CodeVault moves from one Spring Boot monolith to six services behind an API gateway, with Kafka events and Keycloak for identity. The rebuild keeps every current feature, adds notifications, trending and moderation, and is built by one developer.

### Goals

- Keep every current feature: snippets, tags, sharing, search, stars, saves, comments, collections, profiles, admin.
- Add three features: notifications, trending, moderation.
- Use standard patterns: database per service, outbox, idempotent consumers, gateway, tracing.

**Non-goals for v1:** Kubernetes, GraphQL, email delivery, snippet versioning, secret detection.

| Constraint | Value |
| --- | --- |
| Runtime | Java 21, Spring Boot 4.1 with its matching Spring Cloud release train |
| Frontend | React 18, TypeScript, Tailwind CSS, TanStack Query (kept from the monolith) |
| Machine | ThinkPad T490s, 16 GB RAM, Ubuntu 26.04 |
| Team | One developer |
| Starting point | [codevault](https://github.com/ELHAIDYousef/codevault) monolith: Spring Boot 3.5, 99 Java files, 9 tests |

## Decisions

Twelve decisions are settled; each one that shapes the code has an ADR in the ADRs section.

| # | Topic | Decision | Reason |
| --- | --- | --- | --- |
| 1 | Runtime | Spring Boot 4.1 | 3.5 open-source support ended on 30 June 2026 ([source](https://endoflife.ai/article-spring-june-30-eol-wave)); 4.0 support ends 31 December 2026, 4.1 runs to 31 July 2027 ([source](https://blog.codercops.com/blog/spring-boot-3-5-end-of-life-upgrade-to-4-1-2026)) |
| 2 | Identity | Keycloak, with its hosted login page themed for CodeVault | GitHub and Google login, PKCE and roles come built in; a custom React login form would need the password grant, which current OAuth guidance forbids |
| 3 | Share links | New UNLISTED visibility: readable by link, hidden from feed and search | Sharing no longer forces a snippet to become public |
| 4 | Deactivated users | Their snippets leave the feed and search; their comments stay, shown as "[deactivated user]" | Discussions stay readable |
| 5 | Deleting comments | Author, admin, and the owner of the snippet | Owners can clean up their own threads |
| 6 | Notifications | In-app list and unread badge, refreshed every 30 to 60 seconds; live updates (SSE) in Phase 6; no email | Simplest working version first |
| 7 | Feed tabs | Recent, Top (all-time stars), Trending (stars in the last 7 days) | Three ways to discover snippets |
| 8 | Discovery | Eureka | Learning goal; removed if the system moves to Kubernetes |
| 9 | API style | REST; a GraphQL BFF is deferred to Phase 7 | Pages need 2 to 3 services; REST keeps HTTP caching, Swagger and simple rate limits |
| 10 | Search | Elasticsearch, fed by snippet events | Code-aware search (camelCase split), typo tolerance, facets and highlighting; costs about 1.5 to 2 GB of RAM |
| 11 | Events | Kafka, published through an outbox (Spring Modulith event publication registry) | An event is never lost or sent for a change that rolled back |
| 12 | Collections | Owned by snippet-service | A collection page shows snippet details; no call between services per view |

## Architecture

The React app talks only to the gateway; six services each own their data and tell each other about changes through Kafka. Services are split by business capability, not by table: stars, saves and comments behave alike, so they live together in engagement-service.

```mermaid
flowchart TB
    FE["React app"] -->|"REST + access token"| GW["API gateway"]
    FE -.->|"login, PKCE"| KC["Keycloak"]
    GW -.->|"finds services"| EU["Eureka"]
    GW -.->|"rate limits"| RD[("Redis")]

    GW --> US["user-service<br/>users_db"]
    GW --> SS["snippet-service<br/>snippets_db"]
    GW --> EG["engagement-service<br/>engagement_db"]
    GW --> SR["search-service<br/>Elasticsearch"]
    GW --> NS["notification-service<br/>notifications_db"]
    GW --> AU["audit-service<br/>audit_db"]

    US -->|"publish"| K{{"Kafka"}}
    SS <-->|"publish + consume"| K
    EG <-->|"publish + consume"| K
    SR <-.-|"consume"| K
    NS <-.-|"consume"| K
    AU <-.-|"consume"| K
```

Each box shows a service and the store it owns; Kafka carries events between services.

Services verify tokens with Keycloak's public keys; the gateway also uses Redis for rate limits, and every service owns its data: a PostgreSQL database each, Elasticsearch for search.

| Service | Owns | From the monolith | Publishes | Consumes |
| --- | --- | --- | --- | --- |
| user-service | Profiles, avatar URL, websites, active flag | user, admin user management | UserRegistered, UserUpdated, UserDeactivated, UserReactivated | — |
| snippet-service | Snippets, tags, collections, share tokens, view and star/comment counters | snippet, tag, collection | SnippetCreated, SnippetUpdated, SnippetVisibilityChanged, SnippetDeleted | StarAdded/Removed, CommentAdded/Deleted, ContentHidden, User events |
| engagement-service | Stars, saves, comments, replies, mentions, reports | star, save, comment | StarAdded/Removed, CommentAdded/Deleted, ReplyAdded, UserMentioned, ReportCreated/Resolved, ContentHidden | Snippet events (local copy), User events |
| search-service | Elasticsearch index, a read-only copy | search | — | Snippet events, counter changes, UserDeactivated |
| notification-service | Notifications and read state | new | — | CommentAdded, ReplyAdded, UserMentioned, StarAdded, ReportResolved, User events |
| audit-service | Append-only audit log | audit, AuditLogService | — | Admin and moderation events |

Infrastructure: Spring Cloud Gateway, Eureka, Keycloak, Kafka (single node, no ZooKeeper), PostgreSQL (one container, one database per service), Elasticsearch (search index), Redis.

## Features by service

Every monolith feature has one owning service; the three new ones are marked (new).

### Identity (Keycloak) and user-service

| Feature | How it works |
| --- | --- |
| Register and log in with email and password | Keycloak hosted login page with a CodeVault theme; Authorization Code flow with PKCE |
| Log in with GitHub or Google | Keycloak identity brokering; accounts linked by verified email |
| Refresh and logout | Frontend OIDC library (keycloak-js or oidc-client-ts) refreshes tokens silently |
| Profile: bio, avatar URL, websites, location | user-service; profile created on the first call to /api/users/me and announced with UserRegistered |
| Public profile with stats | Frontend calls user-service (profile) and snippet-service (stats, public snippets) in parallel |
| Admin: list, deactivate, reactivate users | user-service sets active=false and disables the account through the Keycloak Admin API, then publishes UserDeactivated |

### snippet-service

| Feature | How it works |
| --- | --- |
| Create, edit, delete snippets | Title, description, code, language, tags; owner only |
| Visibility | PRIVATE, UNLISTED (readable by link only), PUBLIC |
| Share link | Random share token; owner can revoke and regenerate it |
| My snippets with filters | Language and visibility filters, paginated |
| Feed: Recent and Top | Recent by creation date; Top by all-time star count; PUBLIC only |
| View count | Counted once per viewer per hour (Redis key with a 1-hour expiry) |
| Collections with share link | Only PUBLIC snippets or the owner's own snippets can be added; a collection shows only snippets the viewer may see |
| Star and comment counters | Updated from engagement events with one atomic SQL update |
| Batch fetch | GET /api/snippets?ids=... returns summaries, skipping private and deleted ones |

### engagement-service

| Feature | How it works |
| --- | --- |
| Star a snippet or a comment | One star per user and target; publishes StarAdded or StarRemoved |
| Visibility check | Local copy of (snippetId, ownerId, visibility, deleted), kept current by snippet events |
| Save as private bookmark | Stores IDs; Saved and Starred pages load snippet details through the batch fetch |
| Viewer state | GET /api/engagement/state?snippetIds=... returns starred and saved flags for a whole feed page |
| Comments | Plain text or code suggestion; one level of replies; optional @mention of one user |
| Delete a comment | Author, admin, or snippet owner |
| Reports (new) | Report a snippet or comment with a reason; one report per user per target; admin queue; a decision publishes ReportResolved and, when content is removed, ContentHidden |
| Trending (new) | Stars from the last 7 days counted per snippet, top 50, cached in Redis for 5 to 10 minutes |

### search-service

| Feature | How it works |
| --- | --- |
| Keyword search | Elasticsearch multi_match over title (boost 3), description (boost 2) and code; fuzziness AUTO, so "javscript" still finds JavaScript |
| Code-aware matching | A custom analyzer with word_delimiter_graph splits camelCase and snake_case: searching "owner" finds findByIdAndOwnerEmail |
| Language and tag filters | Language as a term filter; tags with AND matching, one term filter per tag (a single terms filter would mean OR) |
| Facet counts | Aggregations give counts per language and per tag for the search sidebar |
| Highlighting | Matched words returned highlighted in title, description and code |
| Visibility | PUBLIC snippets, plus the current user's own snippets; the filter is built on the server from the token's user ID, never from client input |
| Index updates | One document per snippet, written from snippet events with the snippet's version as external version, so repeated or older events change nothing |
| Rebuild | Replay the compacted snippet-events topic into a new index, then switch the snippets alias to it; no downtime |
| Later (Phase 6) | Autocomplete on titles and tags; related snippets with more_like_this |

### notification-service (new)

| Feature | How it works |
| --- | --- |
| Triggers | Comment on your snippet, reply to your comment, @mention, star on your snippet, outcome of your report |
| Rules | Never notify the actor about their own action; stars grouped per snippet within an hour ("Karim and 3 others starred..."); no notifications to deactivated users |
| Delivery | GET /api/notifications and an unread count, polled every 30 to 60 seconds; mark as read; live SSE in Phase 6 |

### audit-service

| Feature | How it works |
| --- | --- |
| Audit log | Consumes UserDeactivated, UserReactivated, ContentHidden, ReportResolved and admin comment deletions; append-only |
| Audit Logs page | Filters by actor, action and date range, as in the monolith |

## Events

Services share changes through three Kafka topics, each event in one standard envelope, published through an outbox and processed by idempotent consumers.

```json
{
  "eventId": "8f3c2a1e-...",
  "type": "StarAdded",
  "version": 1,
  "occurredAt": "2026-12-12T00:07:00Z",
  "actorId": "kc-7a1e...",
  "payload": { "snippetId": 42, "snippetOwnerId": "kc-91bd...", "userId": "kc-7a1e..." }
}
```

| Topic | Message key | Producer | Event types | Consumers |
| --- | --- | --- | --- | --- |
| user-events | userId | user-service | UserRegistered, UserUpdated, UserDeactivated, UserReactivated | snippet, engagement, search, notification, audit |
| snippet-events | snippetId | snippet-service | SnippetCreated, SnippetUpdated, SnippetVisibilityChanged, SnippetDeleted | engagement, search |
| engagement-events | snippetId | engagement-service | StarAdded, StarRemoved, CommentAdded, CommentDeleted, ReplyAdded, UserMentioned, ReportCreated, ReportResolved, ContentHidden | snippet, search, notification, audit |

| Event | Payload |
| --- | --- |
| SnippetCreated, SnippetUpdated, SnippetVisibilityChanged | Full snapshot: snippetId, snippetVersion, ownerId, ownerUsername, title, description, code, language, tags, visibility, hidden, starCount, commentCount, createdAt, updatedAt |
| SnippetDeleted | snippetId, ownerId; followed by a tombstone so compaction removes the key |
| StarAdded, StarRemoved | snippetId, snippetOwnerId, userId |
| CommentAdded, ReplyAdded | commentId, snippetId, snippetOwnerId, authorId, parentCommentId, parentAuthorId |
| UserMentioned | commentId, snippetId, mentionedUserId, authorId |
| UserUpdated | userId, username, displayName, avatarUrl |
| UserDeactivated, UserReactivated | userId, actorId |
| ReportCreated, ReportResolved | reportId, targetType, targetId, reporterId, decision |
| ContentHidden | targetType (SNIPPET or COMMENT), targetId, reason |

### Event rules

- **Outbox:** the event row is written in the same database transaction as the change and sent to Kafka after commit.
- **Idempotent consumers:** each consumer stores processed eventIds in a processed_events table and skips duplicates, because Kafka delivers at least once; search-service instead writes each snippet as one Elasticsearch document versioned by snippetVersion, so repeated or older events change nothing.
- **Ordering:** the message key keeps all events of one snippet or one user in order.
- **Events carry what consumers need:** CommentAdded includes snippetOwnerId, so notification-service never calls another service.
- **Failures:** after retries, an event goes to a dead-letter topic named `<topic>.DLT` and raises an alert.
- **Rebuilds:** snippet-events uses log compaction; because every snippet event carries the full snapshot, search can rebuild its index from the topic.
- **Versioning:** new fields are added without breaking consumers; a breaking change gets a new version, and both versions are read during the switch.

## Key flows

Each user action makes one write in one service; other services react to its event on their own schedule.

### Star a snippet

One write in engagement-service, then three independent reactions; if notification-service is down, starring still works and the notification arrives when it is back.

```mermaid
sequenceDiagram
    actor U as User
    participant GW as Gateway
    participant EG as engagement-service
    participant K as Kafka
    participant SS as snippet-service
    participant SR as search-service
    participant NS as notification-service

    U->>GW: Star snippet 42
    GW->>EG: Forward request with token
    EG->>EG: Save star and StarAdded outbox row in one transaction
    EG-->>U: 201 Created
    EG->>K: Publish StarAdded after commit
    par Counter
        K->>SS: StarAdded, starCount + 1
    and Index
        K->>SR: StarAdded, update starCount in the index
    and Notification
        K->>NS: StarAdded, notify the snippet owner
    end
```

Each reaction runs on its own; a slow or stopped consumer delays only its own reaction.

### Comment with a mention

1. The user posts a comment through the gateway to engagement-service.
2. engagement-service checks the snippet is visible in its local copy, saves the comment, and writes CommentAdded and UserMentioned to the outbox.
3. snippet-service adds 1 to commentCount.
4. notification-service creates two notifications: one for the snippet owner, one for the mentioned user; it skips anyone who is the comment's author.
5. The frontend shows the new unread count on its next poll, within 60 seconds.

### Admin deactivates a user

user-service sets active=false, disables the account in Keycloak, and publishes UserDeactivated. Each consumer then reacts:

| Consumer | Reaction |
| --- | --- |
| snippet-service | Hides the user's snippets from the feed and from other users |
| search-service | Removes the user's snippets from the index |
| engagement-service | Shows the user's comments as "[deactivated user]" |
| notification-service | Stops creating notifications for the user |
| audit-service | Records DEACTIVATE_USER with the admin as actor |

The user cannot refresh tokens from that moment; an access token already issued stays valid until it expires, at most 5 minutes.

### View an unlisted share link

1. A visitor opens /s/{shareToken}; the gateway routes it to snippet-service without requiring a login.
2. snippet-service returns the snippet only if the token matches and the snippet is UNLISTED or PUBLIC and not hidden.
3. The view counts once per visitor per hour.
4. An UNLISTED snippet never appears in the feed, search, or another user's collection.

### Search indexing and rebuild

1. search-service consumes every snippet event and writes the snapshot as one Elasticsearch document, keyed by snippetId and versioned by snippetVersion.
2. SnippetDeleted removes the document; SnippetVisibilityChanged and UserDeactivated update what each user can find.
3. To rebuild, search-service replays snippet-events from the start into a new index, then switches the snippets alias to it; searches keep working during the rebuild.

## Security

Keycloak issues every token, every service checks tokens itself, and the gateway is the first line of defence, not the only one.

| Area | Rule |
| --- | --- |
| Login | Authorization Code with PKCE in the browser; no tokens in URLs |
| Tokens | Signed by Keycloak with RS256; services verify them with Keycloak's public keys (JWKS); access tokens live 5 minutes |
| Services | Each is an OAuth2 resource server; checks the ADMIN role and resource ownership in its own code |
| Gateway | Removes any identity header a client sends (`X-User-*`); CORS allows only the frontend origin; Redis rate limits per user on creating snippets, comments, stars and reports |
| Search | The visibility filter is built by search-service from the token's user ID, never from client input; Elasticsearch runs with security on outside the laptop and is never exposed publicly |
| Login abuse | Keycloak brute-force detection on the login page |
| Internal endpoints | Under /internal, never routed by the gateway |
| Secrets | Environment variables only; .env gitignored; GitHub Actions secrets in CI |

### Secure-coding baseline

| Attack | Prevention |
| --- | --- |
| SQL injection | JPA derived queries or named parameters; no SQL built from strings; sort columns from an allow-list |
| XSS | Code and comments rendered as text; syntax highlighter output escaped; no dangerouslySetInnerHTML |
| CSRF | Not applicable: APIs read the token from the Authorization header and use no auth cookies |
| Broken access control | Ownership checked on every read, update and delete; deny by default |
| Mass assignment | Request bodies bind to DTOs, never entities |
| Bad input | Bean Validation on every request DTO; invalid input is rejected |
| Information leaks | Generic error bodies with error codes; no stack traces; no tokens or full URLs in logs |

### Collections access fix

The monolith let any user add any snippet ID to their own collection and returned every snippet's code through the collection's public link, so private snippets could leak (broken access control, OWASP A01). snippet-service fixes it: only PUBLIC snippets or the owner's own snippets can be added, and a collection page re-checks each snippet's visibility for the viewer. Tests: addingOthersPrivateSnippetIsRejected, sharedCollectionHidesSnippetMadePrivateLater.

### Abuse cases

- Spam snippets or comments: rate limits plus reports and the admin queue.
- Guessing share links: share tokens are random and long; snippet IDs are never enough to read a non-public snippet.
- Inflated view counts: one view per viewer per hour.
- Script in a snippet or comment: always shown as text.

### Checks in CI

SAST (Semgrep), dependency scanning (Dependabot or Trivy), secret scanning (gitleaks) and image scanning (Trivy) run on every pull request; Critical and High findings block the merge unless waived with a reason, an owner and an expiry date.

## Data and storage

Each service owns one PostgreSQL database that no other service reads; data another service needs travels in events and is stored there as a local copy.

| Service | Store | Main tables or indexes | Local copies |
| --- | --- | --- | --- |
| user-service | PostgreSQL users_db | profiles, profile_websites | — |
| snippet-service | PostgreSQL snippets_db | snippets, tags, snippet_tags, collections, collection_snippets, outbox | author username and avatar |
| engagement-service | PostgreSQL engagement_db | stars, saves, comments, reports, outbox | snippet visibility, author username and avatar |
| search-service | Elasticsearch | snippets alias pointing to snippets_vN, one document per snippet, code-aware analyzer | everything it indexes |
| notification-service | PostgreSQL notifications_db | notifications | usernames for display |
| audit-service | PostgreSQL audit_db | audit_log | — |

### Data rules

- **Users are identified by Keycloak's user ID** (the token's sub claim, a UUID) in every service.
- **Flyway** owns every PostgreSQL schema; Hibernate only validates. The Elasticsearch index mapping lives in search-service's code and is applied when a new index is created.
- **Time** is stored and sent as Instant in UTC.
- **IDs:** internal numeric IDs stay inside a service; public links use random share tokens.
- **Idempotency:** PostgreSQL consumers keep a processed_events table; search-service relies on document IDs and external versions.

### Redis

| Use | Key pattern | Expiry |
| --- | --- | --- |
| Gateway rate limits | per user and route | per window |
| View de-duplication | view:{snippetId}:{viewer} | 1 hour |
| Trending cache | trending:7d | 5 to 10 minutes |

## Infrastructure and local development

Everything runs on the laptop with one Docker Compose file; one monorepo holds all services, the frontend, infrastructure and docs.

```text
codevault-ms/
├── services/
│   ├── gateway/
│   ├── discovery/              (Eureka)
│   ├── user-service/
│   ├── snippet-service/
│   ├── engagement-service/
│   ├── search-service/
│   ├── notification-service/
│   └── audit-service/
├── frontend/
├── infra/
│   ├── docker-compose.yml
│   ├── keycloak/               (realm export, login theme)
│   └── postgres/init.sql       (one database per service)
├── docs/
│   ├── adr/
│   └── specs/
├── README.md
└── .github/workflows/
```

| Component | Port | Approx. RAM |
| --- | --- | --- |
| gateway | 8080 | 0.3 GB |
| discovery (Eureka) | 8761 | 0.25 GB |
| user, snippet, engagement, search, notification, audit | 8081 to 8086 | 0.3 GB each, capped with -Xmx256m |
| Keycloak (dev mode) | 8180 | 0.5 to 1 GB |
| Kafka (single node, KRaft) | 9092 | 0.6 to 1 GB |
| Elasticsearch (single node, 1 GB heap) | 9200 | 1.5 to 2 GB |
| PostgreSQL (one container) | 5432 | 0.3 GB |
| Redis | 6379 | 0.05 GB |

RAM figures are rough estimates; the full stack should stay near 7 to 8 GB, leaving room for the IDE and a browser. Elasticsearch joins the Compose file in Phase 4, so earlier phases run lighter. Config Server and Kubernetes are left out of v1.

**Observability (Phase 6):** OpenTelemetry tracing carries one traceId through the gateway, every service and Kafka headers; the existing MDC logging adds it to each log line; Prometheus and Grafana show metrics.

**CI:** one GitHub Actions workflow with a job per service, triggered by path filters; each job runs ./mvnw -B verify with Testcontainers and builds the image; a frontend job runs tests and the build; the security jobs from the Security section run on every pull request; main requires all checks to pass.

## Testing

Each service is tested on its own, and the contracts between services are tested separately, because most microservice bugs appear between services.

| Level | Tools | Checks | Runs in |
| --- | --- | --- | --- |
| Unit | JUnit 5, Mockito, AssertJ, fixed Clock | Business rules: visibility, grouping of star notifications, trending window | Locally and in CI |
| Slice | @WebMvcTest, @DataJpaTest, MockMvc | Controllers (status codes, validation), repositories (queries) | Locally and in CI |
| Security | MockMvc with test JWTs | User B cannot edit A's snippet; private snippets cannot enter another user's collection; admin-only endpoints | Locally and in CI |
| Integration | @SpringBootTest, Testcontainers (PostgreSQL, Kafka, Elasticsearch) | Flyway migrations, outbox publishing, search analyzers and queries, a full request through one service | CI (`*IT` classes) |
| Consumer | Testcontainers Kafka | An event processed twice changes data once; a bad event lands in the DLT | CI |
| Contract | JSON Schema for event payloads; contract tests for batch REST endpoints | Producer and consumers agree on every event and internal API | CI |
| End-to-end smoke | Playwright | Log in, create a snippet, star it, see the notification | CI, from Phase 6 |

Fast tests run locally on every change to a service; CI runs ./mvnw -B verify for every changed service.

## Build phases

Services are built one at a time; each phase ends with working, tested software and starts with its own spec and plan.

| Phase | Scope | Done when |
| --- | --- | --- |
| 0. Foundations | Monorepo, CI skeleton, Compose with PostgreSQL, Kafka, Redis and Keycloak, ADR-0001 and ADR-0002 | docker compose up starts the infrastructure; CI is green on an empty service |
| 1. Identity and users | Gateway, Eureka, Keycloak realm with GitHub and Google, user-service with profiles and admin deactivation | The React app logs in through Keycloak; /api/users/me returns the profile; a deactivated user cannot refresh |
| 2. Snippets | snippet-service: snippets, tags, the three visibilities, share tokens, collections with the access fix, Recent and Top feeds, views, batch fetch | Same behaviour as the monolith for these features; Flyway migrations; collection access tests pass |
| 3. Engagement and events | engagement-service: stars, saves, comments, replies, mentions, viewer state; Kafka, outbox, counters, local snippet copy | A star updates the counter within seconds; a duplicate event changes data once |
| 4. Search | search-service with Elasticsearch: code-aware analyzer, typo tolerance, filters, facets, highlighting, visibility rules, rebuild into a new index | Searching "owner" finds findByIdAndOwnerEmail; results respect visibility; a rebuild switches indexes with no downtime |
| 5. Notifications, audit, moderation | notification-service with polling, audit-service, reports and the admin queue, the deactivation flow | All five notification triggers work; the Audit Logs page shows admin actions; hidden content disappears everywhere |
| 6. Trending, live updates, operations | Trending tab, search autocomplete and related snippets, SSE notifications, tracing, Prometheus and Grafana, ZAP baseline, security gates in CI | One traceId follows a request across services and Kafka; Critical and High findings block merges |
| 7. Optional | GraphQL BFF in front of the REST services | The snippet page loads with one query |

## ADRs

Each decision that shapes the code gets one short record in docs/adr/: context, decision, consequences. Three are written in full here; the rest follow the same format during Phase 0.

| ADR | Title | Status |
| --- | --- | --- |
| 0001 | Keycloak instead of a custom auth service | Accepted |
| 0002 | REST between frontend and services; GraphQL BFF deferred | Accepted |
| 0003 | Eureka for service discovery | Accepted |
| 0004 | Elasticsearch for search | Accepted |
| 0005 | Outbox through Spring Modulith's event publication registry | Accepted |
| 0006 | Collections owned by snippet-service | Accepted |
| 0007 | Spring Boot 4.1 as the baseline | Accepted |

### ADR-0001: Keycloak instead of a custom auth service

**Context.** The monolith signs its own JWTs with one shared HS256 secret and returns OAuth tokens in the redirect URL. Split into services, every service would need that secret, so any of them could create valid tokens. The password grant needed by a custom React login form is forbidden by current OAuth guidance.

**Decision.** Keycloak handles registration, login, GitHub and Google login, roles and token signing with RS256. The React app uses the Authorization Code flow with PKCE on Keycloak's hosted login page, themed for CodeVault. Every service is an OAuth2 resource server; user-service stores profiles keyed by Keycloak's user ID.

**Consequences.** No token code to write or secure in the services, and tokens no longer appear in URLs. Keycloak adds 0.5 to 1 GB of RAM and a realm to configure and export. Deactivation takes effect within the 5-minute access-token lifetime instead of instantly.

### ADR-0002: REST between frontend and services; GraphQL BFF deferred

**Context.** A page needs data from 2 to 3 services at most; TanStack Query already sends those calls in parallel. GraphQL would remove extra calls but adds a schema layer, query-cost limits, harder HTTP caching and new attack surface.

**Decision.** Services expose REST APIs documented with SpringDoc. Two endpoints remove the main N+1 problems: batch fetch of snippets by IDs, and viewer state (starred, saved) for a whole feed page. A GraphQL BFF in front of the REST services is optional in Phase 7.

**Consequences.** Simple gateway rate limiting, HTTP caching and Swagger stay available. The snippet page makes three parallel calls instead of one query. Adding GraphQL later changes no service.

### ADR-0004: Elasticsearch for search

**Context.** Users search code, where names like findByIdAndOwnerEmail hold several words. PostgreSQL full-text search treats such a name as one token, so a search for "owner" misses it, and it has no built-in typo tolerance. search-service is a read model built only from snippet events, so its engine can change without touching any other service.

**Decision.** search-service stores one Elasticsearch document per snippet behind a snippets alias. A custom analyzer splits camelCase and snake_case; queries use field boosts, fuzziness, filters, aggregations and highlighting. Rebuilds replay the compacted snippet-events topic into a new index, then move the alias.

**Consequences.** Code-aware search, typo tolerance, facet counts and highlighting come built in. Elasticsearch adds about 1.5 to 2 GB of RAM and one more system to configure and upgrade; it needs no backups because the index can be rebuilt from Kafka. If RAM becomes a problem, PostgreSQL full-text search can replace it inside search-service alone.

## Open questions

These are settled during Phase 0, before the first service is built.

- [ ] Migrate the monolith's users and snippets, or start fresh with seed data?
- [ ] Username: take Keycloak's username, or let users choose one in CodeVault on first login?
- [ ] Avatar: keep a URL, or add uploads to object storage (MinIO or S3)?
- [ ] Hosting after local: one VM running Docker Compose, and which size?
- [ ] Rate limits: how many snippets, comments, stars and reports per user per minute?
- [ ] Notification retention: delete read notifications after how many days?
- [ ] Error format: return error codes so the EN/FR frontend translates messages?

## Sources

- [CodeVault monolith repository](https://github.com/ELHAIDYousef/codevault)
- [Spring support end dates, 30 June 2026](https://endoflife.ai/article-spring-june-30-eol-wave)
- [Spring Boot 4.0 and 4.1 support windows](https://blog.codercops.com/blog/spring-boot-3-5-end-of-life-upgrade-to-4-1-2026)
- [Spring Data Elasticsearch version compatibility](https://docs.spring.io/spring-data/elasticsearch/reference/elasticsearch/versions.html)
- [Elastic adds the AGPL license option](https://www.businesswire.com/news/home/20240829537786/en)
