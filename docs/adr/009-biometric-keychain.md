# ADR 009: Face ID through the Keychain with biometric access control

- Status: accepted (Sprint 0)

## Context

Quick unlock must not expose the VK.

## Decision

The VK is in the Keychain with `.biometryCurrentSet`, device passcode required, `ThisDeviceOnly`.

## Rejected alternatives

Storing the VK in user defaults: unacceptable.

## Consequences

Changing biometrics invalidates the entry: the master password is asked again.
