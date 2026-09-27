# Money Calendar — Canonical Current Context

This is the single current handoff document for Money Calendar. Historical branch/version notes are intentionally omitted. GitHub `main` is the code source of truth.

## Canonical source and current release
- Private GitHub repo: `phuk-prog/Private`
- Canonical branch: `main`
- Flutter app source: `local_app/`
- Android package id: `uk.local.moneycalendar.money_calendar`
- Current visible app version: **0.05**
- Current Android versionCode/build code: **5**
- Flutter package version: `0.0.5+5`
- Version source of truth for the UI: `local_app/lib/app/app_metadata.dart`
- Android CI/build workflow: `.github/workflows/local-only-build.yml`
- Flutter dependency resolution is pinned by the committed `local_app/pubspec.lock`; CI must use it without rewriting it.
- Approved full-audit roadmap: `docs/MONEY_CALENDAR_APPROVED_ROADMAP.md` (approved/planned work; it is not a claim that every item is already implemented).
- Future installable releases advance together: **0.06/build 6, 0.07/build 7, 0.08/build 8, ...**
- Obsolete branch labels may still exist remotely, but they are not development sources. Use `main` only.

## Product goal
Money Calendar is a practical local-first personal-finance app that replaces the user's Excel money calendar while preserving financial correctness, privacy, recoverability and clear day-by-day planning.

Priority order:
1. Security/privacy
2. Financial correctness/data safety
3. Usability/accessibility
4. Reliability/maintainability
5. Performance
6. Delivery speed

## Privacy and networking policy
- Core/manual finance use must work fully offline.
- The encrypted local SQLite database is the authoritative working store.
- No ads, analytics, telemetry or hidden remote services.
- Financial records, workbook data, PINs, bank credentials, signing secrets and encryption keys must never be committed to GitHub or sent to build/development infrastructure.
- The Android app currently requests no general `INTERNET` permission. CI fails if unapproved networking/telemetry code appears.
- Network access may be added only for an explicitly approved, visible optional feature such as same-Wi-Fi sync, encrypted online sync, connected banking or app updates. It must never become required for normal finance use.
- Manual import/export and encrypted backup/restore remain available as fallbacks.

## Current sync/banking status
- Direct same-Wi-Fi Money Calendar sync is **approved but not yet network-enabled in the current build**.
- The local sync engine now includes causal version vectors, stable UID relationships, an idempotent journal, atomic apply/conflict handling, per-peer acknowledgements/tombstone retention, capability negotiation and deterministic two-database simulations.
- A secure pairing core now uses a persistent Ed25519 installation identity, short-lived high-entropy invitations, mutual signed proof, replay-resistant one-use sessions and explicit peer revocation/re-pairing. The PIN, database key and Recovery Backup passphrase are never sync secrets.
- Discovery and secure session transport are separate interfaces. Android 17+ should prefer the NsdManager system service picker over broad LAN permission where practical. Real NSD/QR/session transport remains deferred to final Work/device verification; the Android manifest still carries no general network permission.
- Sync is foreground-only by policy with bounded timeouts/backoff. Settings can show peer trust/fingerprint/status and Forget device, but Sync now must not claim success until the reviewed transport is integrated.
- The sync engine remains transport-independent so an optional encrypted online relay can be added later. See `docs/SAME_WIFI_SYNC_ARCHITECTURE.md`.
- Read-only connected banking is an approved optional direction/foundation. Manual and connected accounts must coexist.
- The first live bank connection remains read-only: balances, transactions and supported recurring-payment information; payment initiation is deferred.
- Never collect or store the user's bank password or bank PIN. Provider/bank authorization must use the regulated provider flow.
- Bank/cloud sync is not live in the current build.

## Security and app lock
- Local 4- or 6-digit numeric PIN.
- New PIN verifiers use Argon2id.
- Legacy salted-SHA256 PIN verifiers have a one-time migration path.
- PIN verifier and failed-attempt throttling state live in secure system storage rather than ordinary financial data.
- Repeated wrong PIN attempts use persistent increasing retry delays.
- PIN-enabled startup fails closed when the secure verifier is unavailable.
- Optional biometric unlock is supported where the device supports it; the PIN remains the fallback.
- App lifecycle locking supports immediate/background timeout behaviour.
- Optional screenshot/recent-app privacy protection is available.
- The encrypted database key is generated securely and kept in OS secure storage.

