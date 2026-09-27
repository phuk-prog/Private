# Risk-based coverage and app-size gates

These gates run offline with Python's standard library. They add no app
dependency, telemetry, permission, hosted reporting account or recurring cost.
Only synthetic-test coverage and build metadata are uploaded.

## Coverage

The existing full Flutter test run now emits LCOV. Each critical source file
must independently reach its minimum in `local_app/tool/quality_budgets.json`:
finance engine 90%, exact money parsing 95%, import validation 90%, database
(including migrations, restore and sync metadata) 80%, backup/import 85%,
authentication/update verification 90%. Missing files or zero executable
lines fail; a high aggregate cannot conceal an untested critical file.
Duplicate LCOV records merge by source and line rather than inflating totals.

These are acceptance targets, not measured claims about the current branch.
Deferred CI may reveal missing coverage. Add meaningful failure/boundary tests
before release; do not lower a target merely to turn CI green. Line coverage
does not prove financial correctness, security, branch coverage or Android
behavior. Device, migration and recovery acceptance remain separate gates.

Run from `local_app`:

```sh
flutter test --coverage --reporter expanded
python3 tool/quality_gates.py coverage coverage/lcov.info
```

## Size

Initial absolute ceilings are 250 MiB for the CI debug APK and 100 MiB for
each unsigned release APK/AAB. Uncompressed native libraries are additionally
limited to 150 MiB per ABI for debug and 60 MiB per ABI for release. ABI
totals count all libraries, including Flutter and native database dependencies.
Both APK and bundle module paths are supported.

These are conservative, uncalibrated ceilings, not claimed historical
baselines or download-size estimates. JSON reports retain total archive
bytes, every native library and per-ABI totals so reviewed builds can be
compared. On the first successful deferred build, review actual size and
tighten ceilings with justified headroom. Any budget increase requires a
reviewed source change explaining the dependency/feature and measured cost.
Signing remains isolated; size checks run before signing and publish no APK.

For unexpected release growth, use Flutter's size analysis on a trusted
build runner, then compare the generated analysis in DevTools:

```sh
flutter build apk --release --analyze-size --target-platform=android-arm64
```

Do not compare debug and release sizes or different ABI combinations.
Official references:
[Flutter app size](https://docs.flutter.dev/perf/app-size),
[DevTools size analysis](https://docs.flutter.dev/tools/devtools/app-size),
[Flutter testing](https://docs.flutter.dev/testing/overview).

Gate regression tests: `python3 -m unittest discover -s local_app/tool -p 'test_*.py'`.
They use synthetic LCOV and ZIP files to check threshold boundaries, missing
data, duplicate records, malformed input and uncompressed native growth.
