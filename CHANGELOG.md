# Changelog

## [Unreleased]

### Added
- Repository foundations: Go server (`/healthz`), `VoltKit` package, generated Xcode project,
  CI, ADRs 001 to 011, threat model and format v0.
- `VoltCrypto`: Argon2id with bounds and calibration, XChaCha20-Poly1305 with AAD, HKDF
  subkeys, vault key wrapping, recovery key, wiped secret buffers.
- Go test vector generator verified by the Swift tests.
- `VoltVault`: per-item encryption, `Store` protocol with a SwiftData implementation,
  `VaultSession` (create, unlock, lock, CRUD, soft delete), password change and recovery reset,
  rekey, search and tags.
- iOS app v0.1: onboarding with recovery key, password and biometric unlock, list, search, detail,
  editor, password and passphrase generator, expiring clipboard, privacy cover, auto-lock.
- `make test-ui`: a UI test of the main journey.
