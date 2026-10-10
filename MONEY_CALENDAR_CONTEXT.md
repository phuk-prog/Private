# Money Calendar — Canonical Current Context

This is the current handoff document for Money Calendar. GitHub is authoritative; verify live refs, PR status and exact-SHA CI evidence at each continuation. Historical reports are not current instructions.

## Canonical source and current release
- Private GitHub repo: `phuk-prog/Private`
- Development branch: `audit-implementation-source-only` while its development PR remains open.
- Baseline branch: `main`. Develop through a non-main branch and pull request, not direct main writes.
- Development PR at the 2 October 2026 check: [#23](https://github.com/phuk-prog/Private/pull/23), open and draft. Resolve its live state before continuing; after it merges, resolve or create the next development PR rather than continuing against a closed PR.
- Merge policy authorized by the user on 2 October 2026: automatically merge the authorized update after the exact current PR head passes all required CI/build/signing/delivery gates. No second merge-approval prompt is needed for that update. Failed, cancelled, pending, stale-SHA or missing evidence does not authorize a merge. No force-push, skipped tests or changes to the permanent signing identity.
- Flutter app source: `local_app/`
- Android package id: `uk.local.moneycalendar.money_calendar`
- Latest confirmed successful signed CI output at the 2 October 2026 check: **0.06**, Android build code **795**, source SHA `c21e579142c84c672ce1c0e86640b11c16507c43`, [run #795](https://github.com/phuk-prog/Private/actions/runs/36935562446). Analysis, tests, coverage, release APK/AAB builds and protected signing succeeded. This is not evidence that the APK is installed on the user's device.
- Signed artifact: `money-calendar-android-0.06-build795-c21e579142c84c672ce1c0e86640b11c16507c43-release`, artifact ID `11198886187`, confirmed unexpired. APK basename must remain exactly `money Calendar.apk`.
- APK signing logs confirm one signer and SHA-256 `f947892a5ae8d061f3b064f15af5c9db58ced07200a82dfad62586f3e25aeac7`, matching the independent workflow pin; strict AAB verification succeeded.
- The authorized calendar update selects **0.07** as the next release candidate. It is not delivered until its exact-source CI/build/signing/delivery checks succeed. Failed/cancelled/incomplete retries reuse **0.07**.
- Local/source fallback package identity is `0.0.7+753`. Trusted CI keeps the visible candidate version at **0.07** and assigns the GitHub Actions run number only to the monotonic Android versionCode/build code.
- Flutter package version: `0.0.7+753` (source release 7 / fallback build 753).
- Version source of truth for the UI: `local_app/lib/app/app_metadata.dart`
- Android CI/build workflow: `.github/workflows/local-only-build.yml`
- Flutter dependency resolution is pinned by the committed `local_app/pubspec.lock`; CI must use it without rewriting it.
- Approved full-audit roadmap: `docs/MONEY_CALENDAR_APPROVED_ROADMAP.md` (approved/planned work; it is not a claim that every item is already implemented).
- Visible release numbers advance only after verified successful signed APK delivery. GitHub run numbers are internal build/versionCode values and must never become the visible app version.
- Do not assume a branch is obsolete from its name: resolve the live PR head. PR #23's development branch was 509 commits ahead of `main`, with no commits behind and no merge conflict at the 2 October 2026 pre-correction check. These are historical snapshot counts, not permanent current values.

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
- Core finance remains fully usable offline. The user has explicitly approved tightly scoped Internet access for visible optional features: app updates and read-only connected banking, plus local-network access for same-Wi-Fi device sync.
- No ads, analytics, telemetry, background tracking or unrelated remote services are approved.
- Do not add `INTERNET`/local-network permissions merely for placeholders. Add each permission only in the same coherent change that lands its working transport and update CI allowlists at the same time.
- Manual import/export, manual verified-APK install and encrypted backup/restore remain available as fallbacks.

## Current sync/banking/update decisions
- Settings separates **Backup & recovery**, **Connections**, and **Updates** so backup, device/bank connections and software installation are not mixed together.
- Direct same-Wi-Fi Money Calendar sync is approved. Pairing uses a QR code or one-time code, explicit device/fingerprint confirmation, authenticated encryption, Forget/Re-pair, and same-network operation. Initial sync is foreground/open-app only with **Sync now**; no always-on background service.
- The sync engine remains transport-independent. Incoming financial changes require causal/conflict handling, verified Safety Backup and atomic validation before live apply; unresolved concurrent financial edits must never be silently overwritten.
- Connected banking is provider-independent with **Moneyhub as the first provider target**. It is permanently read-only for this scope: balances/transactions may be read, but Money Calendar must not initiate payments, transfers or bank-side changes.
- Banking refreshes on app open and through an explicit **Refresh** action once a provider is connected. Reconciliation defaults to review-first; trusted automatic balance correction is opt-in only and retains provenance/audit history.
- Never collect or store the user's bank password or bank PIN. Regulated provider authorization is required. Provider client credentials/secrets must not be embedded in the APK or repository.
- The approved update flow is **Check for update → show version/release notes → download → verify package/signer/version/checksum/channel metadata → verified Safety Backup → Install**. Manual APK selection remains an Advanced fallback.
- The repository is private, so automatic update download requires a deliberately configured signed release feed/host; a GitHub token must never be embedded in the APK. Until that endpoint exists, the existing authenticated browser/manual APK path remains the safe fallback.
- Live network transports are not yet enabled in the current build; do not display action buttons that cannot complete their advertised operation.

## Security and app lock
- Existing 4- or 6-digit numeric PINs remain valid for unlock; new or changed PINs require 6 digits.
- New PIN verifiers use Argon2id, and a successfully used legacy salted-SHA256 verifier is immediately upgraded to Argon2id.
- Legacy salted-SHA256 PIN verifiers have a one-time migration path.
- PIN verifier and failed-attempt throttling state live in secure system storage rather than ordinary financial data.
- Repeated wrong PIN attempts use persistent increasing retry delays.
- PIN-enabled startup fails closed when the secure verifier is unavailable.
- Optional biometric unlock is supported where the device supports it; the PIN remains the fallback.
- App lifecycle locking supports immediate/background timeout behaviour.
- Screenshot/recent-app privacy protection is enabled by default for new installs and may be explicitly disabled by the user.
- The encrypted database key is generated securely and kept in OS secure storage.

## Backups and recovery
- The live SQLite connection uses an explicit conservative runtime profile: foreign keys enabled, 5-second busy timeout, DELETE rollback journal and synchronous EXTRA. WAL remains disabled until encrypted backup/migration/crash-recovery testing proves a change is safer.
- Safety Backups remain encrypted with the installation key and are intended for recovery inside the installation.
- Automatic Safety Backup is optional and off by default; the user controls its frequency.
- On the audit development branch, automatic Safety Backups first check live SQLite integrity, declared foreign keys and debt/account reference integrity. Broken references stop the automatic copy before retention runs; legacy balance entries with no account ID remain supported. Created backups independently use the same reference checks. This does not yet validate every financial-domain invariant.
- Recovery Backups are encrypted with a user-supplied passphrase and are intended to survive reinstall/device transfer.
- Recovery Backup encryption profile v1 explicitly pins sqlite3mc ChaCha20-Poly1305, PBKDF2-SHA256 with 64,007 iterations, non-legacy mode and a fully encrypted header. New backups require a passphrase of at least 15 characters; older 8-character-minimum backups remain readable.
- Restore shows a preview first.
- Destructive restore/import/reset/update operations create a Safety Backup first where applicable.
- Restore/import failure must attempt rollback rather than leave partial financial data.
- Backup or restore must never silently create an unprotected plaintext finance database.

## Android signing and updates
- Money Calendar now has a permanent Android signing identity for official releases.
- The private keystore and passwords must never be committed.
- CI consumes signing material only through the protected `release-signing` environment.
- Every successful same-repository CI build creates a real release APK/AAB, uses the workflow run number as Android versionCode, signs the exact verified candidate with the permanent release identity, and uploads a downloadable trusted release artifact.
- Pull requests from another repository/fork never receive release signing material.
- CI verifies the official release signer against the pinned public certificate fingerprint before publishing the signed artifact.
- If protected signing is unavailable, the signing/release job must stop rather than publish an unsigned or differently signed APK as official.
- Keep the Android package id and signing identity stable so future APKs can update in place without losing local data.
- The app's manual Android updater verifies package identity, signer and compares the candidate versionCode with the actually installed package versionCode before opening the selected APK.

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
- Interactive money-entry paths use exact decimal-to-minor-unit parsing (`local_app/lib/finance/financial_input.dart`) rather than binary floating-point conversion. Values with too many fractional digits are rejected rather than silently rounded. The importer has separate input/resource validation; inspect the current implementation before changing compatibility behavior.

## Calendar and planning
- Calendar is the primary screen.
- Calendar keeps Monday–Sunday as the logical week order.
- The phone Calendar no longer uses zoom controls, pinch zoom or panning. When all seven day columns remain comfortably readable, show all seven; otherwise keep a minimum readable day-column width and allow simple horizontal left/right scrolling.
- The weekday header scrolls horizontally with the matching day columns so labels stay aligned. Weekday labels use the dark day-total/header treatment with high-contrast text. The authorized update places weekdays immediately below the pinned calendar selector; this is implemented in the candidate and awaits exact-SHA verification.
- The authorized candidate places the payment count in a small circle beside the date, shows **Adj** with its value, and labels the end-of-day amount **Balance**, with its value below. Implementation awaits exact-SHA CI/widget verification. Payment names and individual amounts remain in day details.
- Every visible day keeps its end-of-day balance directly in the day cell.
- Today uses a light-green cell background. A low-balance day uses a yellow border. When both apply, the light-green Today background and yellow low-balance border appear together without hiding the EOD balance.
- Phone day cells do not use a persistent selected-day colour. Wide layouts communicate the selected day through the adjacent day-details workspace instead.
- Calendar/Forecast/Activity use a compact segmented switch so the Calendar keeps more vertical space.
- Tapping the month/year title opens a direct month/year picker; previous/next month and Today controls remain available.
- Every phone layout must expose one primary Add action in the initial Calendar view. Presets that previously placed Add only in the closing-balance card instead expose it in the month bar.
- The authorized calendar candidate places **Monthly opening balance** and **Monthly closing balance** together beneath the calendar. Implementation awaits exact-SHA CI/widget verification.
- When no trusted opening balance exists, the monthly opening section provides a direct Add balance check action. Every phone preset retains its primary Add action before scrolling.
- Opening a day on phones keeps the existing Day breakdown dialog. Wide layouts keep the side-by-side day-details workspace.
- Long-press remains a shortcut for Money out, Money in, Balance check and Open day, but Money out, Money in and Balance check are also directly available in the normal day-details flow.
- Opening a day explains how its end balance was reached: starting balance, each money-in/out/debt/one-off/recurring/balance-reset item, net movement and ending balance.
- Low-balance styling must not hide the day total. The low-balance threshold is configured in Settings rather than duplicated on the Calendar page.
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

## Build and release checks
Before handing over an Android APK:
- Re-check the development PR, its exact current head, the target `main` head and active CI. Bind every test/build/delivery result to its exact source SHA; a prior run is not evidence for a newer commit.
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
- Use **£ Money Calendar Developer** as the control layer. Plugin instruction changes and app source/CI implementation are different evidence.
- Start with live repository/branch/HEAD/PR/CI checks, relevant source and learned regressions. Preserve unfinished work and read-only reference files.
- The current execution rule supersedes the September source-only/deferred-check instructions: run all available pre-GitHub fault-finding first, fix failures, recheck, then upload the authorized coherent changes to the verified development branch.
- Run plugin health/preflight, full-repository leftover scans, Python gates, formatting/analyzer and focused/surrounding/full Flutter tests when the runtime is available. Report unavailable checks honestly. This Work host has Python but no verified Dart/Flutter runtime; direct GitHub cloning is unavailable because host network access is restricted. The authenticated GitHub connector remains usable.
- Monitor the exact authorized CI run and SHA without tight polling: a full run takes about 12–14 minutes, so check once after about 3 minutes (fast format/analyzer failures) and then about every 5 minutes until it finishes. Report confirmed failures/fixes and continue routine in-scope recovery automatically. Do not stack equivalent builds.
- Actions minutes are billed on this private repository, and every push to the open PR starts a full ~13 minute build. Upload each coherent change as **one commit** (for example, one multi-file push) instead of one commit per file. A superseded run is cancelled, but the minutes it already used are still billed. Docs-only changes outside `local_app/**` and the workflow files do not start a build.
- Dependabot opens at most one grouped PR per ecosystem each month. Those PRs run the full CI but skip protected signing, because Dependabot cannot read the release-signing secrets.
- Once the exact current update passes its required checks and signed APK verification/delivery gates, merge its PR automatically under the user's 2 October 2026 instruction. Recheck head/base and CI immediately before merging and use an expected-head-SHA guard. If the head advances, revalidate the newer head. Do not directly edit main, force-push or weaken gates.
- After merging, verify the resulting main SHA and any post-merge CI. A merge does not prove the new main run passed. Re-resolve the development PR for subsequent work.
- [docs/MONEY_CALENDAR_AUDIT_STATE.json](docs/MONEY_CALENDAR_AUDIT_STATE.json) holds changing audit state. At the source snapshot checked on 2 October 2026 it records **39 not yet implemented / 99 not yet verified**, with 101 of the original 200 items recorded verified. These are recorded counters, not a fresh item-by-item audit. A green build does not close all remaining requirements, device acceptance or visual checks automatically.
- [docs/MONEY_CALENDAR_APPROVED_AUDIT_BACKLOG.md](docs/MONEY_CALENDAR_APPROVED_AUDIT_BACKLOG.md) preserves the approved audit specification and historical reconciliations. Older counts, source-only upload instructions, deferred-check claims and PR references are historical evidence, not current operating policy.
- Priority 0 modularisation planning remains in [docs/MONEY_CALENDAR_UPLOAD_EFFICIENCY_PLAN.md](docs/MONEY_CALENDAR_UPLOAD_EFFICIENCY_PLAN.md). Do not infer full completion from old source batches.
- Inspect the live affected code before changes. Keep changes coherent and reversible, preserve financial rules and migration/recovery safety, and use synthetic test data.
- Keep approved-but-pending calendar changes separate from implemented/verified behavior. Update the roadmap/current-state records only with evidence.
- After tool/network errors, verify remote state before retrying a write.

## Current version source
`local_app/lib/app/app_metadata.dart` is the UI-facing version source and currently declares:

```dart
const String appDisplayVersion = String.fromEnvironment(
  'MONEY_CALENDAR_VERSION_NAME',
  defaultValue: '0.0.0-dev',
);
const int appBuildCode = int.fromEnvironment(
  'MONEY_CALENDAR_BUILD_CODE',
  defaultValue: 0,
);
const String androidPackageId = 'uk.local.moneycalendar.money_calendar';
const int currentDatabaseSchemaVersion = 9;
```

Future visible release numbering remains the user-required sequence **0.01 → 0.02 → 0.03 → 0.04 → 0.05 → 0.06 ...**. A failed, cancelled or incomplete build does not consume a visible version; retries reuse the same candidate until a signed APK is verified and delivered.
