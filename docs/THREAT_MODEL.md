# Threat model (v0)

Learning project, never audited. This document describes the **planned** protections.
As of Sprint 3, the on-device ones exist: encryption with AAD, KDF floor and ceiling, file
protection, auto-lock, password after a reboot or 14 days, `biometryCurrentSet`, masked fields,
expiring local clipboard and a cover in the app switcher. Sync and AutoFill do not exist yet.

## Assets

Item contents, master password, vault key (VK), recovery key, metadata (number of items, dates).

## Adversaries and planned protections

| Adversary | Scenario | Protection |
|---|---|---|
| Thief of the app data | Device backup, storage extraction | Argon2id and AEAD, everything encrypted, titles included |
| Compromised or curious server | Reads the database | Only encrypted blobs and a hashed authentication key |
| Malicious server | Modifies or deletes blobs | AEAD detects modification, AAD binds a blob to its item |
| Network attacker | Interception | Mandatory HTTPS (ATS), device tokens |
| Online brute force | Guesses the password through the server | Rate limiting, progressive lockout, server-side Argon2id |
| KDF downgrade | Modified parameters | Parameters in the AAD and a floor enforced on open |
| Stolen unlocked iPhone | Access to the open app | Auto-lock, password after reboot, `biometryCurrentSet` |
| Shoulder surfer | Screenshot, app switcher | Masked fields, blur in the background |
| Compromised AutoFill extension | Leak through a reduced context | Minimal scope, no KDF in the extension |

## Out of scope

- Active malware or a jailbroken device.
- Memory reads while the vault is open.
- Clipboard histories.
- Replay of an old blob version by a malicious server (only mitigated: the client remembers
  the highest revision seen).
- Traffic metadata analysis.
- A Swift `String` cannot be reliably wiped.
