# ADR 005: Two-level key hierarchy

- Status: accepted (Sprint 0)

## Context

Changing the password must not re-encrypt the items.

## Decision

A subkey of the KEK (HKDF `vk-wrap/v1`) wraps a random 32-byte VK; items use an HKDF subkey of the VK. The KEK is never used directly, so encryption and authentication use separate keys.

## Rejected alternatives

Deriving everything from the password.

## Consequences

A recovery key can wrap a second copy of the VK.
