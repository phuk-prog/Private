# Money Calendar — Canonical App Context

This file is the handoff document for continuing development of the exact Money Calendar app across ChatGPT chats.

## Canonical source
- Private GitHub repo: `phuk-prog/Private`
- Flutter app source: `local_app/`
- Android package id: `uk.local.moneycalendar.money_calendar`
- Current rebuild line: 0.01 (Android versionCode 1)
- Android-only CI/builds are produced by:
  `.github/workflows/local-only-build.yml`
- Windows work is intentionally paused for the 0.01 rebuild.

## Product goal
Replace the user's existing Excel money calendar with a clearer, safer, local-first app for phone and desktop while preserving the workbook as a fallback.

## Privacy / architecture rules
These are non-negotiable:
- Money Calendar remains offline-first and all manual/core finance features must work fully offline.
- Local SQLite is the authoritative on-device database.
- No telemetry, ads, analytics or hidden remote services.
- Financial data must never be committed to GitHub or sent to development/build infrastructure.
- Local Wi-Fi sync is an approved optional feature: paired Money Calendar devices may exchange encrypted sync data directly on the same trusted network.
- Encrypted online sync, local Wi-Fi sync and read-only Open Banking connectivity are approved optional directions. None may become required for normal app use.
- Manual accounts and connected accounts must work side by side.
- The first bank-connection release is read-only: balances, transactions and supported recurring-payment information only; payment initiation remains deferred.
- Posted bank transactions become recorded actuals and are matched against planned recurring items. High-confidence matches may be accepted automatically; uncertain matches require review; unmatched transactions remain standalone actuals.
- Connected bank balances are trusted reconciliation inputs. When the bank differs from the calculated position by at least the app-wide correction threshold, Money Calendar records a visible correction and resets the relevant balance from that point.
- Cash-account reconciliation may reset Calendar available cash; liability/credit reconciliation must update the liability/debt side without reducing Calendar cash twice.
- Never collect or store a user's bank password/PIN. Regulated bank connectivity must use the bank/provider authorization flow.
- Network permissions and runtime network calls are allowed only for an approved, user-visible sync/bank/update feature and must remain absent from unrelated features.
- Manual import/export/backups remain available as fallbacks. Automatic Safety Backup is off by default and user-configurable when enabled. Safety Backups remain encrypted with the installation key; Recovery Backups are passphrase-encrypted and intended to survive reinstall/another device.
- Do not commit any workbook data or personal financial records to GitHub.

## Core finance-engine semantics
- Permanent ledger + balance anchors + recurring rules + generated occurrences + debts/repayments + local bank-holiday data.
- Latest balance anchor is the source of truth.
- Sum events strictly AFTER the anchor date.
- Do not double count events on an anchor date.
- Anchors inside a displayed month can reset the running balance on that date.
- Every 4 weeks means exactly every 28 days.
- A 4-week recurring payment must have an explicit known/anchor payment date selected by the user.
- Include all 4-week occurrences, including cases where two occur in one calendar month.
- Monthly day 31 means last calendar day, then apply the working-day rule.
- Working-day adjustments may cross month boundaries.
- first_working_day starts from day 1 and moves forward.
- previous/next working-day rules can cross month boundaries.
- Debt repayments must never exceed remaining debt.

## Main screens
### Calendar
- Monthly calendar is the primary screen.
- Month navigation.
- Clearly highlight today's date.
- Clearly indicate the current month.
- Show monthly opening balance above the calendar, monthly closing balance below it, and an editable low-balance threshold below the calendar.
- Each day cell shows its end-of-day balance.
- Day cells show events and running/closing balance.
- Incoming amounts visually positive/green.
- Outgoing amounts visually negative/red.
- Low-balance days use a yellow border; day end-balance totals use the same dark blue as weekday headers with white text.

### Recurring
- Add/edit/delete recurring payments.
- Frequencies: weekly, every 2 weeks, monthly, every 4 weeks, quarterly, yearly, and custom.
- Custom supports an interval in days, weeks, or months; custom controls only appear when Custom is selected.
- Every 4 weeks means exactly every 28 days and requires an explicit known payment date.
- Non-monthly schedules use an explicit known/first payment date.
- Working-day rule is editable.

### Balance
- Add balance anchors/reconciliations.
- Accounts appear only after the user taps Add account and chooses an account type.
- The user enters each current account balance; Save balance check adds them to create the confirmed combined balance anchor for that date.

