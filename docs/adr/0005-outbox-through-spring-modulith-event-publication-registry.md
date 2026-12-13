# ADR-0005: Outbox through Spring Modulith's event publication registry

**Status.** Accepted

## Context

Services share changes through three Kafka topics: user-events, snippet-events and engagement-events. An event must never be lost, and it must never be sent for a change that rolled back. Kafka delivers at least once, so a consumer can see the same event twice.

## Decision

Events are published through an outbox, using Spring Modulith's event publication registry. The event row is written in the same database transaction as the change, and it is sent to Kafka after commit. Consumers are idempotent: each one stores processed eventIds in a `processed_events` table and skips duplicates. search-service instead writes each snippet as one Elasticsearch document versioned by snippetVersion, so repeated or older events change nothing. After retries, a failed event goes to a dead-letter topic named `<topic>.DLT` and raises an alert.

## Consequences

An event is never lost or sent for a change that rolled back. Every consumer must handle duplicates, so each PostgreSQL consumer needs a `processed_events` table. Testcontainers integration tests cover outbox publishing.
