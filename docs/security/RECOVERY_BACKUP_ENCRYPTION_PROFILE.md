# Money Calendar — Recovery Backup Encryption Profile

## Profile v1

Recovery Backups created by Money Calendar use an explicitly versioned encryption
profile so a future dependency update cannot silently change how portable finance
backups are encrypted.

Profile v1 pins:

- Cipher: sqlite3mc `chacha20` (ChaCha20 with Poly1305 page authentication)
- Key derivation: PBKDF2-HMAC-SHA256
- KDF iterations: 64,007
- Legacy mode: off
- Plaintext database header: 0 bytes
- Page authentication checking: enabled
- New-backup passphrase minimum: 15 Unicode code points

These values deliberately match the historical sqlite3mc defaults used by Money
Calendar when profile versioning was introduced. The profile therefore makes the
existing behavior deterministic without silently changing the cipher or KDF cost.

## Compatibility

New Recovery Backups contain an encrypted `recovery_backup_metadata` table that
records the profile version and pinned parameters.

Restore first tries the explicit current profile. A second legacy-default open path
is retained for Recovery Backups created before profile metadata existed. Legacy
backups may still use the previous 8-character minimum because rejecting a valid
older backup would create a data-loss/recovery risk.

Unsupported future profile metadata fails closed rather than guessing encryption
parameters.

## Future changes

A cipher or KDF change requires a new profile version, compatibility fixtures for
every supported older profile, successful restore/device-transfer tests, and an
explicit user-visible migration/release decision. Never reinterpret an existing
profile version with different cryptographic parameters.