### Debts
- Local debt and repayment tracking.
- Each debt has total owed, default payment, payment frequency, and first/default payment date.
- Default payment is assumed for each future occurrence unless that individual payment is overridden.
- Show outstanding balance, future payment count/list, estimated payoff timing/date, and the final capped payment.
- Repayments must never exceed remaining debt.

### Settings
- Offline-only information.
- Local 4- or 6-digit PIN lock; PIN must not sync to other devices. Secure system storage and optional biometric unlock are used where supported.
- Local device sync via sanitized export/import files; no cloud database. Direct same-Wi-Fi pairing remains deferred while the no-network-permission rule is active.
- Import Excel locally.
- Export local SQLite backup.
- Restore local SQLite backup.
- In-place signed app updates should preserve local data.

## Visual direction
The app should retain the visual language of the original workbook, modernised for phone:
- Dark navy headers.
- Pale blue section backgrounds.
- Cream/yellow emphasis.
- Red for outgoing/alerts.
- Green for incoming/positive status.
- Clear white calendar cells with blue grid lines.
- Strong, readable mobile typography.
- Today's date should have an obvious yellow/gold highlight.
- The current month label should be visible near the month title.

## Development workflow
- Discuss and review one app screen at a time.
- Use static design images when the user wants to review appearance before implementation.
- Do not create or deploy interactive browser previews.
- Once a screen design is approved, implement it in Flutter and batch changes into an APK build.

The user has explicitly asked to review the app one page at a time, starting with the Calendar page.

## Current Android situation
Earlier test APKs used temporary signing.
A permanent Money Calendar signing key was introduced for later builds.
Future production/test builds should keep signing consistent so updates can install over one another without losing local app data.

## Build expectations
Before handing over an Android APK:
- Flutter tests must pass.
- Android release build must succeed.
- Artifact must exist.
- Keep package id unchanged.
- Verify release signing is stable.
- Verify release manifest does not request INTERNET permission unless explicitly required (it should not be required for this app).

## Important implementation notes
- SQLite database remains local.
- Excel import should happen locally on-device.
- Do not upload the user's workbook to cloud build systems.
- UK bank holidays should be available locally for recurrence calculations.
- The 0.01 rebuild is a fresh-install line. Within the 0.01+ line, use explicit numbered schema migrations and preserve data across normal app updates.

## How to continue in a new ChatGPT chat
Tell ChatGPT:

"Continue the exact Money Calendar app. Use the private GitHub repo phuk-prog/Private as the source of truth and read MONEY_CALENDAR_CONTEXT.md before making changes. We are reviewing one screen at a time before implementing it."

For code changes, ChatGPT should inspect the current files in `local_app/` before editing rather than relying on remembered snippets.

For visual changes, do not modify the Flutter app until the user approves the mockup.


## Approved v0.3 screen decisions (20 Sep 2026)
- Calendar: Monday-Sunday columns side by side; monthly opening balance at top; closing balance below the calendar; every day shows its end-of-day balance; remove the separate lowest-balance card; editable low-balance threshold below the calendar.
- Recurring: weekly, every 2 weeks, monthly, every 4 weeks, quarterly, yearly and custom. Custom interval fields only appear when Custom is selected and support days/weeks/months. Recurring payments are editable.
- Balance correction: accounts are added explicitly with Add account; each added account gets a balance field; saving sums all accounts into the balance anchor. Copy: "Enter the current balances for every account below."
- Debts: add debts with total owed, default payment, frequency and first payment date. Default payment is assumed for every future payment; an individual payment can be overridden for a particular occurrence. Show outstanding balance, future payment count, projected payoff date and final capped payment.
- Settings: local PIN lock (4 or 6 digits), local device-to-device sync via exported/imported database file, backup/restore, and easy in-place signed APK update guidance.
- App version line updated to v0.3.0.


