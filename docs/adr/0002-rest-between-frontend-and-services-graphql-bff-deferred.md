# ADR-0002: REST between frontend and services; GraphQL BFF deferred

**Status.** Accepted

## Context

A page needs data from 2 to 3 services at most; TanStack Query already sends those calls in parallel. GraphQL would remove extra calls but adds a schema layer, query-cost limits, harder HTTP caching and new attack surface.

## Decision

Services expose REST APIs documented with SpringDoc. Two endpoints remove the main N+1 problems: batch fetch of snippets by IDs, and viewer state (starred, saved) for a whole feed page. A GraphQL BFF in front of the REST services is optional in Phase 7.

## Consequences

Simple gateway rate limiting, HTTP caching and Swagger stay available. The snippet page makes three parallel calls instead of one query. Adding GraphQL later changes no service.