## Backups and recovery
- Safety Backups remain encrypted with the installation key and are intended for recovery inside the installation.
- Automatic Safety Backup is optional and off by default; the user controls its frequency.
- Recovery Backups are encrypted with a user-supplied passphrase and are intended to survive reinstall/device transfer.
- Restore shows a preview first.
- Destructive restore/import/reset/update operations create a Safety Backup first where applicable.
- Restore/import failure must attempt rollback rather than leave partial financial data.
- Backup or restore must never silently create an unprotected plaintext finance database.

## Android signing and updates
- Money Calendar now has a permanent Android signing identity for official releases.
- The private keystore and passwords must never be committed.
- CI consumes signing material only through protected GitHub secrets.
- CI verifies the official release signer against the pinned public certificate fingerprint before publishing an official artifact.
- If protected signing secrets are unavailable, CI may build for verification but must not publish that debug build as an official Money Calendar release.
- Keep the Android package id and signing identity stable so future APKs can update in place without losing local data.
- The app's manual Android updater verifies package identity, signer and a newer build code before opening the selected APK.

## Core financial invariants
These must not change silently.
- Latest valid balance anchor is the source of truth.
- Sum events strictly after the anchor date; do not double-count events on an anchor date.
- A balance anchor inside a displayed period resets the running balance on that date.
- Every 4 weeks means exactly 28 days and requires an explicit known/anchor payment date.
- Include every generated 4-week occurrence, including two occurrences in one calendar month.
- Monthly day 31 means the last calendar day before applying any working-day adjustment.
- Working-day adjustments may cross month boundaries.
- `first_working_day` begins at day 1 and moves forward.
- Previous/next working-day rules may cross month boundaries.
- Debt repayments must never exceed the remaining debt; the final projected payment is capped.
- Balance corrections are reconciliation/reset events, not income or spending.
- Cash/available-cash reconciliation and liability/debt reconciliation must not double-count the same liability against Calendar cash.
- Month-based schedules preserve an immutable anchor day. Short months may clamp 29/30/31 temporarily, but later months return to the original anchor when that day exists.
- Debt projections require an explicit as-of date. An unrecorded payment due today remains planned; the pure finance engine does not read the device wall clock internally.
- A same-day bank balance correction keeps unmatched date-only recurring/debt items due after the snapshot, while later booked bank movements are applied using provider time/sync ordering.
- A booked bank transaction matched to a recurring occurrence suppresses that occurrence even after recurring history is frozen, edited or the live rule is deleted.
- Once debt financial history exists, the opening balance is not rewritten as a current balance. Current lender balances use dated debt balance corrections.
- Automatic connected-cash correction requires a complete snapshot of the active connected-cash scope and fails closed on partial/mixed scope.
- Persisted directed amounts must agree with their Money in/out direction, and debt repayment/change amounts must be positive. Live integrity and backup/restore validation reject contradictory financial amount semantics.
- Interactive money-entry paths use exact decimal-to-minor-unit parsing (`local_app/lib/finance/financial_input.dart`) rather than binary floating-point conversion. Values with too many fractional digits are rejected rather than silently rounded. The legacy Excel importer remains unchanged until the approved Import Centre migration work.

## Calendar and planning
- Calendar is the primary screen.
- Monday–Sunday day columns.
- Month navigation and current-month/today indication.
- Calendar supports pinch zoom/pan with accessible zoom out/in, Fit and Reset controls. Normal scale keeps the full seven-day week visible; higher zoom levels progressively reveal event names and amounts.
- Calendar day cells show compact event-count indicators, future days are subtly differentiated, Today recentres the current month/day, and long-press exposes Money out, Money in, Balance check and Open day quick actions.
- Day cells expose combined accessibility semantics including date, end-of-day balance, event count, low-balance state and balance-check state.
- Opening balance above the calendar and closing balance below it.
- Every visible day shows its end-of-day balance directly in the day cell.
- Opening a day explains how its end balance was reached: starting balance, each money-in/out/debt/one-off/recurring/balance-reset item, net movement and ending balance.
- Low-balance styling must not hide the day total.
- Low-balance threshold is configurable in Settings.
- Forecast and Activity are Calendar-area views rather than extra bottom-navigation destinations.
- Forecast uses the same finance engine and supports rolling 1/3/6/12-month views, projected cash, money in/out, net movement, low-balance information, graph and upcoming items.
- Activity provides chronological transaction/planning history and keeps balance corrections separate from income/spending totals.