## Approved v0.4 decisions (21 Sep 2026)
- Empty money figures display £0.00, with “No balance entered yet” only when no figure exists.
- Calendar: tap a day for full details; show +N more overflow; Current month button; Actual/Projected indicator; every low-balance day uses a yellow border; end-of-day totals are dark blue with white text. Low-balance threshold is also editable in Settings.
- Wide-screen/tablet layout uses larger calendar cells and a selected-day details pane on wide displays.
- Recurring: next date, preview dates, pause/resume, duplicate, optional end date, search, sorting, and working-day-adjusted previews.
- Balance correction: no account names; only account type plus balance. Credit cards are automatically treated as money owed. Combined total updates live. Saved balance checks can be opened, inspected, edited, and same-date replacement requires confirmation.
- Debts: progress bar, payoff duration/date, expandable future schedule, override labels, Use default, past/future payment override editing, deletion confirmation + Undo, paid-off debts section, and recalculation after changed payments.
- Security: Set/Change/Disable PIN, confirmation entry, lock timing, wrong-attempt delay, secure system storage, biometric unlock where supported, and app-switcher privacy cover.
- Backups: automatic local backup (latest 2 automatic copies), 30-day manual-backup reminder, restore preview, safety backup before restore/import/update/reset, rollback on restore/import failure, and readable CSV export.
- Settings: grouped sections; currency, date format, location/region, low-balance threshold, 9 app-wide design styles, reset data, change history, Help, and current version.
- Region setting drives locally calculated UK bank holidays for England & Wales, Scotland, or Northern Ireland.
- No analytics/ads/telemetry. No general Internet permission for now.
- Database: SQLite3 Multiple Ciphers encryption with OS-secured random key, indexes, duplicate-override protection, transactions, audit history, pre-migration rollback copy, and backward-compatible migrations.
- Excel import: preview before applying, safety backup, and rollback if import fails.
- App version line: v0.4.0.

### Updated approved direction after v0.4
- Direct same-Wi-Fi pairing is now approved. When implemented, an unlocked app should look for previously paired Money Calendar devices on the local network and sync changes automatically when possible. Pairing should use a QR code or one-time code, traffic must be authenticated/encrypted, and conflicting edits must not be silently overwritten.
- The sync engine should be transport-independent so an optional encrypted Google Drive/online relay can be added later without replacing the local data model. Manual transfer remains a fallback.
- The active SQLite database is encrypted with SQLite3 Multiple Ciphers and a random 256-bit key stored in OS secure storage.
- Automatic, safety and normal database backups must be encrypted. A future portable device-transfer backup should use user-supplied passphrase encryption rather than a silent plaintext SQLite copy.


## Approved v0.4.1 refinements (21 Sep 2026)
- Money values use currency formatting consistently. Negative money values are shown in red where the design permits; calendar end-of-day totals remain white on the approved dark-blue total strip.
- Settings is grouped into expandable section buttons: Appearance, Calendar, Security, Backup & sync, Updates, Data & import/export, and Help & about.
- Calendar-related Settings, including low-balance threshold and region/bank-holiday rules, are grouped together.
- Updates section shows the current version, opens the private GitHub Actions build page in the external browser to check for a newer build, and retains installation from a downloaded signed APK/installer.
- Because the source repository is private, the app does not embed a GitHub token or silently query private GitHub APIs. Opening GitHub externally preserves repository security and keeps financial-data networking out of the app.
- Layout picker Android freeze fix is included in v0.4.1.


## Approved improvement roadmap (21 Sep 2026)
The user approved a broad next-stage roadmap. Implement in safe, tested stages rather than as one large change.
- Forecast area with graph + upcoming list; no what-if scenarios.
- Calculation breakdowns/explanations for projected balances.
- Encrypted automatic/safety backups; portable/manual exports must be deliberately handled and clearly identified.
- Harden Android signing-key handling while preserving the existing signing identity.
- Stronger PIN security, persistent throttling, and move PIN verifier out of the financial database.
- Gate sensitive database access behind unlock where safely achievable without risking data loss.
- Optional screenshot/screen-recording privacy controls.
- Reproducible/pinned build dependencies and stronger release checks.
- Properly signed Windows installer.
- Official/bundled UK bank-holiday data plus manual one-off holiday overrides.
- User-facing one-off income/payment entry.
- Optional local payment/low-balance/balance-check reminders.
- Activity/transactions history, global search, Data Health/integrity checks.
- Better Excel export, safer import diff preview, and richer change history.
- Explicit numbered database migrations and stronger database constraints.
- Split the large UI into feature modules; centralise settings state; move heavy work off the UI thread.
- Expand widget/integration/upgrade tests and accessibility support with device defaults plus app overrides.
- Keep frequent areas in primary navigation and lower-frequency tools in a menu/side panel.
- Real automatic local-Wi-Fi sync between paired devices, while retaining manual transfer. Design the sync engine so an encrypted Google Drive/online transport can be added later.
- Optional future read-only Open Banking connection; manual/offline operation must remain fully usable.
- Lightweight categories/spending breakdowns and optional savings goals/sinking funds.
- Replace the launcher icon with a simple money + calendar/planning design.

