# ADR-0001: Keycloak instead of a custom auth service

**Status.** Accepted

## Context

The monolith signs its own JWTs with one shared HS256 secret and returns OAuth tokens in the redirect URL. Split into services, every service would need that secret, so any of them could create valid tokens. The password grant needed by a custom React login form is forbidden by current OAuth guidance.

## Decision

Keycloak handles registration, login, GitHub and Google login, roles and token signing with RS256. The React app uses the Authorization Code flow with PKCE on Keycloak's hosted login page, themed for CodeVault. Every service is an OAuth2 resource server; user-service stores profiles keyed by Keycloak's user ID.

## Consequences

No token code to write or secure in the services, and tokens no longer appear in URLs. Keycloak adds 0.5 to 1 GB of RAM and a realm to configure and export. Deactivation takes effect within the 5-minute access-token lifetime instead of instantly.
