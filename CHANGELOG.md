# Changelog

## [Unreleased]

### Added
- Repository foundations: Go server (`/healthz`), `VoltKit` package, generated Xcode project,
  CI, ADRs 001 to 011, threat model and format v0.
- `VoltCrypto`: Argon2id with bounds and calibration, XChaCha20-Poly1305 with AAD, HKDF
  subkeys, vault key wrapping, recovery key, wiped secret buffers.
- Go test vector generator verified by the Swift tests.
