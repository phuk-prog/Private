# Android release signing

Money Calendar uses one permanent Android signing identity for the current 0.05 / build 5 release line and all future installable updates. Future releases must keep this same signing identity so signed APK updates can install in place without losing local app data.

Signing material must never be committed to this repository.

GitHub Actions recognises these repository/environment secrets:

- ANDROID_KEYSTORE_B64 — base64 of the release .jks file.
- ANDROID_KEYSTORE_PASSWORD
- ANDROID_KEY_ALIAS
- ANDROID_KEY_PASSWORD

When all four are present, CI builds the protected signed release APK. CI verifies the release signer against the pinned public certificate fingerprint before publishing an official artifact.

If any protected signing secret is unavailable, CI may produce a debug build for verification, but it must not publish that build as an official Money Calendar release.

Before treating an APK as a release, verify the workflow build information reports the protected release signing identity and retain a secure offline backup of the release keystore and its credentials. Losing the release key prevents normal signed updates to the installed app.

Visible release versioning advances together with Android versionCode: 0.03 uses build code 3, 0.04 uses build code 4, 0.05 uses build code 5, and so on.
