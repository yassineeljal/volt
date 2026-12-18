# Volt

A native Apple password manager (SwiftUI), local-first, with end-to-end encrypted sync through
a self-hostable Go server.

> **Learning project, never audited.** Do not put real secrets in it.

**Status: Sprint 4 (app v0.2).** The iOS app creates a vault, unlocks it and manages items, with one-time codes, password history, import (Bitwarden JSON, Chrome CSV), export and a French translation. There is no sync or AutoFill yet, and Face ID has only run in the simulator, not on a real device.

## Development

Requirements: Xcode, Go 1.27.5+, `xcodegen`, `swiftlint`, `golangci-lint`.

```sh
make test      # Go and Swift tests
make vectors   # regenerate the cross-implementation test vectors
make app       # generate the Xcode project and build the app
make test-ui   # UI tests in the simulator; Face ID is skipped unless enrolled there
make lint
make run       # server on :8080
```

## Documentation

- [Threat model](docs/THREAT_MODEL.md)
- [Vault format](docs/FORMAT.md)
- [Architecture decisions](docs/adr/)

## License

[MIT](LICENSE)

## Third-party data

The passphrase generator uses the
[EFF large wordlist](https://www.eff.org/dice) by the Electronic Frontier Foundation, under
[CC BY 3.0 US](https://creativecommons.org/licenses/by/3.0/us/). Only the dice numbers were removed.