## Recurring payments
- Add/edit/delete/pause/resume/duplicate recurring items.
- Frequencies include weekly, every 2 weeks, monthly, every 4 weeks, quarterly, yearly and custom.
- Custom intervals support days/weeks/months.
- Non-monthly schedules use an explicit known/first payment date.
- Recurring items explicitly represent Money in or Money out; users enter positive amounts and the app applies direction/sign.
- Working-day rule is configurable.
- Historical/preserved occurrences must not be silently rewritten by later schedule edits.

## Migration/failure fixture coverage
- Real SQLite migration fixtures cover every supported schema version v1 through v8 into the current schema.
- Failure tests cover mid-chain migration rollback, corrupt source rejection, atomic write rollback and late restore rollback. True disk exhaustion/process-death I/O remains a device-level integration test requirement.
- Coverage and limitations are documented in `docs/MIGRATION_FAILURE_FIXTURES.md`.

## Migration rollback retention
- A verified pre-migration rollback snapshot is retained through migration and the first usable frame, then removed only after the current database passes the post-startup health gate.
- Failed/unhealthy startup leaves the rollback snapshot untouched. The policy is documented in `docs/MIGRATION_ROLLBACK_RETENTION.md`.

## Migration validation
- Every schema migration validates the source before rollback-snapshot creation and validates the resulting current schema before startup accepts it.
- A failed post-migration validation falls through the verified rollback-snapshot recovery path; a failed pre-migration validation leaves the source untouched.
- The contract is documented in `docs/DATABASE_MIGRATION_VALIDATION.md`.

## Database startup worker
- Encrypted database open/migration/full financial snapshot loading is prepared on a dedicated Dart isolate before the UI opens the already-current database.
- Native SQLite handles never cross isolates; the worker closes its connection and returns only the financial snapshot/schema result.
- The UI adopts that prepared snapshot so startup does not immediately perform a second full financial load.
- Interactive writes are still synchronous for now; moving all ongoing persistence behind one controlled writer remains a separate approved follow-up. See `docs/DATABASE_WORKER_ARCHITECTURE.md`.

## SQLite runtime profile
- The live database uses an explicit conservative sqlite3mc profile after successful key unlock: foreign keys on, 5-second busy timeout, DELETE rollback journal, synchronous EXTRA, temp storage in memory and normal locking.
- WAL remains deliberately disabled until encrypted backup/migration/crash-recovery evidence supports changing it. The contract is documented in `docs/SQLITE_RUNTIME_PROFILE.md`.

## Database relational integrity
- Schema 9 enforces live account/debt references with migration-safe SQLite guard triggers and supporting indexes, and includes the same semantic checks in migration, backup verification, restore and live integrity reporting.
- Historical provenance references that must survive rule/operational-row deletion are intentionally not strict live foreign keys. The policy is documented in `docs/DATABASE_RELATIONAL_INTEGRITY.md`.

## UK bank holidays
- UK bank holidays are offline and versioned. Stable regional rules are corrected by the GOV.UK-validated exception dataset through published year 2028, with local custom holidays layered on top.
- Scotland includes Good Friday but not Easter Monday; exceptional holidays such as the 2022 Jubilee/state funeral, 2023 Coronation and Scotland's 15 June 2026 World Cup holiday are explicit data.
- Years beyond the published horizon use baseline rules but are not treated as authoritative for unknown future one-off holidays. See `docs/UK_BANK_HOLIDAY_DATASET.md`.

## Accounts, balances and debts
- Balance checks use persistent account definitions rather than recreating account types every time.
- Saved accounts distinguish available cash from liabilities.
- Credit/liability amounts are treated as money owed and must not reduce Calendar available cash twice.
- Balance checks show available cash, liabilities and net position separately.
- Debt tracking includes recorded actual payments, future projections, extra payments and explicit balance corrections.
- Scheduled past debt payments are not automatically assumed paid unless recorded.
- Debt payoff timing is an estimate and must not imply unmodelled interest/fees are included.

