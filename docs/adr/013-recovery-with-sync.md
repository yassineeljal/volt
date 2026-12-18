# ADR 013: Recovery with sync

- Status: accepted (Sprint 5)

## Context

Without the password there is no `authKey`, so the holder of the recovery key could not reach the
server from a new device.

## Decision

A second key, `HKDF(recovery key, "recovery-auth/v1")`, is registered at sign-up and stored hashed.
It gives the recovery copy of the vault key, and it can set a new password, which signs every
device out. It gives no token otherwise.

## Rejected alternatives

Recovery only on a device that already has the vault: losing the password and the devices would
lose the vault.

## Consequences

Renewing the recovery key or rekeying must also update the server. No endpoint does that yet.
