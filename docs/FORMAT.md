# Vault format (v0, draft)

Format version: 1. This draft is not frozen yet. Keys, parameters and key wrapping are implemented in
`VoltCrypto` and checked against `tools/vectors`; items are not implemented yet.

## Keys

```
password (UTF-8, Unicode NFC) ─Argon2id(salt, m, t, p=1)→ KEK (32 B), wiped after use
KEK ── HKDF(info="vk-wrap/v1")  → wrapping key, wraps the VK (32 random bytes)
KEK ── HKDF(info="auth/v1")     → authentication key, sent to the server
VK  ── HKDF(info="item-enc/v1") → item key
recovery key (16 random bytes) ── HKDF(info="recovery/v1") → wraps a second copy of the VK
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
| Item (not implemented) | 0x01 ‖ sealed box | vault_id ‖ item_id ‖ rev |

AAD encoding: the label in ASCII without terminator, then fixed-width fields.

| Field | Encoding |
|---|---|
| vault_id | 16 raw bytes of the UUID |
| format_version | u8 |
| alg | u8, 1 = Argon2id v1.3 |
| m | u32 big-endian, in KiB |
| t | u32 big-endian |
| p | u8 |

## Recovery key

The 16 random bytes are followed by a 12-bit checksum (the first 12 bits of SHA-256 of those
bytes). The 140 bits are written most significant first as 28 Crockford base32 characters
(`0123456789ABCDEFGHJKMNPQRSTVWXYZ`), shown as 7 groups of 4 separated by hyphens. Input ignores
case, hyphens and spaces, and reads `O` as `0`, `I` and `L` as `1`.

## Items

The content of an item is canonical JSON, encrypted as a whole:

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

## Compatibility

A version newer than the app's is rejected.

## Test vectors

`make vectors` regenerates
`apple/VoltKit/Tests/VoltCryptoTests/Resources/test-vectors.json`.

## Open questions (to settle before writing the related code)

1. **Item AAD encoding** (sprint 2): label and encoding of `item_id` and `rev`.
2. **Canonical JSON** (sprint 2): the canonicalization rule is to be defined.
3. **`rev` in the AAD** (sprints 2 and 5): the client increments it, and the server also manages
   a revision. If the server assigns a different one, the blob no longer decrypts.
4. **`deleted` is not authenticated** (sprint 5): a malicious server can forge a deletion.
5. **Second device** (sprint 5): `vault_id` is missing from `GET /v1/vault` and from the
   `accounts` table, although the AAD requires it.
6. **Recovery with sync** (sprint 5): without the password there is no `authKey`, so no access
   to the server from a new device.
