# Money Calendar — SQLite/sqlite3mc Native Provenance

Last reviewed: 27 September 2026

This file records the repository-controlled inputs for the encrypted SQLite native asset used by Money Calendar. It must be updated whenever `sqlite3`, the selected sqlite3mc source, Flutter/Gradle build tooling, or the native build configuration changes.

## Current pinned inputs

- Dart package: `sqlite3` **3.6.0**
- Pub source: `https://pub.dev`
- Lockfile SHA-256: `fa3fd961e83b2dca8890a7b1014ab1226831d2b5908067c0ab7f385ffb655caf`
- Native source selection in `local_app/pubspec.yaml`:
  - `hooks.user_defines.sqlite3.source: sqlite3mc`
- Flutter toolchain in CI: **3.47.5**
- Gradle distribution in CI: **9.3.1**
- Gradle archive SHA-256 pinned by CI:
  `b266d5ff6b90eada6dc3b20cb090e3731302e553a27c5d3e4df1f0d76beaff06`
- Dependency resolution command: `flutter pub get --enforce-lockfile`
- CI verifies `pubspec.lock` is not rewritten after resolution.

The encrypted local database remains the authoritative store. The current runtime profile keeps WAL disabled and uses the tested sqlite3mc encrypted database path documented in `MONEY_CALENDAR_CONTEXT.md`.

## Required checks for every sqlite3/sqlite3mc change

Before accepting a change:

1. Record the new Dart package version and lockfile SHA-256 here.
2. Record the exact upstream sqlite3mc source revision/archive selected by the package hook when that identifier is exposed by the resolved package/build output.
3. Review native build-script and permission changes.
4. Verify an existing encrypted database opens with the current installation key.
5. Run schema migration fixtures and failure-injection tests.
6. Create and verify a Safety Backup.
7. Create, inspect and restore a Recovery Backup.
8. Confirm wrong keys/passphrases fail closed and never create a plaintext financial database.
9. Run database integrity/reference/domain validation.
10. Build Android artifacts and inspect package identity, permissions, native libraries/ABIs and signer flow.
11. Record hashes of the resulting native SQLite asset or packaged release artifacts when the build environment exposes them deterministically.

## Known provenance gap

The repository currently pins the `sqlite3` package artifact and explicitly requests sqlite3mc, but it does **not yet record an upstream sqlite3mc commit/archive identifier emitted by the package hook or a deterministic hash of the resulting native SQLite library**. That evidence must be captured from the Flutter/Android build environment before S14-06 can be considered verified complete.

No private financial data, keys or signing secrets belong in this file or in build provenance.
