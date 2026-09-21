# Money Calendar — Canonical App Context

This file is the handoff document for continuing development of the exact Money Calendar app across ChatGPT chats.

## Canonical source
- Private GitHub repo: `phuk-prog/Private`
- Flutter app source: `local_app/`
- Android package id: `uk.local.moneycalendar.money_calendar`
- Current app line: v0.4.x
- Android and Windows builds are produced by:
  `.github/workflows/local-only-build.yml`

## Product goal
Replace the user's existing Excel money calendar with a clearer, safer, offline-first app for phone and desktop while preserving the workbook as a fallback.

## Privacy / architecture rules
These are non-negotiable:
- Actual financial data stays on the user's own device.
- Finished app must work fully offline.
- No cloud database.
- No server login.
- No runtime API calls.
- No telemetry.
- Local SQLite is the app database.
- Import/export/backups are local files.
- Cloud/GitHub/Railway/Supabase may be used for code/build/test infrastructure only, never for financial records.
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
- Keep database schema backward-compatible where possible so app updates preserve user data.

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

### Deferred by an approved constraint
- Direct same-Wi-Fi pairing, QR/one-time-code pairing, and live conflict resolution require local-network/socket access. These remain deferred while the app is explicitly kept without general network permission. File-based device sync remains available.
- The active SQLite database is encrypted with SQLite3 Multiple Ciphers. A random 256-bit key is kept in OS secure storage; existing plaintext databases are backed up then migrated in place. Portable backup/sync exports are deliberately decrypted copies with PIN credentials removed so they can be restored on a fresh install.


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
- Automatic and safety backups are being changed to remain encrypted with the device database key instead of silently creating plaintext copies.
- PIN hashing is being upgraded from salted SHA-256 to Argon2id while retaining one-time migration support for existing PINs.
- PIN failure throttling is being moved into secure storage so restarting the app does not reset the lockout.
- PIN enabled state is being separated from the legacy database-stored verifier so the verifier can live only in secure storage.
- These changes are not considered complete until Android/Windows CI and migration/recovery tests pass.
