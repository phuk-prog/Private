# Section 16 — Updates, releases, signing & installation

Evidence reviewed: [android/app/build.gradle.kts](../../local_app/android/app/build.gradle.kts), [android/app/src/release/AndroidManifest.xml](../../local_app/android/app/src/release/AndroidManifest.xml), [lib/services/apk_update_verifier.dart](../../local_app/lib/services/apk_update_verifier.dart), [lib/features/settings/settings_tab.dart](../../local_app/lib/features/settings/settings_tab.dart), [lib/app/app_metadata.dart](../../local_app/lib/app/app_metadata.dart). Also [.github/workflows/local-only-build.yml](../../.github/workflows/local-only-build.yml) and [.github/dependabot.yml](../../.github/dependabot.yml).

- [x] S16-01 · **P0 — Never expose release-signing secrets to pull-request builds.** The current workflow runs on `pull_request` and uses repository release-signing secrets whenever present. Same-repository PR workflows can access repository secrets. PRs must always build unsigned/debug/test artifacts; release signing must be impossible outside a protected trusted release event.

  **S16-01 — Complete:** PR jobs build debug only; signing is gated to workflow_dispatch on main, and current PR CI skips both release jobs.
- [x] S16-02 · **P0 — Isolate signing from arbitrary Flutter/Gradle/build-hook execution.** The current `flutter build apk/appbundle --release` runs while keystore/password secrets are in the environment, so project/dependency/native build code executes in the same secret-bearing step. Build unsigned release artifacts first, then sign in a minimal isolated signing job/step that does not execute project build scripts.

  **S16-02 — Complete:** Unsigned builds and signing are separate jobs; the signing job has no checkout or project build execution.
- [ ] S16-03 · **P0 — Put signing keys in a protected release environment and protect `main`.** Require approved release events/branch or tag rules before environment secrets are exposed; the repository currently reports `main` as unprotected. No trusted signed artifact should be produced from an unreviewed mutable branch.

  **S16-03 — Partial:** Workflow names a release-signing environment, but configured protection/secrets are unverified and main remains unprotected.
- [ ] S16-04 · **P1 — Make Stable/Test update channels real security boundaries.** `update_channel` currently changes Settings text only; the APK verifier accepts any newer same-signed APK. Publish signed/verified channel metadata and refuse test builds when Stable is selected unless the user explicitly opts into the test channel.

  **S16-04 — Open / unverified:** Update channel remains a preference label without verified signed channel metadata enforcement.
- [ ] S16-05 · **P1 — Establish one release-version source of truth.** Version is manually duplicated across `pubspec.yaml`, `build.gradle.kts`, `app_metadata.dart`, workflow checks and artifact names. Generate/derive these from one version manifest and fail if generated files drift.

  **S16-05 — Open / unverified:** Version declarations remain duplicated across Dart, pubspec, Gradle and CI.
- [ ] S16-06 · **P1 — Publish a versioned signed release manifest.** Include package ID, versionName/versionCode, channel, minimum/maximum compatible database schema, signer fingerprint and APK SHA-256. The app’s update flow should display and validate this metadata before installation.

  **S16-06 — Partial:** Build-info includes checksums/signer identity; a versioned signed manifest consumed by the app is absent.
- [ ] S16-07 · **P1 — Add build provenance and SBOM attestation where the GitHub plan supports private-repo attestations.** Otherwise publish equivalent signed provenance/SBOM alongside the private release artifact. Verification must be part of the release/consumer procedure, not merely generated.

  **S16-07 — Partial (implementation uploaded; checks pending):** Unsigned release preparation now generates a deterministic CycloneDX SBOM from the exact committed lockfile, records its SHA-256 in build info, and carries the SBOM through the signing-only job alongside signed APK/AAB artifacts. A GitHub/private-repo attestation or equivalent signed provenance plus consumer verification procedure is still outstanding.
- [ ] S16-08 · **P1 — Move trusted releases out of ephemeral workflow artifacts.** Publish approved signed builds to a durable private release location/tag with release notes, checksums/provenance and clear distinction from CI/test artifacts; retain workflow artifacts only for review/testing.

  **S16-08 — Open / unverified:** Trusted outputs remain workflow artifacts rather than durable private releases.
- [ ] S16-09 · **P1 — Add post-update health confirmation and rollback/recovery policy.** On first launch after update, verify schema, database integrity and critical invariants before marking the update successful. Preserve the verified pre-update Safety/Recovery state and document what happens if the new build cannot start after a migration.

  **S16-09 — Partial:** Pre-update backups and startup markers exist; complete version-specific health confirmation and recovery/rollback policy remain.
- [ ] S16-10 · **P1 — Improve the update UX without silently adding Internet permission.** The current flow sends the user to the private GitHub Actions page, requires manual download, then manual file selection. Keep the current local verifier, but design a lower-friction signed-manifest/download path only after explicit approval for networking/privacy changes.

  **S16-10 — Open / unverified:** Update UX still opens GitHub Actions and uses manual local APK selection.
- [ ] S16-11 · **P1 — Show release notes and exact identity before install.** Display current → candidate version/build, channel, signer verification, checksum/provenance status, database-migration impact and user-visible changes before the final Android installer handoff.

  **S16-11 — Partial (implementation uploaded; checks pending):** The pre-install dialog now shows current → candidate version/build, package ID, the verified signer SHA-256, selected local channel and explicit warnings that signed channel metadata/release notes/schema-compatibility provenance are not yet published by the APK. Keep open until the signed release-manifest work can supply and verify those remaining fields.
- [ ] S16-12 · **P2 — Reassess release-only `REQUEST_INSTALL_PACKAGES` as part of the final distribution design.** Keep it only if the chosen private update flow genuinely needs it and the distribution policy permits it; otherwise use a safer Android-supported installation handoff.

  **S16-12 — Partial (implementation uploaded; checks pending):** The installer permission now has a documented least-privilege rationale and removal triggers tied to the final distribution/native-installer design. Keep open until Android/device testing and the final distribution policy determine whether it can be removed.
