# ADR-0003: Eureka for service discovery

**Status.** Accepted

## Context

CodeVault becomes six services behind an API gateway, and the gateway has to find them. The system is built by one developer, and learning is one of the goals. Kubernetes is a non-goal for v1, and Config Server is left out too.

## Decision

We use Eureka for service discovery. It runs as its own service, `discovery`, on port 8761. The gateway finds the services through it.

## Consequences

The gateway finds the services through Eureka. It costs one more service to run, about 0.25 GB of RAM. Eureka is chosen as a learning goal. If the system moves to Kubernetes, Eureka is removed.