## v0.5 security-foundation work in progress
- Development branch: money-calendar-v0.5-security-foundation.
- Automatic, safety and normal database backups are being changed to remain encrypted instead of silently creating plaintext copies.
- PIN hashing is being upgraded from salted SHA-256 to Argon2id while retaining one-time migration support for existing PINs.
- PIN failure throttling is being moved into secure storage so restarting the app does not reset the lockout.
- PIN enabled state is being separated from the legacy database-stored verifier so the verifier can live only in secure storage.
- When a secure verifier already exists, app startup now authenticates before opening the financial database. Legacy installs still retain a safe one-time migration path.
- Encrypted backup restore is being tested without decrypting the database to a temporary plaintext file.
- These changes are not considered complete until Android/Windows CI and migration/recovery tests pass.


## v0.5.1 visual refresh (21 Sep 2026)
- The approved default Calendar layout is refreshed without changing the underlying finance calculations.
- Opening balance remains above the calendar and closing balance remains below it. The low-balance threshold is edited only in Settings; the duplicate Calendar editor was removed.
- Each calendar day keeps an explicit dark-navy End balance strip so daily totals are always visible.
- Actual and Projected day indicators are shown, while low-balance days retain the yellow/gold warning border.
- The default app styling uses the established navy / pale-blue / cream-gold Money Calendar visual language.
- Android launcher icon is replaced with a Money Calendar calendar/planning design.
- Version/build line: v0.5.1+9.


## v0.5.2 calendar implementation (21 Sep 2026)
- Implemented the approved jazzed-up Calendar design: richer header, cream opening-balance card, refined month navigation/legend, clearer day cells, gold treatment for low-balance totals, and a polished closing-balance card.
- Removed the duplicate editable low-balance threshold/warning card from the Calendar screen. The threshold remains editable in Settings > Calendar and still drives low-balance day highlighting.
- Replaced the crash-prone layout/design preview dialog with a simpler safe style selector. Theme changes are applied only after the selector route has closed.
- Version/build line: v0.5.2+10.


## v0.5.3 settings redesign (21 Sep 2026)
- Settings is now a lightweight home screen with separate buttons for Appearance & display, Calendar & planning, Security & privacy, Backup & sync, Updates, Data & history, and Help & about.
- The Settings home shows at-a-glance encryption, PIN and backup status.
- Added a configurable backup reminder interval: 7, 14, 30, 60 or 90 days, or Off. Default remains 30 days.
- Appearance choices no longer trigger a live whole-app theme rebuild while Settings is open. Layout, currency and date-format changes are saved and applied on the next app launch.
- MaterialApp theme animation is disabled to avoid repeated global theme interpolation/rebuild work.
- CI is pinned to Flutter 3.47.5 while the layout-change crash path is stabilized and tested.
- Version/build line: v0.5.3+11.


## Approved dark navy / teal reference layout (22 Sep 2026)
- The approved visual reference for the app is the dark navy / teal layout reviewed in chat on 22 Sep 2026.
- Use a dark navy background, rounded dark cards, teal/green primary accents, white primary text, muted blue-grey secondary text, green for money in, red/coral for money out, and restrained soft-red/coral warning treatment for low-balance states.
- Keep the bottom navigation compact with Calendar, Recurring, Balance, Debts and Settings.
- Recurring Payments must not show an "active items" count.
- Balance/opening-balance areas should retain the wallet visual language.
- Settings should remain a simple category-button home screen with separate areas rather than one long expanded settings page.
- The layout should remain clean, modern and information-dense without decorative elements that do not help the user understand their money.

### Calendar day-total behaviour
- Every visible calendar day must show that day's end-of-day balance total directly in the day cell.
- The calendar day total is the resulting balance after all events for that date have been applied.
- Tapping/opening a calendar day must show how that total was reached, including:
  - the previous day's closing balance / starting balance for the day;
  - each recurring payment, one-off transaction, debt repayment or balance-anchor adjustment affecting that date;
  - each amount as money in or money out;
  - the net adjustment for the day;
  - the resulting end-of-day balance shown on the calendar.
- If a later balance anchor exists on that date, it resets the running balance in accordance with the core financial rules.
- Days with no financial movement still show their end-of-day balance total.
- Low-balance styling must not replace or hide the day total.


## Approved recommendation batches (22 Sep 2026)

### Recommendation 1 — payment/transaction foundation
- Recurring payments explicitly store Money in / Money out.
- Users enter positive amounts; the app applies the sign automatically.
- Default working-day rule is previous working day for Money in and next working day for Money out; users may override it per payment.
- Recurring payments store category and user-selectable icon metadata.
- Past recurring occurrences are frozen before later recurring-rule edits, pause/resume changes or deletion so historical occurrences are not silently rewritten by later schedule changes.
- Frozen recurring occurrences remain part of Calendar projection even if the live recurring rule is later removed.

