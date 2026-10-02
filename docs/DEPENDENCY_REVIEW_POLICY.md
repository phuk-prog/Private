# Money Calendar — Dependency Review Policy

Last reviewed: 27 September 2026

Money Calendar is a local-first financial app. Dependency changes are therefore treated as supply-chain changes, not routine housekeeping.

## Review priority

1. Security advisories, withdrawn releases and platform security fixes are reviewed first.
2. Direct production dependencies are reviewed one at a time with the relevant regression tests and permission/native-output checks.
3. Routine version churn is lower priority and must not be allowed to obscure security fixes or change financial behaviour silently.
4. Major upgrades are always deliberate. Never accept a major dependency upgrade only because Dependabot opened it.
5. Keep exact direct pins plus the committed lockfile. Any lockfile change must be explained by the intended dependency change.
6. New native code, permissions, network capability or background execution requires explicit review for privacy, security and release impact.

Dependabot remains a discovery mechanism. It does not replace review, vulnerability assessment, import/database compatibility checks or release verification. GitHub documents that security updates are distinct from normal version-update filtering/scheduling; Money Calendar therefore keeps security triage separate from routine package maintenance.

## Direct dependency justification

| Dependency | Current role | Why direct | Main risk / removal condition |
| --- | --- | --- | --- |
| `flutter` | Application UI/runtime | Core framework | Upgrade only with full widget/Android regression coverage. |
| `sqlite3` 3.6.0 | Encrypted SQLite access using the sqlite3mc hook | Core local financial database | Native provenance, encryption compatibility, migration/backup/restore and Android build output must be rechecked on every upgrade. |
| `path_provider` 2.1.6 | App-private database, backup and diagnostics paths | Platform-safe filesystem locations | Remove only if Flutter/platform APIs provide the same stable private paths. |
| `file_picker` 13.1.0 | User-selected import, backup/export and APK files | Storage Access Framework style user choice without broad storage permission | Reassess if equivalent platform channels reduce native/package surface. |
| `excel_plus` 2.22.0 | Legacy Excel import | Required only for workbook migration/import | High-risk parser input. Keep adversarial fixtures/resource limits; remove if Excel import is retired. |
| `archive` 4.3.0 | XLSX ZIP/container inspection and resource-limit enforcement | Needed to inspect workbook containers before parsing | Remove if the Excel parser exposes equivalent safe bounded inspection or Excel import is retired. |
| `crypto` 3.0.6 | SHA/checksum and legacy cryptographic compatibility helpers | Small audited primitive dependency used by backup/security paths | Reassess when all legacy/hash call sites can use one reviewed crypto implementation. |
| `cryptography` 2.9.0 | Argon2id PIN verifier | Provides the approved password-hardening primitive | Security-sensitive; review algorithm/API changes and verifier compatibility before upgrade. |
| `open_filex` 4.7.0 | Current verified-APK installer handoff | Temporary compatibility path | Preferred removal candidate: replace with the existing native Android update channel when verified safe (S14-05). |
| `flutter_secure_storage` 11.2.0 | Database key, PIN verifier and security state in OS-protected storage | Required for secrets that must not live in the finance database | Recheck Android keystore behaviour, migration and failure modes on upgrade. |
| `local_auth` 3.0.2 | Optional biometric unlock | Standard Flutter bridge to platform biometrics | PIN must remain fallback; no financial data may be exposed before authentication. |
| `url_launcher` 6.3.2 | Explicit user-initiated external update/help navigation | Current cross-platform handoff | Remove if update/help navigation moves entirely to reviewed native/platform APIs. |
| `flutter_test` | Unit/widget test framework | Core Flutter test SDK | Development-only. |
| `flutter_lints` 6.0.0 | Static-analysis rules | Keeps source checks deterministic and reviewable | Development-only; lint changes require source cleanup rather than blanket suppression. |

## Required review for a dependency change

At minimum, inspect the manifest/lockfile diff and upstream release/security notes. For packages touching native code, storage, cryptography, parsing or installation, also inspect permissions/native artifacts and run the focused tests for that area. Excel parser changes require malformed/adversarial workbook fixtures. sqlite3/sqlite3mc changes require encrypted open/migrate/backup/restore compatibility. Authentication/storage changes require failure-path tests. Installer changes require package/signature/version verification.

If a dependency is no longer necessary, prefer removal over passive retention.
