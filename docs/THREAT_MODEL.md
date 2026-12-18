# Threat model (v0)

Learning project, never audited. This document describes the **planned** protections.
As of Sprint 4, the on-device ones exist: encryption with AAD, KDF floor and ceiling, file
protection, auto-lock, password after a reboot or 14 days, `biometryCurrentSet`, masked fields,
expiring local clipboard, a cover in the app switcher, and the master password asked again before
an export. An export is written to a protected temporary file while the user chooses where to save
it, then deleted; also on lock and at launch. The server
stores hashed authentication keys and hashed tokens, and answers a made-up salt for unknown
accounts. It has no rate limiting, lockout or TLS yet, and the app does not sync. AutoFill does not
exist yet.

## Assets

Item contents, master password, vault key (VK), recovery key, metadata (number of items, dates).

## Adversaries and planned protections

| Adversary | Scenario | Protection |
|---|---|---|
| Thief of the app data | Device backup, storage extraction | Argon2id and AEAD, everything encrypted, titles included |
| Compromised or curious server | Reads the database | Only encrypted blobs and a hashed authentication key |
| Malicious server | Modifies or deletes blobs | AEAD detects modification, AAD binds a blob to its item and authenticates a deletion |
| Network attacker | Interception | Mandatory HTTPS (ATS), device tokens |
| Online brute force | Guesses the password through the server | Rate limiting, progressive lockout, server-side Argon2id |
| KDF downgrade | Modified parameters | Parameters in the AAD and a floor enforced on open |
| Stolen unlocked iPhone | Access to the open app | Auto-lock, password after reboot, `biometryCurrentSet` |
| Shoulder surfer | Screenshot, app switcher | Masked fields, blur in the background |
| Stolen unlocked iPhone | Copies the whole vault through an export | Master password asked again |
| Thief of an export file | Backup left in a cloud drive or a mail | Encrypted by default, with its own password, Argon2id and AEAD |
| Forged import file | Huge file, hostile parameters, malformed content | Size limit, KDF bounds before any derivation, all or nothing import, errors that quote nothing |
| Compromised AutoFill extension | Leak through a reduced context | Minimal scope, no KDF in the extension |

## Out of scope

- Active malware or a jailbroken device.
- Memory reads while the vault is open.
- Clipboard histories.
- Replay of an old blob version by a malicious server (only mitigated: the client remembers
  the highest revision seen).
- Traffic metadata analysis.
- Signing up with a taken username answers that it exists.
- The made-up salt of an unknown account comes with default KDF parameters: an account that chose
  others can be told apart.
- Anyone who can reach the server can create an account, with no storage quota.
- A Swift `String` cannot be reliably wiped.
- A cleartext export, and the files imported from other managers, once outside the app. The app
  warns and asks to delete them, and cannot do it itself.
- The strength of an export password against offline guessing, beyond the minimum the app
  requires.
- One-time code secrets live in the same vault as the passwords: whoever opens the vault has both
  factors.
