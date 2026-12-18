# ADR 014: The server stores the vault id

- Status: accepted (Sprint 5)

## Context

A second device needs `vault_id` to open anything: it is part of every AAD.

## Decision

Sign-up sends `vault_id`, which the server stores and gives back. A wrong id makes decryption fail,
so the server is not trusted with it.

## Rejected alternatives

Using the account id: the vault exists before the account, so everything would be sealed again.

## Consequences

None.
