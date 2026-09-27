# sqlite3mc Native Provenance

Money Calendar pins `sqlite3: 3.6.0` and selects SQLite3 Multiple Ciphers with:

```yaml
hooks:
  user_defines:
    sqlite3:
      source: sqlite3mc
```

For package sqlite3 3.x, the package hook bundles/downloads release-native libraries rather than relying on the operating-system SQLite. The sqlite3 project documents that release binaries are built from upstream sources and that the package carries SHA-256 references used to verify downloaded binaries. The `sqlite3mc` selector chooses the SQLite3MultipleCiphers release build.

## Upgrade acceptance

A sqlite3 upgrade is not accepted until all of the following pass on the candidate lockfile and native assets:

1. Encrypted database open with the existing Money Calendar key profile.
2. Wrong/missing key fails closed.
3. All supported schema migrations plus migration rollback fixtures.
4. SQLite integrity, foreign-key and Money Calendar financial semantic checks.
5. Recovery Backup create/verify/restore.
6. Existing encrypted database compatibility.
7. Android debug and unsigned-release build.
8. Signed release install/update on the release device matrix.
9. Review of upstream sqlite3 hook/native-binary provenance and any SQLite3MultipleCiphers license/version change.

The final CI/release evidence must retain the exact `pubspec.lock` used to build the APK/AAB. Do not switch to system SQLite or a custom native source without a separate security/migration review.
