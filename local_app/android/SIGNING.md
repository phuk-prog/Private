# Android release signing

Money Calendar uses one permanent Android signing identity for the current visible 0.0.6 release line and future installable updates. The package ID and signing identity must stay stable so a signed APK can update the installed app without losing local data.

Signing material must never be committed to this repository.

GitHub Actions recognises these protected repository/environment secrets:

- ANDROID_KEYSTORE_B64 — base64 of the release .jks file.
- ANDROID_KEYSTORE_PASSWORD
- ANDROID_KEY_ALIAS
- ANDROID_KEY_PASSWORD

Every successful same-repository CI build creates a real release APK/AAB, assigns the GitHub Actions run number as the Android versionCode, then passes the exact verified unsigned candidate to the protected `release-signing` environment. The signing job verifies the permanent signer fingerprint before uploading the trusted signed artifact. Pull requests from another repository/fork never receive the signing input or signing secrets.

The visible version is synchronized with pubspec.yaml and CI; change it only through the release-identity process. The committed Flutter package build number (+5) is the local/non-CI fallback only; CI overrides the Android build number with its monotonically increasing workflow run number so each new build can be recognised as newer by Money Calendar's update verifier.

If protected signing secrets or environment approval are unavailable, the release job must fail/stop rather than label an unsigned or differently signed APK as an official Money Calendar release.

Before treating an APK as a release, verify the workflow build information reports the protected release signing identity and retain a secure offline backup of the release keystore and its credentials. Losing the release key prevents normal signed updates to the installed app.

The final downloadable APK filename inside the release artifact is `money Calendar.apk`.
