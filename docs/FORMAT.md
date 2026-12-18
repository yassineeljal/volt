# Vault format (v0, draft)

Format version: 1. This draft is not frozen yet.

## Keys

```
password ─Argon2id(salt, m, t, p=1)→ KEK (32 B)
KEK ── wraps the VK (32 random bytes)
KEK ── HKDF-SHA256(info="auth/v1") → authentication key
VK  ── HKDF-SHA256(info="item-enc/v1") → item key
```

The recovery key (128 bits, base32 with checksum) wraps a second copy of the VK.

## Parameters

Argon2id v1.3, 16-byte salt. Default: m = 64 MiB, t = 3. Floor: m ≥ 19 MiB, t ≥ 2.
AEAD: XChaCha20-Poly1305, fresh random 24-byte nonce for every encryption.

## Blobs

| Data | Layout | AAD |
|---|---|---|
| Wrapped VK | nonce (24) ‖ ciphertext and tag | vault_id ‖ format_version ‖ KDF parameters |
| Item | 0x01 ‖ nonce (24) ‖ ciphertext and tag | vault_id ‖ item_id ‖ rev |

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

A version newer than the app's is rejected with a clear message.

## Open questions (to settle before writing the related code)

1. **AAD encoding** (sprint 1): `‖` does not yet specify how UUIDs, integers or
   KDF parameters are encoded. Fixed widths and a byte order are needed.
2. **AAD of the recovery wrap** (sprint 1): not specified; neither is the derivation of a
   32-byte key from the 128 bits.
3. **Canonical JSON** (sprint 2): the canonicalization rule is to be defined.
4. **`rev` in the AAD** (sprints 2 and 5): the client increments it, and the server also manages
   a revision. If the server assigns a different one, the blob no longer decrypts.
5. **`deleted` is not authenticated** (sprint 5): a malicious server can forge a deletion.
6. **Second device** (sprint 5): `vault_id` is missing from `GET /v1/vault` and from the
   `accounts` table, although the AAD requires it.
7. **Recovery with sync** (sprint 5): without the password there is no `authKey`, so no access
   to the server from a new device.
