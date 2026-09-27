# Release Version Source of Truth

`local_app/version.json` is the only file that should be edited when changing the Money Calendar release identity.

It defines the display version, Flutter semantic version, Android build code and Android package ID. Run:

```bash
cd local_app
dart run tool/sync_version.dart
```

The generator updates `pubspec.yaml`, `lib/app/app_metadata.dart` and `android/app/build.gradle.kts`. CI runs the same tool with `--check` and fails if those generated declarations drift from the manifest.

Database schema versions are intentionally separate because a database migration does not always imply an app release version change.
