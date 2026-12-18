# Server API (v1)

JSON over HTTP. The server has no TLS: put it behind a reverse proxy. Binary values are standard
base64. An error is `{"error": "code"}` with a 4xx or 5xx status.

The server can open nothing: keys, wrapped keys and blobs are described in [FORMAT.md](FORMAT.md).

## Accounts and sign-in

Usernames ignore case and surrounding spaces, have 3 to 254 bytes and no inner space.

| Method and path | Body | Answer |
|---|---|---|
| `GET /healthz` | | `ok` |
| `GET /v1/prelogin?user=` | | `{"kdf"}`, made up but stable for an unknown account |
| `POST /v1/accounts` | `user`, `auth_key`, `recovery_auth_key`, `vault_id`, `format_version`, `kdf`, `wrapped_vk`, `wrapped_vk_recovery` | 201, or 409 `user_exists` |
| `POST /v1/auth/login` | `user`, `auth_key`, `device_name` | `{"token", "device_id"}` |
| `POST /v1/auth/logout` | | 204, the token stops working |
| `POST /v1/auth/recover/start` | `user`, `recovery_auth_key` | `{"vault_id", "format_version", "wrapped_vk_recovery"}` |
| `POST /v1/auth/recover` | `user`, `recovery_auth_key`, `auth_key`, `kdf`, `wrapped_vk`, `device_name` | `{"token", "device_id"}`, every other token stops working |
| `GET /v1/vault` | | `{"vault_id", "format_version", "kdf", "wrapped_vk", "wrapped_vk_recovery"}` |

`kdf` is `{"alg": 1, "m": 65536, "t": 3, "p": 1, "salt": "…"}`. `auth_key` and
`recovery_auth_key` are 32 bytes.

Logout, vault and sync take `Authorization: Bearer <token>`.

The server returns `id` and `vault_id` in lowercase: compare them as UUIDs, not as strings.

## Sync

### Pull: `GET /v1/sync?since=<cursor>`

```json
{"items": [{"id": "…", "rev": 2, "blob": "…", "deleted": false, "seq": 7}], "cursor": 7, "more": false}
```

Items written after `since` (0 for everything), in order of writing, one entry per item. Pull again
from `cursor` while `more` is true. A client must open a tombstone before applying a deletion, and
should raise an alert if an item comes back with a lower `rev` than it has seen.

### Push: `POST /v1/sync`

```json
{"changes": [{"id": "…", "base_rev": 1, "rev": 2, "blob": "…", "deleted": false, "request_id": "…"}]}
```

`base_rev` is the revision on the server that this change replaces, 0 for a new item. `rev` is
greater, and is the one `blob` is sealed with. A push takes 100 changes, 8 MiB in all, and a blob
256 KiB.

```json
{"results": [{"id": "…", "request_id": "…", "status": "applied", "seq": 8}]}
```

The answer is 200 even with conflicts: each change has its own `status`. A `conflict` carries the
stored item in `current`, or nothing if the server has none; the other changes are applied. The
client merges and pushes again with a new `request_id`.

Sending a change again with the same `request_id`, after a lost answer, gives `applied` and writes
nothing. A `request_id` used for another item or revision is refused (400 `request_id_reused`).

## Not there yet

- Changing the password, renewing the recovery key and rekeying change what the server stores, and
  no endpoint does it. Until then, doing so on a device leaves the server with the former data.
- Device list, device revocation and account deletion.
- Pruning the recorded `request_id`s: they are kept for ever.
- Rate limiting, lockout, audit log, OpenAPI description.