### Recommendation 2 — Calendar as the complete day-by-day planning screen
- Every Calendar day shows both the total payment adjustment for the date and the end-of-day balance.
- Balance-check reconciliation is shown separately from ordinary payment movement; a balance check remains the source of truth and resets the running balance for that date.
- Opening a day shows starting balance, payment/adjustment rows, planned/recorded state, category/icon metadata, total adjustment, any balance-check reset information, and ending balance.
- The Calendar Add action offers Money out, Money in and Balance check.
- One-off income/expense can be added directly from a Calendar date using positive amount entry with automatic sign, category and icon.
- One-off transactions can be edited or deleted from the opened day.
- Balance check selected from the Calendar opens the Balance screen with the selected date prefilled.
- These are review-stage development changes; do not treat them as a release until CI and later review milestones are complete.


### Recommendation 3 — debt actuals versus projections
- Debt balances are reduced only by recorded payments, extra payments, or an explicit debt balance correction. A scheduled payment in the past is not assumed to have happened.
- Debt repayments are split conceptually into recorded history and future projected payments.
- Record payment stores an actual repayment on or before today.
- Extra payment stores an actual overpayment and recalculates all later projected payments automatically.
- Change future payment creates a future payment-rule change from a selected scheduled payment date onward without rewriting recorded history.
- Update current balance saves a debt-specific balance correction/anchor. That balance becomes the source of truth for that date and recorded repayments are applied strictly after the correction date.
- Existing legacy repayment overrides dated in the past are treated as recorded history; future legacy overrides remain one-date future overrides.
- Future debt payments remain capped so the final payment cannot exceed the remaining balance.
- Debt payoff dates are labelled as estimates using principal only and explicitly exclude future interest and fees until an interest model is implemented.
- Calendar debt rows distinguish planned debt payments from recorded and extra payments.


### Recommendation 4 — persistent accounts and cash/liability separation
- Balance is now structured around persistent saved accounts rather than adding account types again for every balance check.
- Saved account types are classified as either Available cash or Liability.
- Available cash includes current accounts, savings, cash and other cash/asset accounts.
- Liabilities include credit cards, loans and other liability accounts.
- Users enter liability balances as positive amounts owed; Money Calendar stores/applies the liability sign internally.
- Each balance check shows Available cash, total Liabilities and Net position separately.
- Calendar balance anchors use Available cash only. Liabilities do not directly reduce the Calendar opening balance, preventing the same debt from being counted once as a liability and again when repayments leave cash.
- A liability account can optionally link to one Debt. A linked liability balance check updates that debt's balance anchor, while debt balance corrections update the matching liability entry when a balance check exists on the same date.
- Deleting a Debt unlinks its saved liability account rather than deleting the account or historical balance entries.
- Removing a saved account archives it for future balance checks while retaining historical account entries.
- Existing itemised balance history is migrated into persistent accounts. Where historical account rows exist, old anchors are recalculated to available cash only; legacy anchors without itemised account detail are preserved because their composition cannot be inferred safely.
- Older backups are backfilled into the persistent-account model after restore.


### Recommendation 7 — Forecast and Upcoming
- Forecast is a Calendar sub-view, not an additional bottom-navigation destination.
- Forecast uses the same recurring, one-off, debt, balance-anchor and working-day rules as the Calendar engine.
- Supported rolling forecast periods are 1, 3, 6 and 12 months.
- Forecast shows projected available cash, projected closing balance, expected money in, expected money out, net movement, lowest projected balance and first projected low-balance date.
- The low-balance threshold comes from Settings and is not duplicated as an editable Forecast control.
- Forecast includes an offline in-app balance line graph. No external chart/network service is used.
- Later balance checks are explicit reset markers in both the graph and Upcoming timeline, including when the reconciliation difference is zero.
- Upcoming lists recurring payments, one-offs, debt payments and balance resets in date order.
- Tapping an Upcoming source opens the relevant source: one-offs open their editor, recurring items open the matching recurring editor where available, debt items open the matching debt editor, and balance resets open Accounts & Balance on the matching date.
- Forecast does not include what-if simulation in this batch.