## UI and appearance
- Five primary navigation destinations remain: Calendar, Recurring, Balance, Debts, Settings.
- Settings remains a lightweight category-button home screen.
- The app includes 16 selectable themed layouts with miniature demo-data previews.
- Themes may change palette, navigation placement, shapes, spacing and calendar presentation while preserving every feature and financial invariant.
- Most themes are phone-first; two are wide/landscape-focused.
- Each visible Calendar day must retain a clearly readable end-of-day balance regardless of theme.
- Accessibility takes priority over decoration: support readable contrast, large text, semantics, focus/keyboard behaviour, adequate touch targets and reduced motion.

## Settings current policy
- Appearance & display
- Calendar & planning
- Security & privacy
- Backup & sync
- Updates
- Data & history
- Help, diagnostics & about
- Version labels must read from `appDisplayVersion` rather than hard-coded version strings.
- The Settings Wi-Fi area should describe same-Wi-Fi sync as approved but not currently enabled, not as permanently prohibited.

## Security and recovery current policy
- New installs start with Android screen privacy enabled; users may explicitly opt out. Existing installations retain their stored choice.
- Newly created or changed app-lock PINs are six digits. Existing four-digit PINs remain usable until successfully authenticated/changed; a successful legacy SHA-256 verifier authentication upgrades it to Argon2id.
- Portable Recovery Backups use versioned crypto profile v1: sqlite3mc `chacha20`, legacy mode `0`, PBKDF2-SHA256 with `kdf_iter=64007`, plaintext header `0`, and authentication checking enabled.
- New Recovery Backup passphrases require 15 to 256 characters without composition rules. Unversioned older backups using the former eight-character minimum remain restorable through the compatibility path.
- The detailed compatibility contract is documented in `docs/RECOVERY_BACKUP_CRYPTO_PROFILE.md`.
- `REQUEST_INSTALL_PACKAGES` remains release-only for the current verified local-APK installer handoff; debug builds must not contain it. Reassess/remove it whenever the update/distribution architecture changes. The decision is documented in `docs/ANDROID_UPDATE_INSTALL_PERMISSION.md`.

## Build and release checks
Before handing over an Android APK:
- Re-check `main` head and current CI state.
- The committed `local_app/pubspec.lock` must exist and CI must resolve dependencies with `flutter pub get --enforce-lockfile` without modifying it.
- Flutter static analysis must pass.
- Unit/widget tests must pass.
- Android build must succeed.
- Keep package id unchanged.
- Verify the release manifest contains no unapproved network permission.
- Verify no signing-key material/secrets are committed.
- Verify official release signing identity/fingerprint before publishing an official artifact.
- Confirm the artifact exists and corresponds to the intended version/build.

## Development workflow
- Inspect current `main` code before changing it; do not rely on remembered snippets.
- Keep changes small, coherent and reversible where practical.
- For financial-rule or stored-data changes, document user-visible effects, use migrations where required and add invariant/boundary tests.
- For significant UI redesigns, review representative visuals/flows before scaling the change.
- Keep unrelated work out of the active change and maintain a short prioritized backlog.
- Keep `docs/MONEY_CALENDAR_APPROVED_ROADMAP.md` aligned with approved decisions; move items into current-state documentation only after implementation and verification.
- After tool/network/stream errors, re-check remote state before retrying writes.
- GitHub `main` protection remains an external administration blocker because the connected integration cannot administer branch protection/rulesets. Track it in `docs/EXTERNAL_ADMIN_BLOCKERS.md`; do not treat the audit as fully complete until it is configured and verified.

## Current version source
`local_app/lib/app/app_metadata.dart` is the UI-facing version source and currently declares:

```dart
const String appDisplayVersion = '0.05';
const int androidBuildCode = 5;
const String androidPackageId = 'uk.local.moneycalendar.money_calendar';
const int currentDatabaseSchemaVersion = 9;
```

Future visible release numbering should remain the simple sequence requested by the user: **0.01 → 0.02 → 0.03 → 0.04 → 0.05 → 0.06 ...**, with the Android build code incrementing alongside it.
