# ADR 008: Per-item optimistic concurrency and per-field merge

- Status: accepted (Sprint 0)

## Context

Two devices can edit the same item offline; the server cannot read the content.

## Decision

The server compares `base_rev`; the client decrypts and merges field by field.

## Rejected alternatives

CRDT: too heavy for v1.

## Consequences

A field edited on both sides produces a copy tagged `conflict`.
