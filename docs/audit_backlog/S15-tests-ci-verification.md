# Section 15 — Tests, CI & verification

Evidence reviewed: [pubspec.yaml](../../local_app/pubspec.yaml), [test/page_smoke_test.dart](../../local_app/test/page_smoke_test.dart), [test/startup_smoke_test.dart](../../local_app/test/startup_smoke_test.dart). Also [.github/workflows/local-only-build.yml](../../.github/workflows/local-only-build.yml) and [.github/dependabot.yml](../../.github/dependabot.yml).

- [x] S15-01 · **P1 — Make static-analysis warnings fail CI.** The workflow currently runs `flutter analyze --no-fatal-infos --no-fatal-warnings`, allowing warning-level regressions to pass. Promote warnings to failures and suppress only individually justified rules.

  **S15-01 — Complete:** CI uses flutter analyze --no-fatal-infos without --no-fatal-warnings; warning failures are enabled and current CI passes.
- [ ] S15-02 · **P1 — Add a real Android `integration_test/` suite.** The repository currently has 11 unit/widget test files and no integration-test directory. Exercise onboarding/lock, Calendar, recurring, balance, debt, backup/restore, import, layout switching and update handoff through the complete app on Android.

  **S15-02 — Open / unverified:** No Android integration_test directory/suite exists.
- [ ] S15-03 · **P1 — Add release-critical install/update/restore device tests.** Install a signed prior build, create synthetic data, update to the candidate APK, verify migration/data continuity/signature identity, restore a Recovery Backup, then verify reinstall/device-transfer behavior.

  **S15-03 — Open / unverified:** No signed prior-install/update/restore device test pipeline exists.
- [ ] S15-04 · **P1 — Add a device/API/form-factor matrix.** Cover Android API 24 minimum, a mid-level version and current target; representative phone/tablet/wide layouts; portrait/landscape; large text; high contrast; reduce motion and process recreation.

  **S15-04 — Partial (implementation uploaded; checks pending):** Added `docs/ANDROID_DEVICE_ACCEPTANCE_MATRIX.md` defining API 24 minimum, API 30 mid-level, pinned target-SDK phone, tablet/wide and physical-profile lanes across portrait/landscape, large text, high contrast, Reduce Motion and process recreation. Source widget coverage exercises compact/wide large-text layout switching; emulator/device execution is still deferred.
- [ ] S15-05 · **P1 — Add visual golden/screenshot tests for all 16 presets.** Capture representative Calendar plus Recurring/Balance/Debts/Settings screens at phone and wide sizes so structural/theme regressions are reviewable, while keeping synthetic data only.

  **S15-05 — Open / unverified:** No all-16-preset golden/screenshot suite exists.
- [ ] S15-06 · **P1 — Add code-coverage reporting with risk-based gates.** Require strong coverage for finance engine, migrations, backup/restore, sync metadata, security/auth and update verification rather than relying on a single global percentage.

  **S15-06 — Partial (implementation uploaded; checks pending):** Flutter CI now emits LCOV and enforces individual critical-file coverage floors for finance, database/migrations/sync metadata, backup/import, authentication and update verification. Missing/empty coverage fails; duplicate LCOV records cannot inflate line counts. JSON summaries and raw LCOV are retained. Targets are acceptance criteria, not measured current coverage; deferred Flutter CI may expose tests still needed.
- [ ] S15-07 · **P1 — Add dependency/security review to PR CI.** Fail or require approval for unexpected dependency/native-permission changes, vulnerable packages, lockfile mutations and Android manifest permission expansion.

  **S15-07 — Partial (implementation uploaded; checks pending):** PR CI now adds an explicit direct-dependency policy gate on top of lockfile/secret/permission checks: unreviewed direct dependency names or sources fail until the reviewed policy changes with them, exact pins must match the lockfile, and native-sensitive direct packages are surfaced in JSON evidence. Vulnerability/license advisory enforcement remains outstanding.
- [ ] S15-08 · **P1 — Add deterministic format/lint checks.** Run `dart format --output=none --set-exit-if-changed` (or current equivalent) plus fatal analysis before tests/build to keep review noise and style drift out of functional changes.

  **S15-08 — Partial (implementation uploaded; checks pending):** CI now runs `dart format --output=none --set-exit-if-changed` across app/test Dart sources and fully fatal `flutter analyze` before tests/build. Keep open until the deferred PR checks execute successfully.
- [ ] S15-09 · **P1 — Persist useful failure artifacts.** On integration/golden/performance failures, upload screenshots, Flutter timelines, test logs and privacy-safe diagnostics so CI failures can be diagnosed without reproducing private user data.

  **S15-09 — Partial (implementation uploaded; checks pending):** CI now captures and uploads privacy-safe Dart-format, Flutter-analysis and unit/widget-test logs on failure with short retention. Integration/golden/performance screenshots and timelines remain to be added when those suites exist. Keep open pending deferred workflow validation.
- [ ] S15-10 · **P2 — Add stress/flakiness runs for lifecycle/navigation/gesture tests.** Repeat the historically fragile startup, lock/background, layout switch and pinch/scroll cases under deterministic clocks rather than masking flakes with automatic retries.

  **S15-10 — Partial (implementation uploaded; checks pending):** Deterministic stress coverage now repeats primary navigation, screen-privacy inactive/resume cycles, Calendar zoom-in/Fit cycles and sequential switching through all 16 layout presets using bounded pumps rather than retries. True pinch/scroll gesture repetition and Android process/device stress remain deferred.
- [ ] S15-11 · **P2 — Keep PR #22 draft/red until production pinch logic lands.** Rebase it onto current `main`, add the actual fix and passing regression tests, then merge only when the normal CI and new gesture acceptance criteria are green.

  **S15-11 — Partial:** PR #22 is still draft and unmerged; production pinch changes and passing acceptance checks are not integrated.
