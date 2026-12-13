# ADR-0004: Elasticsearch for search

**Status.** Accepted

## Context

Users search code, where names like findByIdAndOwnerEmail hold several words. PostgreSQL full-text search treats such a name as one token, so a search for "owner" misses it, and it has no built-in typo tolerance. search-service is a read model built only from snippet events, so its engine can change without touching any other service.

## Decision

search-service stores one Elasticsearch document per snippet behind a snippets alias. A custom analyzer splits camelCase and snake_case; queries use field boosts, fuzziness, filters, aggregations and highlighting. Rebuilds replay the compacted snippet-events topic into a new index, then move the alias.

## Consequences

Code-aware search, typo tolerance, facet counts and highlighting come built in. Elasticsearch adds about 1.5 to 2 GB of RAM and one more system to configure and upgrade; it needs no backups because the index can be rebuilt from Kafka. If RAM becomes a problem, PostgreSQL full-text search can replace it inside search-service alone.
