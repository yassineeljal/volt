# ADR 002: Local SwiftData storage behind Store

- Status: accepted (Sprint 0)

## Context

Local persistence is needed, and it must be replaceable in tests.

## Decision

SwiftData, behind a `Store` protocol. VoltVault depends only on the protocol.

## Rejected alternatives

Core Data directly; a homemade SQLite layer.

## Consequences

iOS 17 and macOS 14 minimum.
