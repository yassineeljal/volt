# Volt

A native Apple password manager (SwiftUI), local-first, with end-to-end encrypted sync through
a self-hostable Go server.

> **Learning project, never audited.** Do not put real secrets in it.

**Status: Sprint 5 (sync server).** The iOS app creates a vault, unlocks it and manages items, with one-time codes, password history, import (Bitwarden JSON, Chrome CSV), export and a French translation. The server has accounts and the push and pull API, but the app does not sync yet. There is no AutoFill, and Face ID has only run in the simulator, not on a real device.

## Development

Requirements: Xcode, Go 1.27.5+, `xcodegen`, `swiftlint`, `golangci-lint`.

```sh
make test      # Go and Swift tests
make vectors   # regenerate the cross-implementation test vectors
make app       # generate the Xcode project and build the app
make test-ui   # UI tests in the simulator; Face ID is skipped unless enrolled there
make lint
make run       # server on 127.0.0.1:8080, needs the variables below
```

The server needs PostgreSQL and two variables: `VOLT_DATABASE_URL`, and `VOLT_SECRET`, which must
stay the same across restarts. For a throwaway local database:

```sh
docker run -d --name volt-db -e POSTGRES_HOST_AUTH_METHOD=trust -e POSTGRES_DB=volt \
  -p 127.0.0.1:5432:5432 postgres:17-alpine
export VOLT_DATABASE_URL='postgres://postgres@127.0.0.1:5432/volt?sslmode=disable'
export VOLT_SECRET="$(openssl rand -base64 32)"
make run
```

The server tests that need a database are skipped unless `VOLT_TEST_DATABASE_URL` is set.
The server has no TLS and no rate limiting yet: do not expose it to a network.

## Documentation

- [Threat model](docs/THREAT_MODEL.md)
- [Vault format](docs/FORMAT.md)
- [Server API](docs/API.md)
- [Architecture decisions](docs/adr/)

## License

[MIT](LICENSE)

## Third-party data

The passphrase generator uses the
[EFF large wordlist](https://www.eff.org/dice) by the Electronic Frontier Foundation, under
[CC BY 3.0 US](https://creativecommons.org/licenses/by/3.0/us/). Only the dice numbers were removed.
