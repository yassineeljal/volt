# ADR 010: AutoFill without a KDF

- Status: accepted (Sprint 0)

## Context

Extensions have stricter memory limits than the app.

## Decision

The extension receives the key through the shared Keychain after biometrics.

## Rejected alternatives

Running Argon2id in the extension.

## Consequences

AutoFill requires biometric unlock to be enabled.
