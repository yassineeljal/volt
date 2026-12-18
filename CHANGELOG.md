# Changelog

## [Unreleased]

### Changed
- A deletion is authenticated: a tombstone is sealed with a deleted byte in its AAD. Tombstones
  made by earlier builds no longer verify.

### Added
- Sync server: accounts, login with device tokens, password reset with the recovery key, push and
  pull with a per-account cursor and optimistic concurrency, on PostgreSQL. See `docs/API.md`.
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
- One-time codes (RFC 6238) from an `otpauth://` link or a base32 secret, with a countdown.
- Password history, 20 entries per item.
- Import of Bitwarden JSON, Chrome CSV and Volt exports. Encrypted or cleartext export, both
  behind the master password.
- Settings: lock delay, clipboard delay, biometrics, master password change, about and licenses.
- French translation, checked by `make lint`, and an accessibility audit in the UI tests.
