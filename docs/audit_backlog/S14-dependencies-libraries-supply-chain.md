# Section 14 — Dependencies, libraries & supply chain

Evidence reviewed: [pubspec.yaml](../../local_app/pubspec.yaml), [pubspec.lock](../../local_app/pubspec.lock), [lib/app/home.dart](../../local_app/lib/app/home.dart), [test/excel_importer_test.dart](../../local_app/test/excel_importer_test.dart), [test/database_test.dart](../../local_app/test/database_test.dart). Also [.github/workflows/local-only-build.yml](../../.github/workflows/local-only-build.yml) and [.github/dependabot.yml](../../.github/dependabot.yml).

- [ ] S14-01 · **P1 — Align the declared SDK floor with the locked toolchain.** `pubspec.yaml` currently says Dart >=3.10, while `pubspec.lock` requires Dart >=3.12 and Flutter >=3.44. Either raise the declared minimum/toolchain documentation or deliberately select compatible dependency versions; CI and local setup must agree.

  **S14-01 — Partial (implementation uploaded; checks pending):** pubspec now declares Dart >=3.12, matching the committed lockfile floor while retaining the existing <4.0 upper bound. No dependency versions changed. Keep open until deferred lockfile/pub-get/analyze/build checks pass.
- [ ] S14-02 · **P1 — Add a vulnerability/license/SBOM gate.** Dependabot and `dart pub outdated` are useful but do not constitute a release security gate. Generate a dependency inventory/SBOM and fail or require review on known vulnerable, withdrawn, disallowed-license or unexpected native packages.

  **S14-02 — Partial (implementation uploaded; checks pending):** CI now runs a deterministic local dependency policy gate and generates a CycloneDX 1.5 SBOM from the committed Dart lockfile. It fails on unexpected direct dependencies, non-exact direct hosted pins, pin/lock mismatches, unapproved package sources and missing hosted SHA-256 lock hashes, and reports native-sensitive direct packages. Current vulnerability/advisory and license-policy enforcement still needs a trusted live data source, so this item remains open.
- [ ] S14-03 · **P1 — Review direct dependency updates one at a time with regression tests.** At audit time `crypto` 3.0.7 is newer than pinned 3.0.6 and `excel_plus` 2.23.0 is newer than 2.22.0. Do not bulk-upgrade; validate security, import fixtures, native permissions, build output and lockfile diffs for each change.

  **S14-03 — Partial:** Individual dependency PRs exist, but the requested reviewed/tested update sequence is not complete.
- [ ] S14-04 · **P1 — Treat Excel parsing as a high-risk input dependency.** Maintain malformed/adversarial workbook fixtures, size/resource limits and deterministic parser tests around every `excel_plus` update before accepting imported financial data.

  **S14-04 — Partial:** Import size limits and parser tests exist; adversarial/resource-exhaustion workbook fixtures remain.
- [ ] S14-05 · **P1 — Reassess and preferably remove `open_filex`.** It is only used to hand a verified APK to Android and has had no stable update for roughly 18 months. Extend the existing native Android method channel to launch the verified installer directly if that reduces permissions/supply-chain surface safely.

  **S14-05 — Open / unverified:** open_filex 4.7.0 is still a direct dependency and updater dependency.
- [ ] S14-06 · **P1 — Document and verify sqlite3mc native provenance on every `sqlite3` upgrade.** Record the exact native source/build inputs used by the hook, verify encrypted database compatibility, and include open/migrate/backup/restore tests before accepting a new native asset.

  **S14-06 — Partial (implementation uploaded; checks pending):** `docs/SQLITE_NATIVE_PROVENANCE.md` now records the pinned `sqlite3` version/lockfile hash, sqlite3mc hook selection, Flutter/Gradle build inputs and mandatory encrypted open/migrate/backup/restore/native-output checks. The remaining gap is build-environment capture of the exact upstream sqlite3mc source identifier and deterministic native-library/output hashes. Keep open until that evidence is produced during deferred build verification.
- [ ] S14-07 · **P2 — Keep exact direct pins plus lockfile, but separate security updates from routine churn.** Dependabot security fixes should receive priority; routine package updates should be grouped/limited so they remain reviewable and do not destabilise financial logic.

  **S14-07 — Partial (implementation uploaded; checks pending):** `docs/DEPENDENCY_REVIEW_POLICY.md` now explicitly prioritises security advisories over routine version churn, requires one-at-a-time review of direct production dependency changes, retains exact pins/lockfile discipline and defines extra review for native/security-sensitive packages. Keep open until the deferred supply-chain/CI review validates the policy against the final dependency workflow.
- [ ] S14-08 · **P2 — Periodically justify every direct dependency.** Remove packages whose functionality can be implemented safely with Flutter/Dart/platform APIs already present, especially when they add native code, permissions or large transitive graphs.

  **S14-08 — Partial (implementation uploaded; checks pending):** `docs/DEPENDENCY_REVIEW_POLICY.md` now records every direct runtime/dev dependency, its current role, why it is direct and its main risk/removal condition, including `open_filex` as the preferred removal candidate. Keep open until the deferred dependency review confirms the table against the final source/build graph.