### Recommendation 8 — Activity and balance-correction history
- Activity is a third Calendar-area sub-view alongside Calendar and Forecast; the five bottom-navigation destinations remain unchanged.
- Activity provides a month-by-month chronological timeline for entered/recorded one-offs, preserved recurring occurrences, recorded/extra debt payments, balance corrections, and optional planned future items.
- Activity supports search plus filters for status (Recorded / Planned / All), category and type (money in, money out, recurring, one-off, debt, balance correction).
- Monthly Activity totals show recorded money in, recorded money out and net movement. Balance corrections never count as income or spending.
- Preserved recurring occurrences remain visible in Activity but are excluded from recorded money-in/out totals because frozen recurring history is a schedule snapshot, not yet a user-confirmed actual transaction.
- Past/current balance corrections are recorded Activity; future-dated balance corrections are classified as planned.
- Tapping one-offs opens the one-off editor; recurring items open their source rule when it still exists; debt items open their source debt; preserved recurring history remains visible even if its source rule has been deleted.
- Balance corrections are fully manageable from Activity: users can view stored account figures, edit/replace amounts, change the correction date, replace an existing correction on a target date with confirmation, or delete the correction.
- Balance-correction replace/move/delete operations are transactional.
- Deleting or moving a balance correction removes the linked debt balance anchors created specifically by that balance check while retaining saved account definitions and unrelated debt corrections.
- Saving or deleting a balance correction immediately recalculates later Calendar and Forecast balances from the remaining valid anchor history.
- Older balance anchors without itemised account rows remain editable as a single Available cash amount rather than inventing an account breakdown.


## v0.5.4 installable review update (22 Sep 2026)
- Version/build line: v0.5.4+12.
- This update packages the currently verified development work into a newer installable Android/Windows build without merging the development branch to main.
- Includes the payment/transaction foundation, complete Calendar day totals and balance resets, debt actual-vs-projected handling, persistent cash/liability accounts, Forecast & Upcoming, and Activity/history with balance-correction edit/move/delete.
- Budget/Plan Recommendation 9 is not included yet.
- This remains a development-branch installable update until the user explicitly requests merge/release to main.


## v0.5.5 complete layout system (23 Sep 2026)
- Twelve selectable app layouts are available, with Money Calendar Classic remaining layout 0 and the default visual reference.
- Ten layouts are portrait/general-purpose and two are wide-focused for Windows, tablets and landscape.
- Layout choice controls app palette, shape language and navigation shell across Calendar, Forecast, Activity, Recurring, Balance, Debts and Settings.
- Layout previews use demo data only and accurately demonstrate bottom, floating, top, drawer and rail navigation.
- Every Calendar day retains a clearly visible EOD balance strip. Low-balance warning styling uses gold and never replaces or hides the EOD total.
- The low-balance threshold is directly visible and editable below the calendar grid. Closing balance remains the final Calendar summary at the bottom.
- Obsolete pre-layout theme code was removed so the current layout system is the visual source of truth.
- Layout catalogue tests verify stable IDs, the default Classic layout, the two wide layouts and safe stored-index clamping.
- Version/build line: v0.5.5+13.


## 0.01 Android rebuild (23 Sep 2026)
- Visible version resets to **0.01** with Android build/versionCode **1**.
- Package id remains `uk.local.moneycalendar.money_calendar`; the old development app should be uninstalled before installing the fresh 0.01 line.
- Android is the only active platform for this rebuild. Windows CI is paused.
- The Android project is committed and reviewed in `local_app/android/`; CI no longer runs `flutter create` or rewrites Android files on every build.
- Financial rules remain governed by `engine.dart` and the existing regression tests. UI/architecture work must not change anchor-date, 28-day, working-day or capped-debt-payment semantics.
- A single immutable in-memory financial snapshot is loaded from SQLite and reused by feature UI, with refresh after writes. Debt projection is calculated once per debt per refresh.
- The database uses explicit schema versioning. Normal startup does not copy the entire database; a rollback copy is reserved for an actual migration.
- Future local-Wi-Fi sync has data-model metadata only (stable UID, timestamps/revision and tombstone state). **0.01 requests no INTERNET/local-network permission and performs no sync networking.**
- Automatic Safety Backup is **off by default**. When enabled in Settings, the user can choose presets or a custom day interval and the due check runs only after the main UI is usable.
- Safety Backup is installation-local/device-key encrypted. Recovery Backup is passphrase-encrypted for reinstall/another device. Restore is previewed before replacing current data.
- Excel workbook decoding/preparation uses the package's async decoder before any database write; oversized imports are rejected and import remains local-only.
- First-run onboarding explains privacy/security, optional PIN+biometrics with PIN fallback, screen privacy, region/currency and optional opening balance. It ends with an interactive demo tutorial using fake data only; the tutorial can be replayed from Settings.
- App-lock lifecycle handling covers inactive/paused/hidden/detached states and defaults to immediate lock when PIN protection is configured.
- Local diagnostics deliberately exclude financial values/names/PINs/keys and keep a bounded local-only error history. A safe UI recovery action returns to the Calendar shell.
- Update installation is Android-only and verifies package identity, signer and a newer build code before opening a selected APK.
- Third-party direct dependency versions are pinned for the build. Dependabot opens controlled update PRs; CI records the resolved dependency graph/build information with the APK.
- Release signing key material and passwords must not be committed. CI supports protected signing secrets; when those secrets are absent it produces a clearly identified development/debug APK rather than inventing a permanent signing identity.

