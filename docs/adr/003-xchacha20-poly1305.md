# ADR 003: XChaCha20-Poly1305 through libsodium

- Status: accepted (Sprint 0)

## Context

Authenticated encryption with associated data (AAD) and random nonces is required.

## Decision

libsodium's XChaCha20-Poly1305 IETF, through swift-sodium pinned to 0.12.0.

## Rejected alternatives

CryptoKit's AES-GCM: 96-bit nonce, less comfortable with random generation.

## Consequences

VoltCrypto calls the `Clibsodium` C API directly and only takes the library from swift-sodium. Its Swift layer supports AAD, but it copies passwords into arrays that are never wiped and does not let a nonce be injected for test vectors.
