# Money Calendar Toolchain and Supply-Chain Baseline

## Pinned toolchain

- Flutter: 3.47.5 in CI.
- Dart: 3.12 or newer, below 4.0. The declared SDK floor matches the current lockfile.
- Gradle: 9.3.1, downloaded with a pinned SHA-256 in CI.
- Direct Dart/Flutter dependencies remain exactly pinned in `pubspec.yaml` and `pubspec.lock`.

## Review policy

Dependency changes are reviewed one direct package at a time. Security fixes take priority over routine churn. A dependency update is not accepted solely because a newer version exists: the lockfile diff, Android permissions, native assets, import/backup fixtures, and financial regression tests must remain acceptable.

`excel_plus` is treated as untrusted-input infrastructure. Workbook size limits, exact minor-unit parsing, rejected-row reporting, and malformed workbook tests must stay in place across upgrades.

`sqlite3` is configured to use the sqlite3mc source through Flutter native assets. Any sqlite3 upgrade must record the locked Dart package version and verify encrypted open, migration, backup, restore, integrity checks, and Android release builds before acceptance.

## CI evidence

Pull-request CI performs deterministic formatting, fatal warning analysis, unit/widget tests with coverage, locked dependency resolution, permission checks, and a debug Android build. Release signing remains isolated from project build execution and is available only to the protected release-signing job.

## Remaining release gate work

A machine-readable SBOM/vulnerability/license gate and private-release attestation are intentionally held for the final release/Work phase because availability depends on the GitHub plan and release environment configuration. They must not be simulated with a weak local-only check.
