# ADR 007: PostgreSQL on the server

- Status: accepted (Sprint 0)

## Context

The server stores accounts, devices and encrypted blobs.

## Decision

PostgreSQL.

## Rejected alternatives

SQLite on the server (a simple mode remains possible later).

## Consequences

Self-hosting goes through Docker Compose.
