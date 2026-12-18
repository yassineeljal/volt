# ADR 005: Two-level key hierarchy

- Status: accepted (Sprint 0)

## Context

Changing the password must not re-encrypt the items.

## Decision

The KEK (derived from the password) wraps a random 32-byte VK; items use an HKDF subkey of the VK.

## Rejected alternatives

Deriving everything from the password.

## Consequences

A recovery key can wrap a second copy of the VK.
