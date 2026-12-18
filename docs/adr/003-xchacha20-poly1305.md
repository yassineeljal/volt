# ADR 003: XChaCha20-Poly1305 through libsodium

- Status: accepted (Sprint 0)

## Context

Authenticated encryption with associated data (AAD) and random nonces is required.

## Decision

libsodium's XChaCha20-Poly1305 IETF, through swift-sodium pinned to 0.12.0.

## Rejected alternatives

CryptoKit's AES-GCM: 96-bit nonce, less comfortable with random generation.

## Consequences

Checked on swift-sodium 0.12.0: the wrapper (`Sources/Sodium/Aead.swift`) exposes `additionalData` for both encryption and decryption. No direct Clibsodium call is needed for AAD.
