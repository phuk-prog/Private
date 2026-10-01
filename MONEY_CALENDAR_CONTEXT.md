# Money Calendar — Canonical Current Context

This is the single current handoff document for Money Calendar. Historical branch/version notes are intentionally omitted. GitHub `main` is the code source of truth.

## Canonical source and current release
- Private GitHub repo: `phuk-prog/Private`
- Canonical branch: `main`
- Flutter app source: `local_app/`
- Android package id: `uk.local.moneycalendar.money_calendar`
- Last verified delivered visible app version: **0.05** (signed APK build code **5**).
- Next release candidate visible version: **0.06**. Failed, cancelled or incomplete retries reuse **0.06** until a verified signed APK is delivered.
- Local/source fallback package identity is `0.0.6+753`. Trusted CI keeps the visible version at **0.06** and assigns the GitHub Actions run number only to the monotonic Android versionCode/build code.
- Flutter package version: `0.0.6+753` (source release 6 / fallback build 753).
- Version source of truth for the UI: `local_app/lib/app/app_metadata.dart`
- Android CI/build workflow: `.github/workflows/local-only-build.yml`
- Flutter dependency resolution is pinned by the committed `local_app/pubspec.lock`; CI must use it without rewriting it.
- Approved full-audit roadmap: `docs/MONEY_CALENDAR_APPROVED_ROADMAP.md` (approved/planned work; it is not a claim that every item is already implemented).
- Visible release numbers advance only after verified successful signed APK delivery. GitHub run numbers are internal build/versionCode values and must never become the visible app version.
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
- Interactive money-entry paths use exact decimal-to-minor-unit parsing (`local_app/lib/finance/financial_input.dart`) rather than binary floating-point conversion. Values with too many fractional digits are rejected rather than silently rounded. The legacy Excel importer remains unchanged until the approved Import Centre migration work.

