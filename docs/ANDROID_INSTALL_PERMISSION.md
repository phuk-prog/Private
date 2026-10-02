# Money Calendar — Android Installer Permission Reassessment

Last reviewed: 27 September 2026

## Current state

`android.permission.REQUEST_INSTALL_PACKAGES` is declared only in the Android **release** manifest. The normal/debug manifest does not request it, and CI explicitly rejects the permission from the CI debug APK.

The current private update flow is:

1. The user manually selects a downloaded APK.
2. Money Calendar verifies the APK package ID, signer certificate and that the build code is newer.
3. Money Calendar creates a verified Safety Backup.
4. The app explicitly hands the verified APK to Android's package installer.

The permission is therefore retained only for the current private side-load/update handoff. It is not used for background installation, silent installation, downloads, telemetry or general networking.

## Removal trigger

Remove `REQUEST_INSTALL_PACKAGES` as soon as the chosen distribution/update design no longer requires the app to request installation of locally selected APKs. In particular, reassess it when either:

- the verified installer handoff moves to an Android mechanism that does not require this permission;
- distribution moves to a managed/store channel that owns installation;
- `open_filex` is replaced by a native installer path and device testing shows the permission is unnecessary; or
- the selected distribution policy does not permit this capability.

## Acceptance before retaining it in a trusted release

Before each trusted release that still declares the permission:

- confirm it remains release-only;
- confirm the APK has no unapproved `INTERNET` permission;
- confirm package/signer/newer-version verification occurs before installer handoff;
- confirm a verified Safety Backup is created before handoff;
- confirm installation remains user-initiated and Android-controlled;
- confirm the chosen distribution channel/policy permits the permission.

This document does not treat retention as permanent approval. Final removal/retention depends on the distribution design and Android device verification.