## v0.5.6 Android main-shell stability correction (23 Sep 2026)
- Clean-install testing showed the welcome screen could open, but entering the main app shell could terminate Android.
- The main shell now instantiates Calendar first and lazily creates Recurring, Balance, Debts and Settings only when each tab is first opened; visited tabs remain mounted in the IndexedStack afterward.
- Programmatic navigation to Recurring, Balance or Debts marks the destination as loaded before using its GlobalKey.
- Added an empty-install widget smoke test that starts with an empty calendar and opens every primary tab without framework exceptions.
- Financial calculations, database schema and stored financial data semantics are unchanged.
- Version/build line: v0.5.6+14.


## Approved 16-theme redesign (24 Sep 2026)
- Replace the old selectable layout catalogue with 16 fully themed designs: Ocean Tide, Sun Glow, Forest Cabin, Desert Ledger, Sakura Pastel, Tropical Bento, Aurora Glass, Mountain Scenic, Midnight Neon, Coastal Breeze, Sunset Copper, Garden Mint, Arctic Blue, Vintage Ledger, Lavender Mist and Slate Executive.
- Fourteen themes are phone-first and two are wide/landscape-focused.
- Themes may substantially change navigation placement, button size/shape, card geometry, calendar styling and action placement while preserving every existing feature and action.
- Each theme includes an offline code-rendered scenic/motif background so the visual identity is part of the interface rather than only a colour swap.
- Settings > Appearance shows miniature demo-data previews. Selecting a theme and choosing Save & apply refreshes the interface immediately without modifying financial data.
- A theme may be intentionally light or dark; applying it selects its intended brightness while the existing appearance controls remain available.
- The Calendar keeps opening balance above the calendar, closing balance below it, and an end-of-day balance inside every visible day cell.
- The old Actual / Projected calendar indicator is not part of the redesigned Calendar.
- All finance-engine rules and calculations remain unchanged by the theme system.


## Approved local-first online foundation batch (24 Sep 2026)
- Keep the encrypted local SQLite database as the authoritative working copy and preserve full manual/offline operation.
- Add provider-neutral account source metadata: manual, connected or imported. Provider/account identifiers are metadata only; bank authorization credentials/tokens must never be stored in the financial tables or portable backups.
- Extend one-off transactions so posted bank transactions can carry an account reference, provider transaction reference and recurring-match state without losing that metadata during normal edit/undo flows.
- Preserve the existing stable sync UID/revision/tombstone mechanism and reuse it for future Wi-Fi/cloud sync instead of introducing a second identity system.
- Add an app-wide bank balance correction threshold in Settings.
- Bank-origin cash corrections are explicit balance anchors with the correction amount retained for Calendar/Activity/history display.
- Liability bank corrections are handled separately from available cash and may update a linked debt balance anchor.
- Schema v1 migrates transactionally to schema v2 with a pre-migration rollback copy; schema-v1 Recovery Backups remain restorable through common-column import.
- This foundation adds no live bank provider, no cloud service, no runtime bank API calls and no new Android network permission.

## Verified banking foundation continuation (25 Sep 2026)
- Database schema is now **v3**. Schema v1 -> v2 -> v3 migrations are transactional and preserve existing finance data.
- v3 adds provider transaction timing/provenance, bank balance timing/provenance, temporary pending-transaction storage, bank connection lifecycle state and sync-batch state.
- Bank operational tables are local metadata only. Provider access/refresh tokens and provider client secrets remain prohibited from the financial SQLite database and backups.
- Bank transaction lifecycle is conservative:
  - pending transactions are temporary and never suppress planned recurring items;
  - booked transactions become durable actuals and remain idempotent by account + provider reference;
  - rejected/removed pending items disappear without becoming historical actuals;
  - stale pending cleanup cannot delete booked history.