## Calendar and planning
- Calendar is the primary screen.
- Calendar keeps Monday–Sunday as the logical week order.
- The phone Calendar no longer uses zoom controls, pinch zoom or panning. When all seven day columns remain comfortably readable, show all seven; otherwise keep a minimum readable day-column width and allow simple horizontal left/right scrolling.
- The weekday header scrolls horizontally with the matching day columns so labels always stay aligned. Weekday labels use the dark day-total/header treatment with high-contrast text.
- Calendar day cells prioritise the date, a small event-count indicator and the end-of-day balance. Payment names and individual amounts belong in the opened day details rather than being squeezed into the normal grid.
- Every visible day keeps its end-of-day balance directly in the day cell.
- Today uses a light-green cell background. A low-balance day uses a yellow border. When both apply, the light-green Today background and yellow low-balance border appear together without hiding the EOD balance.
- Phone day cells do not use a persistent selected-day colour. Wide layouts communicate the selected day through the adjacent day-details workspace instead.
- Calendar/Forecast/Activity use a compact segmented switch so the Calendar keeps more vertical space.
- Tapping the month/year title opens a direct month/year picker; previous/next month and Today controls remain available.
- Every phone layout must expose one primary Add action in the initial Calendar view. Presets that previously placed Add only in the closing-balance card instead expose it in the month bar.
- Opening and closing balance sections remain on the Calendar page but use a more compact phone presentation.
- When no trusted opening balance exists, the opening section provides a direct Add balance check action.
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
- Priority 0 is now the upload-efficiency/modularisation foundation in `docs/MONEY_CALENDAR_UPLOAD_EFFICIENCY_PLAN.md`: separate immutable audit specification from a small changing state file; then split Calendar, Settings, layout/design and oversized tests at stable boundaries; modularise database responsibilities only behind financial/migration tests. This work precedes ordinary remaining audit items and does not change the original audit counts.
- Latest route/pageless source batch tightens S07-06, S07-13 and S07-17: substantial Settings categories are responsive route-backed Scaffold pages with normal Back/up behavior; app-lock/privacy coverage now includes those pages; and Settings/layout-preview full pages use shared `moneyPageRoute`, delegating animation to the global Reduce-Motion-aware PageTransitionsTheme. Implementation-upload counter: 61 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest Back/navigation-safety source batch tightens S07-04, S07-05 and S07-09: contextual Calendar jumps now keep a bounded origin history while manual tabs do not stack; Recurring/Debt drafts report dirty state to a root `PopScope` that reuses explicit discard confirmation; and Android explicitly enables OnBackInvoked/predictive Back. Implementation-upload counter: 64 not yet implemented / 167 not yet verified; checks and Android gesture acceptance remain deferred.
- Latest navigation/design/async source batch tightens S07-14, S10-09 and S11-02: navigation tests now cover wide→phone state retention and drawer Back in addition to all six families; structural preset tokens drive typography/spacing/icon/border/control geometry; and a reusable keyed `AsyncActionGuard` now protects import, Safety/Recovery Backup, restore and update-install workflows with observable busy state. Implementation-upload counter: 67 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest Calendar interaction/matrix source batch tightens S08-05, S08-07 and S08-18: pointer-aware gesture ownership keeps one-finger fit-scale page scrolling, locks the outer ListView for two-finger pinch/zoomed pan and restores it on pointer end/cancel; new synthetic tests cover all 16 presets, phone/wide invariants, balance-state/month-shape/zoom cases. Implementation-upload counter: 70 not yet implemented / 167 not yet verified; checks remain deferred and PR #22 stays draft/unmerged.
- Latest wide/focus/contrast source batch tightens S10-07, S11-07 and S12-06: wide-focused presets gain a deliberate pinned day-details landscape workspace with portrait fallback and matching preview; rail/drawer navigation join deterministic focus groups; and rendered high-contrast guideline coverage spans all 16 production Calendar presets. Implementation-upload counter: 73 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest form/accessibility source batch tightens S09-20, S11-04 and S12-09: Recurring and Debt add/edit forms now show inline errors, focus the first invalid control and expose a semantic live-region validation summary; widget coverage adds Recurring create/delete/Undo persistence plus validation/focus cases. Implementation-upload counter: 76 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest device/layout stress source batch tightens S12-05, S15-04 and S15-10: all 16 presets are exercised at 2× system text with a long balance, wide-focused layouts get landscape large-text coverage, privacy lifecycle and Calendar zoom paths repeat deterministically, and `docs/ANDROID_DEVICE_ACCEPTANCE_MATRIX.md` defines API 24/mid/target/wide/physical acceptance lanes. Implementation-upload counter: 79 not yet implemented / 167 not yet verified; Android/device checks remain deferred.
- Latest two-item UI consistency/accessibility batch tightens S11-06 and S12-07: preset themes now cover TextButton, IconButton, PopupMenu, DropdownMenu, Switch, SegmentedButton and DatePicker families, while low-balance day detail adds explicit warning icon/text rather than relying on colour. Implementation-upload counter: 82 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest dependency/provenance source batch tightens S14-02, S15-07 and S16-07: a standard-library CI gate now rejects unreviewed direct dependency/source/pin drift, generates deterministic CycloneDX 1.5 SBOM evidence from `pubspec.lock`, and carries the SBOM plus checksum through unsigned build input into the signing-only artifact. Live vulnerability/license advisory enforcement and signed provenance/consumer verification remain outstanding. Implementation-upload counter: 84 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest appearance consistency/performance source batch tightens S09-19, S10-06 and S13-08: non-structural appearance changes apply through the shared root refresh, the six approved Appearance groups are in the approved order, and a widget regression asserts theme/accent/density rebuilds retain the current financial snapshot without another full decode. Implementation-upload counter: 87 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest custom-control accessibility source batch tightens S11-01, S11-05 and S12-08: layout-picker selection surfaces and preview top tabs enforce 48×48 hit bounds, selected/button semantics, visible focus, and deterministic ordered picker traversal with separate preview actions. Implementation-upload counter: 90 not yet implemented / 167 not yet verified; checks remain deferred. No finance/data/security behavior changed.
- Latest source-only test/accessibility batch adds rapid-interaction regressions (S11-09), primary-surface Flutter Accessibility Guideline coverage (S12-03), and a synthetic-data TalkBack acceptance script (S12-04). It changes no finance logic, schema, permissions or signing behavior. Implementation-upload counter: 93 not yet implemented / 167 not yet verified; checks remain deferred.
- Latest performance source batch (S06-15) replaces separate MaterialApp preference queries with one immutable presentation snapshot per root rebuild, reused by both themes and the MediaQuery builder. It deliberately avoids persistent database caching across rollback/restore and does not cache authentication state. The same three-item batch removes the redundant full backup-export buffer (S04-10; streaming/device memory work still outstanding) and adds guarded Restore preset defaults for accent/density (S10-04; accessibility, theme, brightness and finance settings preserved). Implementation-upload counter: 96 not yet implemented / 167 not yet verified; no checks run under the latest code-only instruction.
- Newest continuation: typed AppDestination shared by production navigation and layout previews (S07-08), preserving Calendar-first lazy pages. Navigation-family regressions are source-only, not executed. Non-advancing preview counter loops found in the affected file now advance. Count: 99 not yet implemented / 167 not yet verified. User now explicitly requests code/upload/next with no validation runs; continue only remote HEAD/PR/build-state safety reads before upload. The preceding batch's seven Python gate tests passed before that instruction; no Flutter/Android verification has occurred.
- Active continuation source is `audit-implementation-source-only`, draft PR #23 (explicit user instruction overrides the older main-only wording above). Do not merge main. Starting HEAD was `70cc856`; no intervening commits were present. Continue in safe three-item batches, with smaller batches for higher-risk changes.
- Latest source-only batch separates financial snapshot invalidation from audit logging (S06-06), adds offline APK/AAB/native-size ceilings (S13-07), and adds individual critical-file LCOV coverage gates (S15-06). See `docs/QUALITY_GATES.md`. Coverage targets/size limits are not measured results. Flutter/Dart are absent in this workspace; full checks/builds remain deferred. Running counts after this batch: 100 not yet implemented, 167 not yet verified. No version, dependency, permission, financial rule or signing identity changes.
- Latest user instruction (27 September 2026): upload all pending implementation before running checks. PR #23 is draft; draft audit-branch uploads skip CI jobs, and ready-for-review starts full validation. Other PRs and main/release checks remain enabled. Track uploaded/unverified work separately from verified completion; do not merge main.
- Current unverified batch: pre-commit restore/import integrity and snapshot validation, transaction-safe restore triggers, import failure/retry tests, UI recovery that resets root routes while retaining app-lock state, a shared sensitive-action continuation guard that pauses import/restore/update work until the app is visible and authenticated again, stricter created-backup verification using the exact current-schema restore contract plus independent financial decoding, expanded immutable month-anchor boundary coverage across recurring and debt schedules, booked-bank suppression regressions across recurring edit/delete history freezes, verified compensating PIN/security-state transitions across secure storage and SQLite with failure-injection coverage, stricter Excel row/domain validation for ambiguous schedules, active flags, impossible dates and zero debt defaults, adversarial XLSX compressed/expanded/container and worksheet-shape resource limits, startup instrumentation proving a single full financial-snapshot decode before the first usable Calendar frame, and a two-step pre-database Recovery Mode that previews a verified encrypted staging copy before live replacement. The batch also includes the blocking recovery-required state for unverified import/restore rollback failures, now persisted with a privacy-safe marker so restart enters non-dismissible Recovery Mode until verified recovery clears it. The batch also includes sync tombstone identity resurrection for stable date/business-key rows and removal of unjournaled undo revision bumps. It also includes a display-only Forecast clarification: the first-day amount is labelled as today’s projected closing balance and uses the active theme’s on-surface colour instead of hard-coded white. Debt summary wording now calls opening-balance minus current outstanding a balance reduction rather than a recorded repayment, avoiding false payment provenance. Plaintext CSV export now requires an explicit privacy warning and confirmation before opening the save flow. The Dart SDK constraint is aligned to the committed lockfile floor at >=3.12.0 without changing dependency versions. Layout application no longer relies on a fixed 80 ms delay; it waits for Flutter to complete the frame that processes the Appearance pop before rebuilding app settings. Screen privacy preference changes now persist only after Android accepts the secure-window change, with an attempted platform rollback and user-visible warning if database persistence fails. Recurring-payment duplication now preserves the source payment’s start date and working-day rule rather than substituting today and a direction default. Forecast now treats recurring events with no live source ID as preserved history and shows an explanatory message instead of attempting invalid navigation. Later source-only audit chunks also batch recurring next-occurrence previews through one bounded holiday window, cache debt payoff projections while immutable snapshot objects remain current, page long debt and Forecast lists, require an explicit effective date for monthly recurring schedules, preserve Theme mode when applying a layout preset, prevent manual reclassification of connected accounts, add reversible debt archive/reopen, expose provenance-aware debt balance-correction history, keep an open phone Day breakdown refreshed after transaction edits, make the Calendar/Forecast/Activity switch responsive to width/text scaling, and add visible plus screen-reader Forecast chart context. Additional quick source-only chunks add a deterministic Dart-format CI gate, privacy-safe CI failure logs, explicit dependency-review/direct-dependency documentation, sqlite3mc provenance inputs, larger Calendar day-cell micro-text plus richer day semantics, named historical startup/layout regressions, padded Material tap targets across presets, repeated lazy-tab navigation regression coverage, a detailed verified-APK pre-install identity preview, installer-permission removal criteria, persisted privacy-safe startup-phase breadcrumbs, and explicit selected/focus semantics for custom top navigation. Subsequent quick source-only work retains the latest 10 pre-destructive `before-*` Safety Backups while leaving manual/Recovery Backups untouched, makes Flutter analysis fully fatal, adds inline/focused validation for blank account names, custom automatic-backup frequency, Recovery Backup passphrases and PIN setup/change, reflows Calendar cells for large platform text by increasing cell height and dropping optional detail lines first, and surfaces uncaught local errors through a privacy-safe live notice with explicit Dismiss/Return-to-Calendar recovery actions. The separate pre-migration snapshot cleanup remains intentionally undecided pending explicit approval. These later chunks are all implementation uploaded/checks pending. Run the complete suite after uploads before marking these follow-ups complete.
- Inspect current `main` code before changing it; do not rely on remembered snippets.
- Keep changes small, coherent and reversible where practical.
- For financial-rule or stored-data changes, document user-visible effects, use migrations where required and add invariant/boundary tests.
- For significant UI redesigns, review representative visuals/flows before scaling the change.
- Keep unrelated work out of the active change and maintain a short prioritized backlog.
- Keep `docs/MONEY_CALENDAR_APPROVED_ROADMAP.md` aligned with approved decisions; move items into current-state documentation only after implementation and verification.
- After tool/network/stream errors, re-check remote state before retrying writes.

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

