# ADR 006: Authentication with a derived key

- Status: accepted (Sprint 0)

## Context

The server must authenticate without knowing the password or the KEK.

## Decision

The client sends `authKey = HKDF(KEK, "auth/v1")`; the server stores Argon2id(authKey, server_salt).

## Rejected alternatives

OPAQUE: better, noted as a future evolution.

## Consequences

`authKey` travels over the network: HTTPS is mandatory.
