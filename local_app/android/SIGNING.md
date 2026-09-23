# Android release signing

Money Calendar 0.01 is a fresh-install Android line. The first protected release
signature used for 0.01 becomes the signing identity that future 0.02+ updates
must keep.

Signing material must never be committed to this repository.

GitHub Actions recognises these repository/environment secrets:

- ANDROID_KEYSTORE_B64 — base64 of the release .jks file.
- ANDROID_KEYSTORE_PASSWORD
- ANDROID_KEY_ALIAS
- ANDROID_KEY_PASSWORD

When all four are present, CI builds the protected signed release APK. When any
are missing, CI deliberately produces an installable development/debug APK
instead of inventing or committing a release key.

Before treating an APK as a release, verify the workflow build information says
Signing mode: protected-release-key and retain a secure offline backup of the
release keystore and its credentials. Losing the release key prevents normal
signed updates to the installed app.
