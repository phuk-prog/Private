# Android Update Install Permission Decision

Date reviewed: 2026-09-26

## Decision

Keep `android.permission.REQUEST_INSTALL_PACKAGES` **release-only** while Money Calendar uses its current verified local-APK update flow.

Do not add the permission to debug/development builds.

## Why it is currently required

Money Calendar's update flow:
1. lets the user choose an APK locally,
2. verifies the Money Calendar package id,
3. verifies the candidate signing certificate matches the installed app,
4. requires a newer build code,
5. creates a Safety Backup,
6. hands the verified APK to Android's package installer.

For apps targeting Android versions above API 25, Android requires `REQUEST_INSTALL_PACKAGES` for an app to request package installation through the package installer. The user still controls whether Money Calendar is trusted as an install source.

Official Android references:
- https://developer.android.com/reference/android/content/pm/PackageManager#canRequestPackageInstalls()
- https://developer.android.com/reference/android/content/Intent#ACTION_INSTALL_PACKAGE

## Current containment

- The permission exists only in `android/app/src/release/AndroidManifest.xml`.
- The base manifest does not request it.
- CI fails if the debug APK contains it.
- Release verification fails if the intended release APK unexpectedly lacks it.
- The app does not request Internet permission for this update flow.
- Candidate APK identity and version are verified before installer handoff.

## Removal triggers

Remove `REQUEST_INSTALL_PACKAGES` when any approved update/distribution design no longer requires Money Calendar itself to request package installation, for example:
- distribution through a trusted store or managed installer,
- an Android-supported external installation handoff that does not require this permission,
- a future update architecture where another trusted component owns installation.

Reassess this decision whenever the update architecture, Android target SDK, distribution channel, or installer API changes.