- Recurring matching now requires name relation before an exact amount/date candidate can auto-match. Exact amount/date with an unrelated merchant is held for review instead of silently suppressing a planned payment.
- Only **InterimBooked** and **ClosingBooked** balances are trusted for automatic bank reconciliation. Available, Expected, OpeningBooked, unknown and mixed/untrusted balance types are informational only and never auto-correct Calendar/debt balances.
- Bank balance corrections retain balance type, provider, effective time, observed time and sync-batch provenance.
- Same-day bank ordering is provenance-aware:
  - transactions already reflected by a bank anchor are not counted again;
  - a booked transaction proven to occur after the anchor is applied after it;
  - provider booked timestamp takes precedence when available, otherwise a later sync-batch id can establish ordering;
  - manual/date-only balance anchors keep the existing date-reset semantics.
- Consent/connection lifecycle states include active, expiring soon, reconnect required, expired, error and disconnected.
- Consent expiry and authentication failures stop automatic retry and require user reauthorization; transient failures use bounded retry delays (1m, 5m, 15m, 1h, then max 6h).
- Persisted bank error codes are sanitized identifiers only; arbitrary provider/user text must not be written to banking error-state fields.
- Default disconnect immediately stops the connection and converts its accounts to manual while preserving imported booked transaction/reconciliation history locally.
- A separate destructive disconnect path may delete imported bank history for that connection only.
- Settings shows Connected Banking only when saved banking state exists and uses status wording that never implies access after expiry/disconnect.
- Balance-history details identify verified booked bank corrections and show balance type/timing provenance when available.
- Recovery Backup and restore rules are credential/state-minimising:
  - portable Recovery Backups remove pending transactions, sync batches and connection/consent state;
  - bank-linked account provider/account identifiers may remain as non-secret reconnect context;
  - portable/restored accounts are forced to manual and connection_ref is cleared;
  - booked imported bank history and reconciliation history remain durable;
  - restore clears any stale live banking state already present on the target installation;
  - restore preview reports bank-linked accounts and explicitly warns that bank access/consent is not restored.
- Internal encrypted Safety Backups may contain an exact encrypted database snapshot, but **every restore** still sanitizes live banking state before the restored app becomes usable.
- No live Moneyhub/API networking, provider tokens, Supabase/Render backend calls, Android INTERNET permission or bank credentials have been added yet.
- Android CI run **#257** verified static analysis, the full unit/widget test suite, APK build, signing-key cleanup and artifact upload for this milestone.


### Final connected-banking foundation regression review (25 Sep 2026)
- Whole-branch review explicitly re-verified the five highest-risk cases:
  1. a later same-day booked transaction is applied after a bank correction rather than disappearing behind the anchor;
  2. pending -> booked transition creates exactly one canonical actual and removes temporary pending state;
  3. unknown/untrusted provider balance types remain informational and cannot auto-correct;
  4. disconnecting one connection correctly handles multiple accounts on that connection without changing unrelated connections/accounts;
  5. a real schema-v2 backup restores into schema v3 with durable bank history preserved but no authenticated/live banking state.
- Banking operational table DDL is regression-tested to exclude access/refresh tokens, client secrets, passwords, sort codes, account numbers and bank PIN fields.
- Financial-data reset now clears pending bank transactions, sync batches and connection lifecycle state as well as the finance ledger.
- Duplicate lifecycle-status test coverage was removed.
- Final code-bearing verification: GitHub Actions run **#257**, conclusion **success**.


## Permanent Android signing identity (25 Sep 2026)
- Approved permanent Android application identity remains `uk.local.moneycalendar.money_calendar`.
- A dedicated RSA-4096 Money Calendar app-signing key was created for direct installs and future Google Play continuity.
- Public signing certificate SHA-256 fingerprint: `F9:47:89:2A:5A:E8:D0:61:F3:B0:64:F1:5A:F5:C9:DB:58:CE:D0:72:00:A8:2D:FA:D6:25:86:F3:E2:5A:EA:C7`.
- The private keystore and passwords must never be committed to source control. CI consumes them only through protected repository secrets.
- CI verifies the release APK signer fingerprint against the pinned public fingerprint before publishing an artifact.
- If protected signing secrets are unavailable, CI may run a debug build for verification but must not publish it as an installable Money Calendar release.
- Protected-key release runs produce both an APK for direct installation and an AAB for future Play distribution.
- Visible milestone versioning now advances with releases: 0.03 uses Android build code 3; subsequent installable releases must increment both the visible version and Android versionCode.
- The first permanently signed direct-install build requires one uninstall/reinstall from the prior debug-signed line. After that, future APKs signed by this identity can update in place.
- For future Google Play enrolment, transfer this existing app-signing identity into Play App Signing so direct-install and Play continuity are preserved; create a separate upload key at Play enrolment time.
