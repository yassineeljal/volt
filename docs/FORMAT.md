# Vault format (v0, draft)

Format version: 1. This draft is not frozen yet. Keys, parameters and key wrapping are implemented in
`VoltCrypto`, items and storage in `VoltVault`. The encryption is checked against `tools/vectors`.

## Keys

```
password (UTF-8, Unicode NFC) ─Argon2id(salt, m, t, p=1)→ KEK (32 B), wiped after use
KEK ── HKDF(info="vk-wrap/v1")  → wrapping key, wraps the VK (32 random bytes)
KEK ── HKDF(info="auth/v1")     → authentication key, sent to the server
VK  ── HKDF(info="item-enc/v1") → item key
recovery key (16 random bytes) ── HKDF(info="recovery/v1") → wraps a second copy of the VK
export password ─Argon2id→ 32 B ── HKDF(info="export/v1") → key of an encrypted export
```

HKDF is HKDF-SHA256 with an empty salt and a 32-byte output.

## Parameters

| Parameter | Default | Floor | Ceiling |
|---|---|---|---|
| Argon2id v1.3 memory `m` | 64 MiB | 19 MiB | 256 MiB |
| Argon2id iterations `t` | 3 | 2 | 10 |
| Argon2id parallelism `p` | 1 | 1 | 1 |
| Salt | 16 random bytes | | |

Parameters outside these bounds are rejected before any derivation. The ceiling stops forged
parameters from exhausting the device.

AEAD: XChaCha20-Poly1305 (IETF), fresh random 24-byte nonce for every encryption. A sealed box
is `nonce (24) ‖ ciphertext ‖ tag (16)`.

## Blobs

| Data | Layout | AAD |
|---|---|---|
| Wrapped VK | sealed box | `"volt/vk-wrap/v1"` ‖ vault_id ‖ format_version ‖ alg ‖ m ‖ t ‖ p |
| Recovery copy of the VK | sealed box | `"volt/vk-recovery/v1"` ‖ vault_id ‖ format_version |
| Item | format_version ‖ sealed box | `"volt/item/v1"` ‖ vault_id ‖ format_version ‖ item_id ‖ rev |
| Encrypted export | sealed box | `"volt/export/v1"` ‖ version ‖ alg ‖ m ‖ t ‖ p |

AAD encoding: the label in ASCII without terminator, then fixed-width fields.

| Field | Encoding |
|---|---|
| vault_id | 16 raw bytes of the UUID |
| format_version | u8 |
| alg | u8, 1 = Argon2id v1.3 |
| m | u32 big-endian, in KiB |
| t | u32 big-endian |
| p | u8 |
| item_id | 16 raw bytes of the UUID |
| rev | u64 big-endian |

The item key is derived from the VK (`item-enc/v1`). The first byte of an item blob is the format
version; it is also in the AAD.

## Recovery key

The 16 random bytes are followed by a 12-bit checksum (the first 12 bits of SHA-256 of those
bytes). The 140 bits are written most significant first as 28 Crockford base32 characters
(`0123456789ABCDEFGHJKMNPQRSTVWXYZ`), shown as 7 groups of 4 separated by hyphens. Input ignores
case, hyphens and spaces, and reads `O` as `0`, `I` and `L` as `1`.

## Items

The content of an item is JSON, encrypted as a whole. `type` is `login` or `note`:

```json
{
  "type": "login",
  "name": "GitHub",
  "username": "alice",
  "password": "…",
  "urls": ["https://github.com"],
  "notes": "…",
  "totp": "otpauth://totp/…",
  "tags": ["dev"],
  "custom": [{"k": "SSH key", "v": "…", "hidden": true}],
  "password_history": [{"value": "…", "changed_at": 1767225600}],
  "created_at": 1767225600
}
```

Writers emit UTF-8 with keys sorted, no whitespace and no escaping of `/`, `<`, `>` or `&`.
`username`, `password`, `notes` and `totp` are omitted when absent; arrays are always present.
Timestamps are integer Unix seconds. Readers must not depend on the exact bytes: the AEAD
authenticates the content as stored.

### One-time codes

`totp` holds what the user or an importer provided: an `otpauth://totp/` URI (`secret`, and
optionally `algorithm` = SHA1, SHA256 or SHA512, `digits` = 6 to 8, `period` = 1 to 300 seconds)
or a bare base32 secret, which means SHA1, 6 digits and 30 seconds. Readers accept both, ignore
case, spaces, hyphens and padding in the secret, and keep a value they cannot read. Codes follow
RFC 6238.

### Password history

When a non-empty password is replaced or removed, the former one is put first in
`password_history`, newest first. Writers keep 20 entries at most.

## Export files

An export is a JSON object. In clear:

```json
{"format": "volt-export", "version": 1, "items": [ …item contents as above… ]}
```

Encrypted, `items` is replaced by the KDF parameters and one sealed box (both base64):

```json
{"format": "volt-export", "version": 1,
 "kdf": {"alg": 1, "m": 65536, "t": 3, "p": 1, "salt": "…"},
 "data": "…"}
```

`data` opens to `{"items": [ … ]}`. The export has its own password and salt, and the same
parameter bounds as a vault. `version` here is the export version, not the vault format version.
Exports carry no item id and no revision: importing adds new items.

## Revisions

`rev` starts at 1 and the client increments it on every change. Each change seals the content
again, because `rev` is in the AAD. The server (not built yet) must store the client's `rev`
unchanged: it accepts a push only if `base_rev` equals the stored revision and `rev` is greater.
Its own ordering uses a separate sequence number.

## Local storage

Item id, `rev`, update date and the deleted and dirty flags are stored in clear. A deleted item
stays as a tombstone that keeps its encrypted content. On iOS the files use complete data
protection. They are included in device backups: everything sensitive in them is encrypted.

## Compatibility

A version newer than the app's is rejected. Adding a field to an item requires a new format
version, because an older app would drop it when saving.

## Test vectors

`make vectors` regenerates
`apple/VoltKit/Tests/VoltCryptoTests/Resources/test-vectors.json`.

## Open questions (to settle before writing the related code)

All for sprint 5:

1. **`deleted` is not authenticated**: a malicious server can forge a deletion.
2. **Second device**: `vault_id` is missing from `GET /v1/vault` and from the `accounts` table,
   although the AAD requires it.
3. **Recovery with sync**: without the password there is no `authKey`, so no access to the server
   from a new device.
