# ADR-0007: Spring Boot 4.1 as the baseline

**Status.** Accepted

## Context

The monolith runs Spring Boot 3.5. Open-source support for 3.5 ended on 30 June 2026 ([source](https://endoflife.ai/article-spring-june-30-eol-wave)). Spring Boot 4.0 support ends on 31 December 2026, and 4.1 runs to 31 July 2027 ([source](https://blog.codercops.com/blog/spring-boot-3-5-end-of-life-upgrade-to-4-1-2026)). The runtime is Java 21.

## Decision

Every service uses Spring Boot 4.1 with its matching Spring Cloud release train, on Java 21.

## Consequences

The services start on a version with open-source support until 31 July 2027, not on one whose support has ended. Code taken from the monolith moves from Spring Boot 3.5 to 4.1. Spring Cloud must always be the release that matches Spring Boot 4.1.
