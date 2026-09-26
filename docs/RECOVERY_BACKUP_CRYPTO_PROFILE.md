# Recovery Backup Encryption Profile

Money Calendar uses a versioned encryption profile for **portable Recovery Backups**. Internal Safety Backups continue to use the installation database key and are a separate mechanism.

## Profile v1

- Profile version: `1`
- sqlite3mc cipher: `chacha20` (sqleet-compatible ChaCha20-Poly1305)
- Legacy mode: `0`
- KDF: PBKDF2-SHA256 as defined by sqlite3mc's ChaCha20 profile
- KDF iterations: `64007`
- Plaintext header size: `0`
- HMAC/authentication checking: enabled
- New Recovery Backup passphrase length: 15 to 256 Unicode code points
- No composition rule is imposed; longer memorable passphrases are preferred.

These values deliberately match the sqlite3mc defaults used by Money Calendar before profile versioning. Pinning them prevents a future library-default change from silently changing the format of newly created Recovery Backups.

Official upstream references:
- https://utelle.github.io/SQLite3MultipleCiphers/docs/ciphers/cipher_chacha20/
- https://utelle.github.io/SQLite3MultipleCiphers/docs/configuration/config_sql_pragmas/

## Backward compatibility

Recovery Backups created before profile v1 did not contain a crypto-profile manifest and relied on sqlite3mc's default cipher settings. Restore first attempts profile v1, then an unversioned compatibility path using the historical default-key behavior.

Old Recovery Backups that used the previous minimum eight-character passphrase remain restorable. The stronger 15-character requirement applies only when creating a **new** Recovery Backup.

## Manifest

New Recovery Backups contain a `money_calendar_backup_manifest` table with:
- `backup_type = recovery`
- `crypto_profile_version`
- `cipher`
- `kdf_iter`

Creation verification rejects a newly created Recovery Backup if this manifest is missing or does not match the current supported profile.

## Change rule

Do not change a profile's parameters in place. Any future cipher/KDF change must:
1. introduce a new profile version,
2. keep explicit read support for every still-supported older profile,
3. add compatibility fixtures/tests,
4. document migration and user-visible effects before release.
