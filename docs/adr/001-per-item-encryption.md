# ADR 001: Per-item encryption

- Status: accepted (Sprint 0)

## Context

The vault must sync and resolve conflicts item by item.

## Decision

Each item is encrypted separately.

## Rejected alternatives

A single encrypted file: bad for sync and conflicts.

## Consequences

The number of items and their dates stay visible without the key.
