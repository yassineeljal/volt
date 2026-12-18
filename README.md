# Volt

A native Apple password manager (SwiftUI), local-first, with end-to-end encrypted sync through
a self-hostable Go server.

> **Learning project, never audited.** Do not put real secrets in it.

**Status: Sprint 2 (vault).** Encrypted storage and the unlocked session exist; there is no app screen yet.

## Development

Requirements: Xcode, Go 1.27.5+, `xcodegen`, `swiftlint`, `golangci-lint`.

```sh
make test      # Go and Swift tests
make vectors   # regenerate the cross-implementation test vectors
make app       # generate the Xcode project and build the app
make lint
make run       # server on :8080
```

## Documentation

- [Threat model](docs/THREAT_MODEL.md)
- [Vault format](docs/FORMAT.md)
- [Architecture decisions](docs/adr/)

## License

[MIT](LICENSE)
