# Section 1 — Security & privacy

Evidence reviewed: [lib/secure_auth.dart](../../local_app/lib/secure_auth.dart), [lib/app/bootstrap.dart](../../local_app/lib/app/bootstrap.dart), [lib/backup_service.dart](../../local_app/lib/backup_service.dart), [lib/database.dart](../../local_app/lib/database.dart), [test/secure_auth_test.dart](../../local_app/test/secure_auth_test.dart), [test/database_test.dart](../../local_app/test/database_test.dart).

- [x] S01-01 · **P0 — Fail closed on database-key loss.** Split first-run database-key creation from existing-database unlock. If an encrypted database already exists and the secure-storage key is missing, invalid or reset, do not silently generate a replacement key; preserve the database and route the user to recovery/Recovery Backup guidance.

  **S01-01 — Complete:** Existing encrypted databases refuse replacement keys; bootstrap preserves the file and offers recovery. See secure_auth_test key-loss/invalid-key cases.

- [ ] S01-02 · **P0 — Strengthen Recovery/Safety Backup verification.** Reopen every created backup independently, run SQLite integrity and foreign-key checks, validate supported schema and critical data semantics, calculate a checksum, and only then mark the backup successful.

  **S01-02 — Partial (implementation uploaded; checks pending):** Created copies are reopened and checksummed, reuse the strict current-schema restore contract, independently decode financial records, and now run shared financial-domain validation before a backup is accepted. Added regressions for incomplete schema, unreadable money and invalid schedule/debt semantics. Broader historical/edge-domain review and deferred full checks remain.
- [x] S01-03 · **P1 — Upgrade legacy PIN verifiers after successful authentication.** When a `sha256-v0` verifier is successfully used, immediately replace it with a fresh Argon2id verifier and salt in secure storage.

  **S01-03 — Complete:** Successful legacy authentication upgrades the secure verifier to Argon2id; secure_auth_test covers the upgrade.
- [x] S01-04 · **P1 — Strengthen new PIN policy.** Make six digits the normal minimum and consider a longer PIN/passphrase option while preserving a safe migration path for existing four-digit users.

  **S01-04 — Complete:** New and changed PINs require six numeric digits; legacy unlock remains supported and policy tests pass.
- [x] S01-05 · **P1 — Make screen privacy enabled by default for new installs.** New installations should start with Android screenshot/screen-recording/Recents protection enabled, with an explicit user opt-out.

  **S01-05 — Complete:** Fresh schema defaults privacy on; bootstrap applies it and database_test verifies the default.
- [x] S01-06 · **P1 — Version the portable Recovery Backup encryption profile.** Pin and document cipher/KDF parameters, strengthen passphrase validation, retain backward restore compatibility, and add compatibility fixtures/tests before changing crypto defaults.

  **S01-06 — Complete:** Versioned cipher/KDF metadata, 15-character new passphrases and legacy compatibility are implemented and tested.
- [ ] S01-07 · **P2 — Reassess `REQUEST_INSTALL_PACKAGES`.** Keep only while the verified manual/GitHub APK update model requires it; remove if a safer signed update/distribution path makes it unnecessary.

  **S01-07 — Partial (implementation uploaded; checks pending):** `docs/ANDROID_INSTALL_PERMISSION.md` now records why `REQUEST_INSTALL_PACKAGES` is currently release-only, the verified user-initiated flow, release acceptance checks and explicit removal triggers. Final retention still depends on the chosen distribution policy and Android installer verification.
- [ ] S01-08 · **P1 — Protect `main`.** Enable branch/ruleset protection so required CI must pass before merge, destructive history changes are blocked, and release-source changes cannot bypass review/verification. Current audit observed `main` as unprotected.

  **S01-08 — Open / unverified:** GitHub reports main protected=false and no repository rulesets.
