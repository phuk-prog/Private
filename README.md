# Money Calendar

Offline-first personal money calendar for Android. Financial data stays on the
user's own devices: there is no server component.

## Layout

| Path | Contents |
| --- | --- |
| `local_app/` | Flutter app (`lib/`, `test/`, `android/`) |
| `local_app/tool/` | Python quality, dependency and release-identity gates, with their tests |
| `docs/` | Audit backlog state and security notes (see [`docs/README.md`](docs/README.md)) |
| `.github/workflows/local-only-build.yml` | CI: format, analyze, test, coverage, build, signer check |

## Develop

Requires Flutter 3.47.5 (the version pinned in CI) and Dart SDK >= 3.12.

```sh
cd local_app
flutter pub get
dart format lib test
flutter analyze
flutter test --coverage
```

Python gate tests (no Flutter needed):

```sh
cd local_app
for t in tool/test_*.py; do python3 -m unittest "$t"; done
```

## Quality gates

- `tool/quality_budgets.json`: per-file minimum coverage and APK/AAB size budgets.
- `tool/dependency_policy.json`: dependency policy enforced by `tool/dependency_gates.py`.
- Dependencies in `pubspec.yaml` are pinned to exact versions.

## Release identity

- `pubspec.yaml` carries `version: 0.0.N+B`. The visible app version is `0.NN`
  derived from `N`; the build code must stay monotonic and `>= 753`.
- In CI the Android `versionCode` is the GitHub run number, which must be at least `B`.
- Release APKs are checked against the signing certificate fingerprint pinned in
  the workflow (`EXPECTED_SIGNER_SHA256`). The public certificate is committed at
  `docs/security/money-calendar-app-signing-certificate.pem`. No keystores or
  private keys may be committed; CI fails if one is found under `local_app/`.
