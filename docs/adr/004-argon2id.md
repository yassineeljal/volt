# ADR 004: Argon2id to derive the KEK

- Status: accepted (Sprint 0)

## Context

The master password must withstand an offline attack.

## Decision

Argon2id v1.3, 16-byte salt; default m = 64 MiB, t = 3, p = 1; floor m ≥ 19 MiB and t ≥ 2.

## Rejected alternatives

PBKDF2 (weak against GPUs); scrypt.

## Consequences

CryptoKit does not include Argon2, so libsodium is required. Calibration runs on the device.
