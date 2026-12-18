# ADR 012: Authenticated tombstones

- Status: accepted (Sprint 5)

## Context

The deleted flag was stored next to the blob, not authenticated: a malicious server could forge a
deletion.

## Decision

Deleting increments `rev` and seals the content again. The AAD of a tombstone ends with one more
byte, `1`. Live items keep their AAD.

## Rejected alternatives

A marker inside the encrypted content: every client would have to decode it to trust a deletion.
Accepting the risk.

## Consequences

A client must open a tombstone before applying a deletion. Replaying an old, authentic blob is not
covered: clients remember the highest revision seen.
