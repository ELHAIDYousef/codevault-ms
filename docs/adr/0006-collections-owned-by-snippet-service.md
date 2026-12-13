# ADR-0006: Collections owned by snippet-service

**Status.** Accepted

## Context

A collection page shows snippet details. Each service owns one PostgreSQL database that no other service reads. The monolith let any user add any snippet ID to their own collection and returned every snippet's code through the collection's public link, so private snippets could leak (broken access control, OWASP A01).

## Decision

snippet-service owns collections, in its own `snippets_db`: the `collections` and `collection_snippets` tables. Only PUBLIC snippets or the owner's own snippets can be added to a collection. A collection page re-checks each snippet's visibility for the viewer. An UNLISTED snippet never appears in another user's collection.

## Consequences

A collection page shows snippet details with no call between services per view. The access fix lives in one service. Two tests guard it: `addingOthersPrivateSnippetIsRejected` and `sharedCollectionHidesSnippetMadePrivateLater`. snippet-service owns collections together with snippets, tags and share tokens.
