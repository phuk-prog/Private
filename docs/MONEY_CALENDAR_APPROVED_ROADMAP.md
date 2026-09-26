# Money Calendar — Approved Product Roadmap

Date: 2026-09-25

This document records product and architecture decisions approved during the full Money Calendar audit. It is a planning source, not a claim that every item below is already implemented. GitHub `main` and `MONEY_CALENDAR_CONTEXT.md` remain the current-state sources of truth.

## Principles

- Preserve privacy, financial correctness, recoverability and offline-first operation.
- The encrypted local database remains authoritative.
- No ads, analytics, telemetry or hidden remote services.
- Financial behaviour must not change silently.
- Destructive or migration-sensitive changes require preview, validation, backup/rollback and tests.
- Accessibility overrides decorative theme choices.

## Calendar

- Keep Calendar as the primary screen and preserve visible end-of-day totals in every day cell.
- Add pinch zoom/pan with accessible +/-/Fit/Reset controls, sane limits and optional remembered zoom.
- Normal view still shows the full seven-day week; zoom progressively reveals event names, amounts, markers and counts.
- Future/projected days receive subtle visual distinction without reducing readability.
- Today/recenter returns to the current month, centers today and briefly highlights it.
- Do not add a separate “next low balance” jump control.
- Add optional Calendar account filtering; default is all available cash.
- Add compact optional Safe-to-spend display.
- Add small event indicators in normal full-month view.
- Long-press day actions: Money out, Money in, Balance check, Open day.
- Day breakdown shows deterministic running balance after every event and makes every event actionable with source/account context.
- Forecast gets an interactive scrubber with exact date/balance, threshold/balance-check markers, payday-cycle range and direct What-if entry.
- Activity groups by day with Money in, Money out and Net, plus quick filters for Money in/out, Recurring, Debt, Balance corrections and later Transfers.

## Recurring payments

- Separate recurring dashboard/list from Add/Edit; Add is a dedicated page and tapping an item opens its detail/editor.
- Group recurring items into Due soon, Later, Paused and Ended, optionally collapsible, with next date.
- Show monthly income/outgoing/net summary using the same finance engine.
- Support Fixed versus Estimated amounts; estimated values remain forecast-only until actual occurrence is confirmed.
- Optional local reminders/notice periods for charges, renewals and cancellation windows; off by default.
- Per-occurrence exceptions: skip, change amount or move date without breaking the rule.
- Optional account assignment; Unassigned remains valid.

## Balance and accounts

- Per-account “Include in Calendar available cash”; defaults depend on account type and savings are configurable.
- Long-term assets move to Net Worth rather than Calendar cash.
- Balance checks prefill latest known values and distinguish freshly confirmed versus carried-forward values.
- Complete balance checks store provenance for confirmed and carried values.
- Per-account reconciliation status: Up to date, Needs checking, Difference found.
- Distinguish manual verification from verified connected-bank reconciliation.
- Optional per-account low-balance thresholds with a global default/inheritance model.

## Debts

- Separate debt dashboard from Add/Edit; tapping a debt opens detail.
- Dashboard summary: total outstanding, regular payments due this month, extras this month and overall reduction.
- Factual sort views: balance, APR, smallest balance, next payment and projected payoff; do not prescribe a strategy.
- Show original -> current -> paid and payoff timing where calculable.
- Add optional APR/interest/fees modeling. Blank APR means clearly labelled principal-only projection.
- Actual lender balance corrections remain authoritative.
- Support promotional interest periods with expiry reminders.
- Support variable minimum-payment rules with transparent caps/overrides.
- Extra-payment scenario comparisons show payoff/interest/cost effects but do not change real data until Apply.

## Appearance and accessibility settings

- Keep 16 structurally distinct presets.
- True live preview for preset, colour, brightness, density, text, borders and related controls; permanent change only on Apply.
- Cancel restores exact previous state.
- Restore preset defaults affects visual settings only.
- No restart where Flutter can safely apply changes live.
- Favourite presets and recently used presets stay local.
- Per-preset custom overrides are reversible.
- Optional automatic light/dark preset switching by system or user schedule.
- Accessibility overrides theme decoration.
- Group Appearance controls under Presets; Colour & Brightness; Surfaces & Borders; Layout & Navigation; Calendar Display; Accessibility.
- Move currency/date configuration out of Appearance.
- Enforce a minimum 48dp interactive touch-target floor where platform/layout constraints permit, plus system text scaling, contrast, focus/keyboard behaviour, screen-reader semantics and reduced motion/transparency.
- Preserve the approved preset catalogue and structural intent:
  - Ocean Tide — side navigation / glass / light.
  - Sun Glow — bottom navigation / dashboard.
  - Forest Cabin — dark side navigation / planner.
  - Desert Ledger — top navigation / ledger.
  - Sakura Pastel — side navigation / planner.
  - Tropical Bento — top navigation / bento.
  - Aurora Glass — dark side navigation / glass.
  - Mountain Scenic — top navigation / minimal.
  - Midnight Neon — dark floating navigation / dashboard.
  - Coastal Breeze — wide rail / wide layout.
  - Sunset Copper — drawer / insights.
  - Garden Mint — floating navigation / bento.
  - Arctic Blue — side navigation / calendar-first.
  - Vintage Ledger — drawer / ledger.
  - Lavender Mist — top navigation / summary-first.
  - Slate Executive — dark wide rail / wide layout.

## Calendar and planning settings

- Safe-to-spend defaults are conservative: include confirmed/expected regular income and known commitments; exclude uncertain incoming refunds/reimbursements/forecast money until received.
- Advanced users may explicitly choose limited overrides.
- Default planning period can be Calendar month or Payday cycle.
- Payday cycle requires the user to select the recurring income that defines payday; never guess.

## Settings information architecture

- Keep Settings as a lightweight category hub, but open substantial settings in full pages rather than cramped dialogs.
- Approved categories: Appearance & Display; Calendar & Planning; Security & Privacy; Backup & Sync; Updates; Data & History; Help, Diagnostics & About; and Connected Banking when enabled.
- Appearance subgroups: Presets; Colour & Brightness; Surfaces & Borders; Layout & Navigation; Calendar Display; Accessibility.
- Currency and date format belong outside Appearance.
- Provide Restore preset defaults without resetting unrelated app or financial settings.

## Security and privacy

- Re-authenticate before changing/disabling PIN, biometric settings or sensitive recovery/security settings.
- Separate privacy-screen timing from app-lock timing.
- Optional Hide amounts/privacy viewing mode with temporary biometric/PIN reveal.
- Do not add failed-PIN automatic data wipe.
- Keep financial data, authentication state, keys and private records on-device where practical.

## Backups and sync

- Optional Automatic Recovery Backup to user-selected storage through the system picker, off by default and encrypted.
- Change-aware automatic Recovery Backups with a maximum interval; manual backup always remains available.
- Keep retention bounded so automatic and safety snapshots cannot grow without limit; preserve enough verified restore points for practical recovery.
- Validate backup creation by reopening, integrity/semantic checks and checksums.
- Show backup health and last verified Recovery Backup.
- Keep explicit versioned encryption profile with backward restore compatibility.
- Same-WiFi sync remains optional and local-first.
- Pair by QR/one-time code with per-device cryptographic identity.
- Foreground-only automatic sync on open/resume plus Sync now; no persistent background service.
- Optional “both devices must be unlocked” requirement.
- Incoming sync creates a Safety Backup first.
- Use record/delta sync rather than database replacement.
- Conflicts require review rather than silent overwrite.
- PIN/biometric/keys/backup locations/permissions remain device-local.
- Provide paired-device status and Forget device.

## Updates

- Before installation show version/build, notes, migration impact, signer, compatibility and verified pre-update backup.
- Stable and Test channels are strictly separated; Stable is default, Test is explicit opt-in and never silently selected.
- Auto-check/preparation may occur where supported but installation always requires user confirmation.
- Package identity, signer and build/version checks remain mandatory.
- Google/Play developer registration remains deferred for now; do not make current development or update continuity depend on it.

## Data, history and undo

- Import Centre defaults to merge/reconcile. Full replacement is limited to migration/restore workflows.
- Manage & Reset supports selective categories with previews/counts.
- Reset all requires re-authentication and verified Safety Backup.
- Build a full History & Undo Centre.
- Safe actions may be undone; structurally risky actions are recorded but use compensating changes rather than deleting audit history.
- Shared financial form controls use exact money parsing, inline validation and no silent value correction.
- Save/Apply stays disabled until required fields are valid.
- Consistent unsaved-change protection across editors.
- Substantial forms may use encrypted local drafts; drafts never become financial records until explicitly saved.
- Ordinary edits use clear Undo where safe; destructive actions use impact preview, explicit confirmation, re-authentication where appropriate and verified Safety Backup.

## Help, diagnostics and health

- Local App Health covers database integrity/relationships, backup health, secure storage, schema/migrations, signer, local errors, storage and permissions/configuration.
- Keep diagnostics privacy-safe, local and manually exported only.
- Add searchable Offline Help Centre with contextual links.

## Connected banking

- Pending outgoings reduce Safe-to-spend immediately; pending incoming money does not increase it until booked.
- Pending data remains provisional/noncanonical.
- High-confidence unambiguous reconciliation may happen automatically; ambiguous items go to Review Inbox.
- Per-account balance reconciliation mode: Review first (default) or Automatic.
- Only trusted booked-balance types may auto-correct.
- Connected banking stays read-only initially and never stores bank passwords/PINs.
- Keep the banking abstraction provider-neutral; Moneyhub is the first planned provider direction, not a hard-coded architectural dependency.

## Savings goals and planning reserves

- Savings goals/sinking funds are virtual earmarks of existing cash, not fake accounts or duplicate money.
- Earmarks reduce unreserved/Safe-to-spend but do not change underlying account balances.
- Internal transfers remain neutral.
- Optional target amount/date and planned contribution schedule.
- Future contributions are forecast commitments, not actual spending until confirmed.
- Projected cash shortfalls are shown explicitly; never silently reduce/reorder contributions.
- Variable-spending reserves are planning cushions, not transactions.
- Actual matching spend consumes the reserve rather than adding on top.
- Unused reserve returns to unreserved/Safe-to-spend by default; optional per-reserve rollover.

## Transfers, review and categorisation

- Own-account transfer detection is a suggestion, never a silent reclassification.
- Manual transfers create atomic linked records.
- Transfers are neutral for income/spending.
- Credit-card purchase is spending; later card payment is a cash-to-liability transfer and must not count as spending twice.
- Add Transaction Review Inbox for ambiguous/unmatched items.
- Add local deterministic categorisation/rules engine; rules are only created/confirmed deliberately by the user.
- No cloud AI categorisation.
- Split transactions must preserve the original total exactly and maintain transfer/debt semantics.

## Reports and watchlists

- Historical reports use actual transactions by default.
- Planned values are an explicit overlay/compare mode.
- Transfers, balance corrections and cash-to-liability payments are excluded from spending.
- Strict Actual versus Planned labelling.
- Watchlists monitor categories, merchants, tags, accounts or custom groups and may optionally alert at thresholds.
- Watchlists do not block spending or silently alter Safe-to-spend.
- Support calendar month, payday cycle and custom ranges with comparable equivalent prior periods.
- Partial periods are clearly labelled incomplete.
- Favourite report views may be saved locally.

## Refunds and reimbursements

- Track Expected, Partially received, Received, Overdue and Cancelled.
- Expected amount/date appear in Forecast.
- Expected incoming money does not increase Safe-to-spend until actually received.
- Incoming matches may complete an expected item automatically only when unambiguous; otherwise use Review Inbox.

## Net Worth

- Separate Net Worth page.
- Manual categories include property, vehicle, pension/investment, valuables, other assets and non-Calendar liabilities.
- Net Worth values never enter Calendar available cash unless represented separately as a real cash account.
- Store dated manual valuation history.
- No automatic market-price fetching by default.
- Existing debts/liabilities link by reference rather than duplication.
- Selling/revaluing an asset never creates Calendar cash automatically.

## Multi-currency

- Per-account/per-transaction explicit ISO currency code.
- One base/reporting currency.
- Default Calendar projections stay isolated by currency; converted consolidated view is separate.
- Original amount/currency remain authoritative.
- Cross-currency transfers store both actual amounts, explicit fee and effective historical rate; transfer itself remains neutral and fee is an expense.
- Maintain dated non-destructive FX history; never rewrite originals.
- Missing historical rate is shown as unavailable/estimated; never silently use today’s rate.
- Manual FX rates work offline; future online FX is opt-in only.

## What-if scenarios

- Saved scenarios store hypothetical deltas/assumptions rather than cloned financial databases.
- Recalculate scenarios against current real data.
- If underlying data changed, flag it and identify relevant changes before comparison.
- Applying a scenario is previewed, selective and atomic.
- Create verified Safety Backup before real application where appropriate.
- Failed validation leaves all real data unchanged.
- Scenario mode is persistent and unmistakable across affected views.
- Hypothetical data never triggers real notifications, reconciliation, review queues or automatic actions.
- Provide clear Save, Discard and Apply actions.

## Import Centre and reconciliation

- Every import creates a traceable import batch with source type, import time, mapping, destination account, record counts and non-sensitive provenance.
- Import batch is the rollback/undo unit.
- If imported records were later edited/linked, show consequences before rollback rather than blindly deleting.
- Automatically skip only high-confidence deterministic duplicates.
- Similar-looking records are Possible duplicates and require review.
- Reusable import profiles are allowed.
- Source-format changes force revalidation and a fresh preview.
- Preview shows new records, duplicates, possible matches, errors and reconciliation effects.
- Add CSV, OFX/QFX and CAMT support where feasible, alongside legacy Excel migration.

## Notes, tags, attachments and search

- Add universal notes and tags where useful.
- Add app-wide local search across transactions, recurring items, debts, accounts, settings and later scenarios/goals.
- Optional receipt/file attachments are encrypted locally by default.
- Any cloud attachment storage is a separate opt-in requiring on-device encryption and explicit approval.

## Navigation and global actions

- Keep five primary navigation destinations: Calendar, Recurring, Balance, Debts, Settings.
- Add app-wide Quick Add adapted to each layout: Money out/in, Balance check, Recurring, Debt/payment, Transfer and later relevant actions.
- Add app-wide search/direct jump.
- Preserve exact originating context where practical when navigating back: month/day, zoom/pan, filters, search and scroll.
- Android Back follows navigation history; manual tab switching does not create endless history.

## Alerts and notifications

- Add local-only opt-in notifications; off by default.
- Request notification permission only when the user enables reminders.
- No cloud push or analytics.
- Avoid exact-alarm privilege unless genuinely needed.
- Generic private lock-screen text is default; detailed content is opt-in.
- Central in-app Alerts Centre for bills, cancellation windows, promo expiries, backup problems, consent/reconciliation and similar items.
- Alerts can be dismissed/snoozed/handled without deleting financial records.
- Alerts remain visible in-app even if OS notifications are disabled.

## Onboarding

- First choice: Start fresh / Restore Recovery Backup / Import or migrate existing data.
- Restore happens before recreating device-specific PIN/biometric settings.
- Initial account setup supports multiple cash/current/savings accounts with balance/date/Calendar inclusion and can be skipped.
- Keep onboarding short and adaptive; move advanced education into contextual tips and Offline Help.

## Household sharing

- Sharing is optional and uses explicit shared subsets rather than whole-database sharing.
- Users deliberately choose which accounts, transactions, goals or household records are shared.
- PINs, biometrics, encryption keys, private accounts, backups, personal notes and device settings remain private.
- Each member/device has its own cryptographic identity.
- Shared data is end-to-end encrypted.
- Adding/removing a member requires explicit confirmation.
- Revocation stops future access but cannot guarantee erasure of data already legitimately synced to another member’s device.

## Reliability and performance

- Design explicit empty/loading/error/offline/recovery states.
- Preserve full manual/offline functionality when optional network features fail.
- Performance work must cover large transaction histories, long forecasts, zoomable Calendar rendering and large imports.
- Use background/isolate work where appropriate without allowing finance-state races.
- Add regression tests for finance invariants, migrations, backup/restore, import rollback, accessibility-critical widgets and critical install/update/recovery workflows.

## Known implementation findings to resolve during delivery

These are observed implementation risks or inconsistencies, not new product promises.

- Recurring-item delete Undo currently risks reconstructing the item with an incorrect start date; replace this with the approved History & Undo model.
- Debt delete/Undo has a similar reconstruction-risk pattern and should use durable history/compensating actions.
- Onboarding privacy-screen initial UI state and the persisted database default are inconsistent; make the default explicit and tested.
- Some existing navigation text/buttons are below the approved accessibility size/touch-target floor; remediate across all presets.
- The current app still relies on a single global currency symbol; multi-currency requires a real currency-aware money model and migration, not a formatting-only change.
- Existing `other_asset` values are currently treated like cash; Net Worth migration must preserve data while preventing long-term assets from silently entering Calendar cash.
- Transfer implementation must use linked two-sided records and idempotent bank/import matching to avoid duplicate cash movement.
- Local notifications are not currently present. Before adding them, review the current maintained Flutter notification option, Android permission requirements and exact-alarm implications; request only the minimum permission.
- Automatic Safety Backup currently has partial retention behaviour while other safety snapshots can accumulate; unify bounded retention without weakening recovery.
- Recovery export currently reads the complete backup bytes into memory; use a safer streaming/bounded-memory approach for large backups where practical.
- Backup verification should be strengthened to reopen, integrity-check, semantically validate and checksum created backups.
- Android Storage Access Framework/system-picker access must remain scoped to user-selected files/folders and never become broad storage access.
- Preserve sqlite3mc compatibility when refining encryption PRAGMA/profile configuration; migration/restore compatibility must be tested before changing it.
- The `LOCAL` UI status indicator will need clearer semantics once optional banking or same-WiFi networking exists so it never falsely implies the entire app has no network-capable optional feature.
- Fix the duplicated Recovery Backup help text/typo noted in current settings/help copy.
- Reports, reconciliation and imports must use one source-of-truth transaction classification so transfers, balance corrections and liability payments are not inconsistently counted.

## Delivery order

1. Safety/data foundation: lockfile and supply-chain checks, shared validation, history/undo infrastructure, backup guarantees and migration scaffolding.
2. Core financial model: account inclusion, transfers, reconciliation, currency foundations, debt interest rules, goals/reserves/refunds and Safe-to-spend.
3. Core UI: Calendar, Recurring, Balance, Debts, navigation/search/Quick Add, Appearance and accessibility.
4. Data workflows: Import Centre, Review Inbox, rules/splits/tags/notes, reports/watchlists, scenarios and Net Worth.
5. Recovery/integration: enhanced backups, update flow, Alerts Centre/local notifications and same-WiFi sync.
6. Privacy-sensitive expansion: encrypted attachments, live connected banking and household sharing, each with explicit opt-in and security review.

## Full app audit implementation backlog

This section records concrete remediation work discovered during the section-by-section full app audit. Items remain unchecked until implemented and verified. Security/data-loss items take precedence over feature work.

### Section 1 — Security & privacy

- [ ] **P0 — Fail closed on database-key loss.** Split first-run database-key creation from existing-database unlock. If an encrypted database already exists and the secure-storage key is missing, invalid or reset, do not silently generate a replacement key; preserve the database and route the user to recovery/Recovery Backup guidance.
- [ ] **P0 — Strengthen Recovery/Safety Backup verification.** Reopen every created backup independently, run SQLite integrity and foreign-key checks, validate supported schema and critical data semantics, calculate a checksum, and only then mark the backup successful.
- [ ] **P1 — Upgrade legacy PIN verifiers after successful authentication.** When a `sha256-v0` verifier is successfully used, immediately replace it with a fresh Argon2id verifier and salt in secure storage.
- [ ] **P1 — Strengthen new PIN policy.** Make six digits the normal minimum and consider a longer PIN/passphrase option while preserving a safe migration path for existing four-digit users.
- [ ] **P1 — Make screen privacy enabled by default for new installs.** New installations should start with Android screenshot/screen-recording/Recents protection enabled, with an explicit user opt-out.
- [ ] **P1 — Version the portable Recovery Backup encryption profile.** Pin and document cipher/KDF parameters, strengthen passphrase validation, retain backward restore compatibility, and add compatibility fixtures/tests before changing crypto defaults.
- [ ] **P2 — Reassess `REQUEST_INSTALL_PACKAGES`.** Keep only while the verified manual/GitHub APK update model requires it; remove if a safer signed update/distribution path makes it unnecessary.
- [ ] **P1 — Protect `main`.** Enable branch/ruleset protection so required CI must pass before merge, destructive history changes are blocked, and release-source changes cannot bypass review/verification. Current audit observed `main` as unprotected.

### Section 2 — Local database, storage architecture & data-loss protection

- [ ] **P0 — Replace raw pre-migration file copies with a verified SQLite backup snapshot.** Do not rely on `File.copy` for migration rollback because future WAL/concurrent access can leave committed data outside the main database file. Create the rollback snapshot through SQLite's backup API, verify it, and restore from that verified snapshot on migration failure.
- [ ] **P0 — Make financial upserts atomic and identity-preserving.** Replace delete-then-insert and `INSERT OR REPLACE` patterns for financial records with transactions and `ON CONFLICT ... DO UPDATE`/targeted `UPDATE` paths that preserve row IDs and sync UIDs. Cover repayment, balance-anchor, debt-change and debt-balance-anchor paths.
- [ ] **P0 — Make restore validation version-specific and strict.** Do not let a database claiming the current schema silently restore via generic common-column copying when required columns/constraints are missing. Validate exact expected schema for current backups, use explicit adapters for supported old schemas, run integrity/foreign-key/semantic checks, and fail without partial replacement on mismatch.
- [ ] **P1 — Strengthen relational integrity.** Add migration-safe foreign keys and/or explicit semantic constraints for critical account/transaction/debt references that are currently unconstrained, plus supporting indexes. Extend integrity checks because SQLite can only validate foreign keys that are actually declared.
- [ ] **P1 — Define and test an explicit SQLite runtime profile.** Deliberately set and test `foreign_keys`, busy timeout, journal mode, synchronous level and related pragmas for Android + sqlite3mc. Do not enable WAL blindly; select the profile only after encryption, backup, migration and crash-recovery tests pass.
- [ ] **P1 — Move database execution off the Flutter UI isolate.** Keep one controlled writer path and run database work in a background database isolate so large histories, migrations, integrity checks and imports cannot freeze the interface or create finance-state races.
- [ ] **P1 — Stage a migration from the monolithic raw-SQL data layer to Drift over the same encrypted SQLite/sqlite3mc file.** Preserve the existing database file format and on-device authority. Use Drift for typed queries, repositories, transactions, schema snapshots and generated migration tests while retaining raw SQL where exact control is needed. Do not introduce a mandatory cloud database.
- [ ] **P1 — Add complete migration fixtures and failure-injection tests.** Keep real schema snapshots for every supported database version and test v1→current, v2→current, v3→current, failed mid-migration rollback, corrupt source, disk-full/write failure and interrupted restore behavior.
- [ ] **P1 — Verify database state before and after migrations.** Run an appropriate quick/integrity/semantic validation before destructive migration work, then validate the migrated database before considering the migration successful.
- [ ] **P2 — Split `database.dart` by responsibility.** Separate connection/encryption setup, schema/migrations, backup/restore adapters and domain repositories so financial persistence changes are reviewable in smaller units and production code cannot bypass invariants through ad-hoc raw SQL.
- [ ] **P2 — Define rollback-snapshot retention and cleanup.** Keep only the verified rollback state required for safe recovery and remove stale migration copies after a confirmed successful startup according to a documented retention rule.

### Section 3 — Financial calculations, balances, recurring payments & debts

- [ ] **P0 — Preserve the original anchor day for month-based schedules.** The current iterative month arithmetic can permanently drift after a short month (for example 31 January → 30 April → 30 July for quarterly cadence, and monthly debt schedules can drift from the 31st to the 28th after February). Rework monthly/quarterly/yearly/custom-month schedule generation to advance from an immutable anchor day, with explicit end-of-month and leap-year semantics. Add boundary tests for days 28/29/30/31.
- [ ] **P0 — Keep an unrecorded debt payment due today in today’s plan.** The current debt scheduler advances past all dates `<= asOf`, while only recorded payments are retained up to `asOf`; an unpaid payment due today can therefore disappear from Calendar/Forecast. Define boundary semantics so yesterday’s unrecorded payment is not assumed paid, today’s due payment remains planned, and tomorrow/future payments remain projected.
- [ ] **P0 — Preserve recurring/bank-match suppression when history is frozen or a recurring rule is deleted/edited.** A matched booked bank transaction currently suppresses the live recurring occurrence, but `freezeRecurringHistory` materialises the old schedule into `payment_occurrences` without carrying match provenance. Subsequent calculations can include both the booked bank transaction and the frozen occurrence. Add durable occurrence identity/provenance and suppression logic plus edit/delete regression tests.
- [ ] **P0 — Separate debt opening balance from current balance correction.** The debt editor labels `originalBalanceCents` as “Total amount owed” even after repayments exist. Re-entering today’s outstanding amount there while retaining prior repayments causes those payments to be subtracted again. Make the original/opening balance semantics explicit and immutable/effectively dated once history exists; route current lender balances through debt balance corrections instead.
- [ ] **P0 — Require a complete connected-cash snapshot before automatic cash correction.** `reconcileCashSnapshot` currently validates supplied accounts individually but does not prove that all required connected cash accounts are present. A partial provider snapshot could be summed and applied as a whole-cash balance anchor. Define snapshot scope/completeness and fail closed on incomplete account coverage before connected banking is enabled.
- [ ] **P0 — Define same-day bank-anchor treatment for unmatched planned events.** A same-day bank balance correction currently only re-applies later booked bank one-offs. Date-only planned recurring/debt events on that day can be erased by the anchor even when they are still due after the snapshot. Define deterministic semantics for planned date-only events versus timed bank snapshots and add same-day salary/bill/debt tests before live banking.
- [ ] **P1 — Replace the algorithm-only UK bank-holiday model with a versioned offline holiday dataset plus custom overrides.** The current generator treats Easter Monday as a Scottish bank holiday and cannot represent one-off holidays. Seed authoritative England & Wales, Scotland and Northern Ireland dates for the supported forecast horizon, preserve offline operation, and test substitute days and exceptional holidays.
- [ ] **P1 — Remove wall-clock reads from the pure finance engine.** Functions such as debt event generation currently call `DateTime.now()` internally. Pass an explicit `asOf`/clock through projections so results and tests are deterministic, historical calculations are reproducible, and CI does not become date-sensitive.
- [ ] **P1 — Enforce amount-sign/direction invariants at domain and persistence boundaries.** Models currently permit inconsistent combinations such as a negative amount with `direction='in'`. UI paths mostly normalise this, but imports/restores/bank adapters can bypass the UI. Centralise validation/normalisation and add invariant tests so matching, totals and reports cannot disagree about transaction direction.
- [ ] **P1 — Expand property/boundary coverage for finance invariants.** Add tests for recurrence monotonicity and no unintended drift, end-of-month/leap-year behavior, anchor reset invariants, matched-bank suppression across edits, debt due-date boundaries, final-payment caps, balance-correction neutrality, and generated-event totals across large date ranges.

### Section 4 — Backup, restore, recovery, import & data-replacement workflows

- [ ] **P0 — Gate every destructive workflow on a verified Safety Backup.** Import, restore, reset and update installation must not proceed merely because a backup file was written. Reopen the new Safety Backup independently, run integrity/foreign-key/schema/semantic checks, and refuse the destructive operation if verification fails. This operationalises the Section 1 backup-verification requirement across every destructive entry point.
- [ ] **P0 — Never claim recovery unless rollback was actually verified.** Restore currently swallows a failed Safety Backup rollback and still tells the user “previous data was recovered”; import has a similarly ambiguous success-of-rollback message. Track primary failure and rollback result separately, verify the recovered live database, and enter a clear recovery-required state if rollback fails.
- [ ] **P0 — Make Excel replacement import atomic.** `PreparedExcelImport.apply` currently commits `clearFinancialData()` before inserting imported records. Stage the entire import in a transaction or, preferably, a temporary/shadow database, validate the completed result, then atomically replace the live financial state. A mid-import failure must never leave a partially imported live database.
- [ ] **P0 — Replace permissive Excel parsing with exact, row-level validation.** Remove binary floating-point money conversion and silent fallbacks such as invalid number → 0, unknown frequency → monthly, unknown working-day rule → exact, invalid/missing non-monthly anchor dates, and unchecked due days. Use the same exact minor-unit parser and domain invariants as normal app entry, report every rejected/ambiguous row, and require explicit user resolution before apply.
- [ ] **P1 — Add a Safety Backup manager inside the app.** List internal Safety Backups by timestamp/reason/size/verification state, let the user preview and restore a verified backup, and support deliberate deletion. Current internal backups are useful for automatic rollback but are not exposed as a practical manual recovery history.
- [ ] **P1 — Use generational retention rather than only two automatic copies.** Keep a bounded set of verified recent/daily/weekly Safety Backups so unnoticed corruption or bad state cannot rotate out the last known-good copy after two runs. Apply separate retention rules to automatic and pre-destructive backups and surface storage usage.
- [ ] **P1 — Health-gate automatic backups.** Automatic backup currently runs after the first usable frame without an integrity/semantic health check. Run database and critical-domain validation first; do not rotate healthy generations with a backup of a database that has already failed validation.
- [ ] **P1 — Add explicit backup metadata.** Store backup type, creation time, app version/build, database schema, encryption-profile version, source-device-neutral identifier and checksum/verification result inside a versioned manifest so compatibility and provenance do not depend on filesystem modified time.
- [ ] **P1 — Expand restore preview before replacement.** Show schema/app compatibility plus counts for one-offs, accounts, preserved recurring occurrences and other durable finance records, not only recurring/balance/debt/repayment totals. Clearly identify settings that will also be restored and banking state that will deliberately not be restored.
- [ ] **P1 — Avoid whole-file memory duplication during large Recovery Backup export.** The current path permits up to 250 MiB, reads the entire encrypted backup into memory and then copies it into another `Uint8List`. Use the most memory-efficient supported save path, remove redundant copies, and set a tested device-safe limit. Current file_picker documentation recommends streaming reads for large files.
- [ ] **P1 — Warn explicitly that CSV export is plaintext financial data.** The CSV report contains balances, recurring-payment names/amounts and debt information. Add a privacy warning/confirmation and make clear that CSV is a readable report, not an encrypted backup.
- [ ] **P1 — Add end-to-end recovery and import failure tests.** Cover verified Safety Backup creation, truncated/corrupt backup, wrong key/passphrase, unsupported schema, failure halfway through restore/import, rollback failure, low-disk/write failure, automatic-retention behavior, reinstall/device-transfer Recovery Backup restore, and proof that live banking consent/credentials never reappear.
- [ ] **P2 — Separate finance recovery from optional preference restore.** Recovery currently restores appearance/accessibility/update-channel/automatic-backup preferences alongside finance data. Make the scope explicit in preview and consider a user choice so a finance restore cannot unexpectedly change accessibility or operational settings.

### Section 5 — Same-WiFi sync, device pairing, conflicts & networking architecture

- [ ] **P0 — Replace scalar revision conflict logic with device-aware causal versioning.** A single integer `revision` can collide when two devices edit the same record offline, and wall-clock timestamps are not authoritative enough to pick a financial winner. Add a stable installation/device identity plus per-device sequence/base-version or equivalent causal metadata that can distinguish sequential updates from true concurrent edits.
- [ ] **P0 — Make stable sync UIDs authoritative across devices and encode relationships by UID, never local integer IDs.** Debt repayments, debt balance anchors, recurring occurrences, linked accounts and other related records currently reference local row IDs. The wire format and apply layer must resolve relationships through stable cross-device UIDs so imported records cannot attach to the wrong local row.
- [ ] **P0 — Add a durable idempotent change journal rather than relying on row triggers alone.** Record every outbound mutation with immutable operation/change IDs, origin device, sequence, entity UID, base version, payload/version and deletion state. Incoming changes must be safe to replay after interruption without duplicating money movement or incrementing revisions repeatedly.
- [ ] **P0 — Preserve transaction-level atomicity across sync.** Multi-row financial operations such as balance checks, linked liability corrections, recurring-history freezes and debt deletion must travel/apply as one logical change group. A peer must never observe only half of a financial operation if transfer is interrupted.
- [ ] **P0 — Build authenticated pairing with per-device cryptographic identity.** Pair by QR/one-time code using short-lived high-entropy pairing material and persistent device public keys stored/trusted locally. Do not reuse the app PIN, database encryption key or backup passphrase as a sync secret. Provide mutual authentication, replay protection, key rotation/re-pairing and explicit Forget device/revocation.
- [ ] **P0 — Store unresolved concurrent edits instead of applying last-writer-wins.** Edit/edit and edit/delete conflicts must enter a local conflict/review store containing both versions and their provenance. Distinct independent records may merge automatically, but Money Calendar must never silently overwrite a concurrent financial edit.
- [ ] **P0 — Fix current sync-metadata identity/revision edge cases before enabling transport.** `INSERT OR REPLACE`, delete/reinsert paths and natural-key entities such as bank holidays can bypass or confuse current insert/update/delete trigger semantics, leave stale tombstones or assign a new logical identity. Replace these write paths with identity-preserving operations and add tombstone-resurrection tests.
- [ ] **P0 — Safety-backup and atomically validate every incoming sync apply.** Before applying an incoming batch, create and verify a Safety Backup. Apply into one transaction/staging layer, run schema/domain/integrity checks, then commit. On any failure, leave the pre-sync finance state intact and report the peer/batch as failed.
- [ ] **P1 — Define an explicit sync allowlist and field policy.** Financial records approved for sync must be enumerated with a versioned schema. PIN/biometric state, database keys, secure-storage secrets, backup locations, permissions and device-local settings stay local. Live banking consent/session/operational tables remain unsynced; decide deliberately which non-secret provider/account provenance is portable.
- [ ] **P1 — Add protocol/schema capability negotiation before exchanging data.** Peers must exchange app version, database schema, sync-protocol version and feature capabilities, then refuse or downgrade safely when compatibility is not proven. Never apply a record payload whose schema/invariants the receiving build does not understand.
- [ ] **P1 — Use a privacy-preserving Android local-discovery adapter designed for Android 17+.** Prefer Android `NsdManager`/DNS-SD with the system service picker where practical so users approve the peer rather than the app broadly scanning the LAN. Handle Android 17 `ACCESS_LOCAL_NETWORK` rules explicitly, support older Android versions safely, and request only the minimum networking permissions when same-WiFi sync is enabled.
- [ ] **P1 — Keep service discovery swappable.** Bonsoir is a viable maintained cross-platform mDNS wrapper for older/current NSD/Bonjour discovery, but do not couple the sync engine to it or rely on it as the sole Android 17 path until system-picker/local-network-permission support is verified. Discovery, transport and record-sync layers must remain separate.
- [ ] **P1 — Use a reviewed authenticated-encryption session protocol, not ad-hoc crypto.** The existing `cryptography` dependency provides X25519/Ed25519/AEAD primitives, but protocol construction must follow a reviewed handshake design or a thoroughly audited/pinned Noise/TLS implementation. Bind device identities and pairing transcript into session authentication and use monotonic sequence/nonces to reject replay.
- [ ] **P1 — Track durable per-peer acknowledgements and safe tombstone retention.** Keep the last acknowledged change sequence/version per paired device. Do not purge deletion tombstones until every still-trusted peer has acknowledged them or a documented re-pair/full-resync rule makes removal safe.
- [ ] **P1 — Add paired-device management and transparent sync status.** Show device name/identity fingerprint, last successful sync, last attempted sync, pending changes, conflicts, permission state and errors. Provide Sync now and Forget device. Keep normal finance use fully functional when networking is off or denied.
- [ ] **P1 — Keep sync foreground-only initially.** Sync on explicit Sync now and app open/resume while both devices are reachable; do not add a persistent background service, wake lock or broad LAN scanning. Use bounded timeouts/backoff and stop cleanly when the app is backgrounded or the user disables sync.
- [ ] **P1 — Build deterministic two-database sync simulation tests before any real socket transport.** Test first pairing/full seed, repeated idempotent delivery, offline edits on both devices, edit/edit conflict, edit/delete conflict, deletion/recreation, parent-child ordering, interrupted batches, duplicate packets, out-of-order packets, lost acknowledgements, forgotten/re-paired peers and schema-version mismatch using synthetic finance data only.

### Section 6 — Startup, loading, crashes, lifecycle & reliability

- [ ] **P0 — Move encrypted database open/migration/full-snapshot work off the Flutter UI isolate.** `LocalDatabase.openAtPath` performs sqlite3 open, unlock validation, migrations and `refreshFinancialSnapshot()` synchronously from the startup path. On a large or migrating database this can stop the loading spinner and make Android appear hung/ANR. Use one controlled database worker/isolate and return explicit startup progress/results to the UI.
- [ ] **P0 — Eliminate duplicate full financial snapshot loading during startup.** `LocalDatabase.openAtPath` loads the complete financial snapshot and then `MoneyCalendarHome.initState` immediately calls `refreshFinancialSnapshot()` again. Establish one source-of-truth startup load and prove only one full load occurs before the first usable Calendar frame.
- [ ] **P0 — Bound current-month projection work so startup does not replay unbounded financial history.** `projectMonth` calculates its opening balance through `balanceAtEndOfDay`, which can regenerate recurring/debt events from the earliest applicable anchor through the month being opened. Introduce tested incremental/cached projection checkpoints or a date-bounded query strategy so years of history cannot make opening the app progressively slower.
- [ ] **P0 — Add an explicit pre-database Recovery Mode.** If secure storage/database unlock/migration fails, the current bootstrap offers only Try again. Provide a minimal local recovery screen that identifies the failing startup phase and can inspect/restore a Recovery Backup, export privacy-safe diagnostics and preserve the failed database for investigation without repeatedly mutating it.
- [ ] **P0 — Treat app-lock secure-storage load failures as a real error state, not a missing verifier.** `_PinGate._loadAuth` sets `authReady=true` in `finally` but does not catch/read-classify secure-storage/biometric failures. A transient platform error can therefore become a misleading “verifier unavailable; reinstall” path. Add explicit retry/recovery state and never imply permanent verifier loss unless that state is actually proven.
- [ ] **P1 — Separate finance-snapshot invalidation from audit logging.** `_audit` currently invalidates `FinancialSnapshot` for every audited action, including appearance/security/settings changes. Layout/theme/settings changes must not force the next finance read to reload all recurring, one-off, balance and debt history. Invalidate only the affected domain/cache.
- [ ] **P1 — Replace full-history in-memory snapshots with bounded/lazy repositories where practical.** The current snapshot loads all payment occurrences, one-offs, balance entries and debt history regardless of the visible month. Keep small reference/config data cached, but query/paginate historical rows by the date/range required by Calendar, Activity, reports and detail screens.
- [ ] **P1 — Defer automatic Safety Backup until the app is genuinely idle and run it through the database worker.** It currently starts immediately after the first usable frame. A due backup must not compete with first interaction or make the app appear to freeze; schedule it after startup readiness/idle while preserving foreground-only/local behavior and the Section 4 health checks.
- [ ] **P1 — Replace the layout-apply 80 ms timing workaround with deterministic route/frame coordination.** A previous Android layout-picker freeze was mitigated by closing the route and then waiting a fixed 80 ms before rebuilding MaterialApp. Await route completion / next-frame readiness explicitly and add repeated layout-switch stress tests so reliability does not depend on device speed/timing.
- [ ] **P1 — Make uncaught async-error handling visible and recoverable.** `PlatformDispatcher.instance.onError` currently records the error and returns `true`, which marks it handled but may leave the current workflow/UI in an inconsistent state. Keep privacy-safe local logging, but also transition affected UI to a controlled recoverable error state and preserve operation context without financial details.
- [ ] **P1 — Add local crash-loop/startup-phase breadcrumbs without telemetry.** Persist only privacy-safe phase markers such as secure-storage read, database unlock, migration, snapshot load, shell build and first usable frame. Detect repeated failure before successful startup and offer Recovery Mode instead of an endless open/crash/retry loop. Never log financial values/names or secrets.
- [ ] **P1 — Add end-to-end bootstrap tests rather than only constructing `MoneyCalendarApp` with an already-open database.** Cover fresh install, PIN-enabled secure verifier, legacy verifier migration, missing verifier, wrong/missing database key, v1/v2/v3 migration, corrupt database, failed migration rollback and successful first usable frame through the real `MoneyCalendarBootstrap` path.
- [ ] **P1 — Add profile-mode startup/performance integration tests with large synthetic histories.** Measure cold/warm startup, database open, first Calendar frame, month change, tab first-open, layout change and due automatic backup on realistic low/mid-range Android hardware or emulator profiles. Define regression budgets and inspect Flutter timeline/CPU data when exceeded.
- [ ] **P1 — Add memory-pressure/large-history regression tests.** Use synthetic multi-year transaction/occurrence histories to verify bounded memory growth, no OOM during snapshot/projection/import/backup, and graceful behavior when Android kills/recreates the process.
- [ ] **P2 — Load app preferences as one cached settings object instead of many synchronous SQLite queries during MaterialApp builds.** Currency, date format, theme, layout, accent, density, text size, contrast, brightness and animation settings are currently fetched through separate synchronous SELECTs. Read/cache them together and update the cache transactionally when a preference changes.
- [ ] **P2 — Keep and expand the lazy-tab startup architecture that fixed the historical Android main-shell crash.** Preserve Calendar-first lazy construction of Recurring/Balance/Debts/Settings, and add a regression test that repeatedly opens/closes all primary destinations after cold start so future layout/navigation refactors cannot accidentally reintroduce eager heavy-tab construction.
- [ ] **P2 — Preserve the historical layout-picker and startup failure evidence in regression documentation/tests.** Record the known failure modes (eager five-tab startup termination, layout-picker rebuild freeze, startup test frame-settling timeout) as named regression scenarios so later refactors can distinguish old fixed issues from new performance problems instead of guessing.

### Section 7 — Navigation architecture, Back behaviour & state preservation

- [ ] **P0 — Make app lock/privacy protection cover the entire Navigator stack.** The current `_PinGate` only replaces the Home child while dialogs, bottom sheets and other pageless routes live above it on the root Navigator. When the app backgrounds/locks, sensitive dialogs can remain visible/interactive above the lock surface. Move authentication/privacy gating above all app routes (for example a root overlay/guard) and ensure no financial/recovery/settings route can be used while locked.
- [ ] **P0 — Re-authenticate sensitive async workflows after returning from external activities.** File pickers, APK installer handoff, biometric prompts and other external activities can background the app and trigger locking while an async callback is still in flight. Before any destructive/sensitive continuation, verify the app is still unlocked and the originating route is valid; otherwise pause/cancel and resume only after authentication.
- [ ] **P0 — Keep primary navigation state mounted across privacy hiding and app locking.** `MoneyCalendarHome` is currently removed from the widget tree whenever `privacyHidden` or locked state is shown, which disposes selected tab/month/zoom/filter/editor state and reruns Home startup when unlocked. Preserve the shell/branch state behind a non-interactive secure overlay so normal background/resume does not behave like a partial restart.
- [ ] **P0 — Implement explicit Android Back/navigation-history semantics.** Contextual jumps such as Calendar → Recurring source, Calendar → Debt source and Calendar → Balance check currently mutate the selected tab with no origin history, while system Back on the root route can exit the app. Back should return through true contextual/navigation history, while ordinary manual switching between the five primary destinations must not create an endless back stack.
- [ ] **P0 — Protect unsaved financial edits from Back/route changes and process interruption.** Recurring/debt editors currently prompt only through their explicit Cancel buttons; Android Back at the root can exit without that protection. Use route-aware dirty-state guards with current `PopScope`/Form `canPop` patterns, preserve drafts while temporarily switching primary destinations, and use encrypted local drafts rather than unencrypted platform restoration for sensitive unfinished finance data.
- [ ] **P1 — Move substantial Settings categories out of 68%-height AlertDialogs into real pages.** Appearance, Calendar & planning, Security & privacy, Backup & sync, Updates, Data & history and Connected banking should be route-backed pages with normal Back/up behavior, responsive layouts and stable state. Reserve dialogs for short confirmations and focused single decisions.
- [ ] **P1 — Make Recurring, Debt, Balance and Calendar source/detail/edit flows route-backed rather than GlobalKey-driven child-state commands.** Calendar source jumps currently switch an integer tab and invoke `beginEditById` through `GlobalKey.currentState`. Navigate using stable entity identifiers/UIDs and route state so deep links, Back, restoration, tests and future search/global actions do not depend on a mounted child State object.
- [ ] **P1 — Introduce one typed navigation model for the five primary destinations.** Replace repeated magic indices `0..4`, duplicated label/icon arrays and per-layout switching code with an `AppDestination`/route model consumed by bottom bar, rail, top navigation and drawer. All 16 themes should change presentation only, not navigation semantics.
- [ ] **P1 — Add Android predictive-Back support deliberately.** Add/verify the Android predictive-back manifest configuration and use `PopScope` rather than deprecated/late veto patterns for forms and nested routes. Test both gesture and button Back on supported Android versions.
- [ ] **P1 — Add selective Android state restoration for non-sensitive navigation context.** Restore selected primary destination, selected Calendar month/day, zoom/pan mode, filters and route location after process death using `restorationScopeId`/restorable state where appropriate. Do not put transaction names, amounts, PINs, recovery passphrases or other sensitive form text into Android instance-state bundles.
- [ ] **P1 — Preserve branch-local context independently.** Each primary destination should keep its own scroll position, filters, selected item and nested-route stack when moving between destinations, while still allowing explicit Reset/Today behavior. Background/resume, theme/layout switching and orientation changes must not silently reset another branch.
- [ ] **P1 — Stage adoption of a declarative router before navigation complexity expands further.** The approved roadmap adds full-page settings, search/direct jump, detail pages, reports, scenarios and review queues; this is beyond the current single-IndexedStack/tab integer model. Prefer `go_router` with a stateful shell (or an equivalently tested Router/Navigator-pages architecture) while keeping the five primary branches. With the current Dart >=3.10 line, use a compatible go_router release such as 17.5.x unless the Flutter/Dart toolchain is deliberately upgraded; do not blindly add 18.x, which requires Dart 3.12.
- [ ] **P1 — Keep pageless routes short-lived and lock-aware during router migration.** Dialogs/bottom sheets that remain appropriate must be dismissed or securely covered when authentication state changes, and route removal must not strand callbacks tied to disposed page State objects.
- [ ] **P1 — Add navigation regression tests for every structural navigation family.** Exercise bottom, floating, top, drawer, side and wide-rail layouts; verify destination selection, state retention, narrow/wide transitions, contextual source jumps, Back behavior and no duplicate destinations. Current tests mainly cover the default bottom NavigationBar and static layout metadata.
- [ ] **P1 — Add lock/navigation integration tests.** Open a sensitive dialog/editor, background the app, trigger immediate and timed locks, resume, unlock and confirm that the modal cannot bypass authentication and that the prior navigation/editor context is safely preserved or deliberately cancelled according to policy.
- [ ] **P1 — Add process-death/state-restoration tests.** Simulate Android state destruction while on a non-default tab/month/detail route and verify restoration of safe navigation context without restoring sensitive financial draft text into platform-managed state.
- [ ] **P2 — Define one route-transition policy that respects Reduce Motion.** Full pages, modal sheets and contextual transitions should use consistent platform-appropriate motion; accessibility Reduce Motion must suppress or simplify decorative transitions without changing route semantics.

### Section 8 — Calendar page, daily totals, forecast, Activity & interactions

- [ ] **P0 — Never render an unknown balance as a real zero balance.** The shared money formatter currently maps `null` to `£0.00`, so Calendar opening balance, daily EOD totals, closing balance, day details and Forecast metrics can display “£0.00” when there is no trusted balance at all. Preserve unknown/null through the presentation layer and render an explicit “No balance” / “Unknown” state with no low-balance judgement until a trusted anchor exists.
- [ ] **P0 — Clear or re-scope the selected Calendar day when the visible month changes.** `selectedDayDate` survives month navigation and `_defaultAddDate()` always prefers it. After selecting a day in one month and navigating to another, a global/floating/month-bar Add action can therefore create a transaction on the old month. Keep selection valid for the visible month or default Add to today/visible month unless the user explicitly picked a date.
- [ ] **P0 — Make provider-derived bank transactions canonical/read-only in the generic Calendar editor.** Bank `one_off` rows currently expose the same Edit/Delete actions as manual one-offs. The generic editor reconstructs the row without all provider provenance fields (including provider status/timestamps and sync-batch identity), and delete/Undo also recreates a new record with incomplete provenance. Route bank records to a bank-transaction detail/review flow that allows safe categorisation/matching actions without rewriting provider facts or stable identity.
- [ ] **P0 — Do not edit/delete bank balance corrections through the generic manual balance-correction editor.** Activity can open a bank-derived `BalanceAnchor`, but `replaceBalanceCheck` rewrites it with the default `sourceType='manual'` and drops bank effective-time/source-batch/correction provenance. Treat provider anchors as immutable facts or implement an explicit reviewed correction/override model that preserves the original bank observation.
- [ ] **P1 — Complete draft PR #22 with production gesture arbitration before merge.** The current draft contains only the intentionally failing pinch regression test. Implement and test the final rule: one-finger vertical page scroll remains natural at fit scale, two-pointer pinch owns the gesture while scaling, panning works once zoomed, pointer cancellation/end restores outer scrolling, and no stuck-scroll state occurs. Rebase on current `main` and do not merge the intentionally red test-only commit by itself.
- [ ] **P1 — Make Calendar layout presets structurally real rather than mostly cosmetic.** The 16 presets declare 11 `MoneyCalendarStructure` values, but the production Calendar currently has special handling only for ledger, bento, planner and minimal; summary-first, calendar-first, dashboard, glass and insights do not materially rearrange Calendar composition. Implement genuinely different information hierarchy/order/density for the approved structures while retaining the same financial semantics and always-visible daily EOD total.
- [ ] **P1 — Preserve the approved Calendar invariants across every layout.** Keep the daily end-of-day balance visibly anchored at the bottom of every day cell, keep the low-balance threshold control below the calendar grid, and keep monthly closing balance at the bottom of the Calendar page. Add tests that enforce those invariants across all 16 presets, portrait/wide modes and long currency values.
- [ ] **P1 — Remove hard-coded micro-text from day cells.** Default phone cells use labels around 6.5–8 logical pixels for EOD/event/detail text. Replace fixed micro-type with a responsive information-density strategy: prioritise date + EOD at fit scale, progressively reveal event detail at zoom, and maintain a readable minimum text size rather than depending on pinch zoom to make essential financial information legible.
- [ ] **P1 — Respect the platform text scaler instead of replacing it with a fixed app-only scaler.** `MoneyCalendarApp.builder` currently overwrites `MediaQuery.textScaler` with 0.92/1.0/1.14, suppressing the Android/iOS accessibility font-size setting. Combine the app preference with the platform scaler using a bounded accessibility-safe policy, then make Calendar grid/mode controls reflow without clipping at large text.
- [ ] **P1 — Add Flutter accessibility-guideline tests for the Calendar.** Run Android/iOS tap-target, labelled-target and contrast guidelines with semantics enabled, then add TalkBack/keyboard focus tests for day cells, month navigation, zoom controls, Calendar/Forecast/Activity mode switch, Add actions and day details. Flutter recommends at least 48×48 logical-pixel Android tap targets and explicit accessibility testing.
- [ ] **P1 — Give Calendar day semantics complete action/status context.** Day cells currently announce date, EOD balance, event count, low-balance and balance-check state but not the primary interaction or key movement summary. Add concise semantics hints/actions for opening the day and quick actions, distinguish unknown EOD from zero, and ensure planned/recorded/reset states can be understood without colour.
- [ ] **P1 — Make the Calendar/Forecast/Activity mode switch responsive.** Three icon+text buttons are forced into one Row. Rework this as a semantic segmented/navigation control that survives narrow screens, large platform text, translated labels and landscape without clipping or shrinking essential touch targets.
- [ ] **P1 — Correct Forecast’s headline time semantics.** The value labelled “Projected available cash” is the first forecast day’s closing balance, i.e. projected end-of-day rather than a live/current account balance. Label it explicitly (“Projected end of today” or equivalent) and keep real observed balances, projected balances and period-end balances visually distinct.
- [ ] **P1 — Make the Forecast chart interpretable without colour or visual inference.** Add labelled value scale/threshold, accessible text summary, low-balance markers and balance-reset descriptions. The current CustomPaint has start/end date labels and coloured lines but no numeric y-axis or semantic equivalent for screen-reader users.
- [ ] **P1 — Remove hard-coded white Forecast headline text.** `Projected available cash` currently uses `Colors.white` regardless of preset/brightness. Resolve foreground from the active theme/surface and add contrast tests across all 16 layouts, light/dark modes, user accents and high-contrast mode.
- [ ] **P1 — Keep an open day breakdown live after financial edits.** A phone Day breakdown dialog captures the original `DayProjection`; editing/deleting an item refreshes the parent Calendar but can leave the open dialog showing stale amounts/EOD until it is closed and reopened. Drive day detail from current projection state or close/reopen deterministically after a mutation.
- [ ] **P1 — Make preserved historical occurrences explicit when their source rule no longer exists.** Activity already explains this case, but Forecast source navigation can receive a null recurring source ID and silently switch to the Recurring page with nothing to edit. Show a historical read-only detail or clear explanation instead of a misleading navigation jump.
- [ ] **P1 — Add a complete Calendar visual/interaction test matrix.** Cover every preset at representative phone/tablet/wide sizes; February/31-day months; first-day Sunday/Monday arrangements; no balance, zero balance, negative balance and very large values; empty/busy days; anchors; bank records; low-balance states; 1.0–2.6 zoom; large text; high contrast; reduced motion; orientation changes; and Calendar/Forecast/Activity state preservation.
- [ ] **P2 — Replace the fixed first-80 Forecast truncation with explicit paging/expansion.** A long 12-month forecast can contain more than 80 upcoming movements; provide “Show more”/pagination or grouped dates so the list does not silently hide later items while still displaying the total count.

### Section 9 — Other app pages: Recurring, Balance, Debts & Settings

- [ ] **P0 — Replace the global currency-symbol toggle with a real dataset currency policy.** The app stores amounts only as minor-unit integers with no per-record currency, while Settings can instantly relabel every historical value from GBP to EUR/USD without conversion. Store an ISO currency code as financial-domain metadata; once financial data exists, either make the base currency immutable or require an explicit reviewed migration/conversion. Never silently relabel money.
- [ ] **P0 — Make region/bank-holiday changes prospective instead of rewriting history.** Recurring dates are generated using the current regional holiday rules for all dates, so changing England & Wales / Scotland / Northern Ireland can move past scheduled occurrences. Freeze historical recurrence state before a region change or make the regional-calendar choice effective-dated; clearly show the user-visible impact before applying it.
- [ ] **P0 — Make recurring-rule edit/pause/delete operations atomic with history freezing.** The UI currently freezes past occurrences and then performs the rule mutation as a separate operation. A failure between those writes can leave the old rule partially frozen or otherwise inconsistent. Apply freeze + edit/pause/delete in one transaction/change group with rollback and invariant tests.
- [ ] **P0 — Make Recurring Delete → Undo a true identity-preserving undo.** Current delete detaches preserved occurrences and removes the rule; Undo creates a brand-new recurring row starting today. That loses the original ID/sync UID/history linkage and can invalidate bank-match suppression. Prefer soft delete/tombstone or restore the exact record identity and relationships.
- [ ] **P0 — Prevent future-dated “real balance” checks.** The Balance page labels entries as current/real account amounts but its date picker allows dates through 2100. A future balance check becomes a trusted forecast anchor and can overwrite projected cash with a hypothetical figure. Restrict actual balance checks to today/past; model future scenarios separately.
- [ ] **P0 — Do not let the Balance page convert provider facts into manual data.** Bank-derived balance corrections currently expose “Edit balance check”, which loads them into the generic manual balance-check form; saving rewrites provenance as manual. Provider-derived anchors and account facts must be read-only canonical observations with separate reviewed override/correction actions.
- [ ] **P0 — Coordinate connected-account removal with banking lifecycle state.** Generic “Remove account” only marks an account inactive and clears its linked debt; it can leave provider identifiers/connection state intact. Connected accounts need an explicit disconnect/archive flow that stops future ingestion safely, preserves historical records, and never leaves an apparently removed account receiving bank updates.
- [ ] **P0 — Support multiple debt repayments on the same date.** `debt_repayments` has `UNIQUE(debt_id,payment_date)` and the UI uses `upsertRepayment`, so a second genuine payment on the same day replaces the first. Give each repayment a stable identity and permit multiple same-day actuals; edit/delete by repayment ID, not date.
- [ ] **P0 — Make Debt Delete → Undo restore the exact debt and all relationships.** Current Undo inserts a new debt ID and recreates child rows, but does not relink balance accounts that `deleteDebt` disconnected and cannot preserve sync identity/provenance. Use soft delete/tombstones or an exact transactional restore of the original identity, linked accounts and children.
- [ ] **P0 — Require current authentication for PIN/security-state changes and make secure-storage + database state fail-safe.** Changing or disabling the PIN currently needs only access to an unlocked Settings screen. Re-authenticate with current PIN/biometric before changing/removing protection, and treat secure-storage verifier changes plus the database `pin_enabled` flag as one recoverable state transition so a partial failure cannot create verifier/database mismatch.
- [ ] **P1 — Make screen-privacy and biometric setting changes transactional from the user’s perspective.** Screen privacy is persisted before the Android secure-window call completes; platform failure can leave Settings claiming protection is enabled when it is not. Apply platform state first/verify it, then persist, or roll back with a clear error. Handle biometric read/write failures similarly.
- [ ] **P1 — Give monthly recurring payments an explicit start/effective date.** Monthly rules currently hide the first/start-date picker and default `startDate` to today. Users need to be able to say when a monthly salary/bill actually begins, including a future first month, without relying on the due-day position relative to today.
- [ ] **P1 — Make recurring schedule fields contextual and unambiguous.** Rules such as “first working day” / “last working day” make the monthly due-day field irrelevant, yet the UI still presents both. Show only schedule inputs that affect the chosen recurrence/rule and explain effective-date behavior before save.
- [ ] **P1 — Define explicit same-day semantics for recurring edit/pause/resume.** History freezes only through yesterday, so an edit or pause today can change/remove today’s still-unrecorded occurrence. Offer/define “effective today” versus “from next occurrence” behavior and add regression tests around today’s matched/unmatched payment.
- [ ] **P1 — Preserve connected-account identity/type fields from accidental manual reclassification.** For connected accounts, provider account identity and provider-derived classification should not be freely rewritten through the generic account editor. Allow a user alias and deliberate local categorisation where safe, while keeping provider provenance immutable.
- [ ] **P1 — Add a non-destructive debt close/archive workflow.** The model supports `active`, but the UI offers only delete or paid-off-by-balance. Users need to stop future projections while retaining the debt and its history, with an explicit reopen path and no loss of recorded payments.
- [ ] **P1 — Add debt balance-correction history management.** “Update current balance” creates effective-dated debt anchors but the page does not expose a clear list/edit/delete workflow for correcting an erroneous statement balance. Show correction history with provenance and allow safe reversal/replacement.
- [ ] **P1 — Correct debt progress wording after balance corrections.** The card displays `original balance - current outstanding` as “recorded reduction”, but a lender balance correction can include interest, fees or other changes not represented by recorded repayments. Separate “change since opening balance” from “recorded repayments” and explain principal-only projection limits.
- [ ] **P1 — Apply appearance/settings changes through an explicit live-preview/apply model.** Most Appearance controls currently save immediately but tell the user they are “fully applied next time Money Calendar opens”, while layout selection rebuilds immediately. Use the approved miniature-preview + Apply workflow, make refresh deterministic, and preserve optional overrides rather than mixing immediate and next-launch semantics.
- [ ] **P1 — Add full widget/integration coverage for Recurring, Balance, Debts and Settings workflows.** Current page tests are mainly smoke-level presence checks. Add form validation, create/edit/cancel/delete/Undo, history preservation, connected-account restrictions, balance-check replacement, multiple same-day debt payments, debt corrections, PIN re-auth/failure paths, currency/region safeguards, large text, Back/dirty-state and all 16 layout families.
- [ ] **P2 — Make Recurring Duplicate predictable.** Duplicate currently changes the start date to today and resets the working-day rule to the direction default while copying other fields. Define which fields are intentionally copied/reset, show them before save, and avoid silently changing schedule semantics.
- [ ] **P2 — Remove the arbitrary first-24-payment limit from “Change future payment”.** For long-running small-payment debts, users cannot choose an effective payment beyond the first 24 projected installments. Support a date/payment picker or paged schedule without forcing users to edit the debt’s base rule.

### Section 10 — Layouts, themes, miniature previews & appearance system

- [ ] **P1 — Make all 16 presets genuinely different across the whole app, not just palette/navigation.** Calendar, Recurring, Balance, Debts and Settings should each use preset-specific information hierarchy, spacing, card composition, control placement and density while preserving the same financial semantics and accessibility invariants.
- [ ] **P1 — Make miniature/full previews faithfully render the production layout structure.** The current picker changes colours/navigation, but `_MiniCalendar` and `_DemoCalendar` use largely the same generic Calendar composition regardless of `calendarStructure`. Reuse the real design-system/layout composition with synthetic data so preview and applied UI cannot drift.
- [ ] **P1 — Separate preset selection from user overrides.** Persist the chosen preset and optional overrides (accent, brightness, density, surfaces/borders, navigation preferences, Calendar display, accessibility) as distinct state so selecting a preset has deterministic defaults without destroying deliberate accessibility/user customisation.
- [ ] **P1 — Add “Restore preset defaults”.** Reset only the current preset’s optional appearance overrides while preserving financial data and accessibility overrides that must take precedence over decoration.
- [ ] **P1 — Do not silently overwrite Theme mode when applying a layout.** `_chooseAppLayout` currently changes `themeMode` to the preset’s native light/dark value. Let the preview show the preset’s native recommendation, but preserve System/Light/Dark unless the user explicitly chooses to change it.
- [ ] **P1 — Rebuild Appearance around the approved control groups.** Use explicit sections: Presets; Colour & Brightness; Surfaces & Borders; Layout & Navigation; Calendar Display; Accessibility. Provide live preview where safe, then one Apply action for structural changes instead of mixing immediate-save and next-launch behavior.
- [ ] **P1 — Give the two wide-focused presets a deliberate landscape-first composition without hard-locking orientation by default.** Their previews and applied UI should clearly differ on wide screens, while retaining a safe portrait fallback for accessibility and device rotation.
- [ ] **P1 — Store stable preset identifiers instead of relying on list index.** `layout_style` currently maps directly to the ordered list index. Introduce stable IDs/keys and a migration so reordering, inserting or retiring presets cannot silently change an existing user’s chosen design.
- [ ] **P2 — Add preset design tokens for typography, spacing, icon treatment, surface depth and component geometry.** Reduce per-screen hard-coded dimensions and make each preset internally coherent rather than applying only colours/radii around otherwise shared widgets.

### Section 11 — Buttons, controls, forms & interaction consistency

- [ ] **P1 — Guarantee accessible hit targets independently of visual button height.** Some presets request visual button heights down to 38 logical pixels. Keep the intended visual geometry but enforce at least the platform-recommended interactive hit area for all buttons, nav destinations, icon actions and custom InkWells.
- [ ] **P1 — Create one reusable async-action guard.** Backup, restore, update install, security changes, imports and other async controls must disable/relabel while running so rapid taps cannot start duplicate operations or overlapping dialogs.
- [ ] **P1 — Standardise destructive actions.** Delete/reset/disconnect/disable-security controls should use consistent danger styling, plain-language consequence text, appropriate confirmation, and verified Undo/rollback semantics where the data model can support it.
- [ ] **P1 — Replace silent form rejection with visible inline validation.** PIN mismatch/length, Recovery passphrase mismatch/length, empty account names, invalid custom-backup frequency and similar cases currently leave Save doing nothing. Show field-level errors, focus the failing field and announce errors accessibly.
- [ ] **P1 — Give custom navigation/control surfaces full selected/focus semantics.** The custom top navigation and layout-picker cards use `InkWell` rather than semantic navigation widgets. Expose role, selected state, label, keyboard focus and activation consistently.
- [ ] **P1 — Apply the preset component system to every control family.** Filled/Outlined buttons are themed, but TextButton, IconButton, PopupMenu, Dropdown, Switch, chips, date controls and segmented/mode controls should also inherit consistent preset geometry/contrast without losing usability.
- [ ] **P1 — Add keyboard/focus traversal for wide/tablet layouts.** Define logical focus order, Enter/Space activation, Escape/Back behavior and visible focus indicators for navigation, forms, dialogs and menus.
- [ ] **P2 — Standardise loading, disabled, empty and unavailable states.** Every active-looking control must either perform its action or clearly explain why it is unavailable; avoid no-op buttons and ambiguous disabled states.
- [ ] **P2 — Add rapid-interaction regression tests.** Double-tap Save/Delete/Backup/Install, repeated tab switching and fast dialog open/close sequences must not duplicate financial writes or create overlapping routes.

### Section 12 — Accessibility

- [ ] **P0 — Preserve system Reduce Motion.** `MediaQuery.disableAnimations` is currently overwritten with the app’s `reduceAnimation` setting, so an OS-level reduce-motion request can be turned off by the app. Effective motion reduction must be `systemReduceMotion || appReduceMotion`, never weaker than the platform accessibility setting.
- [ ] **P0 — Complete the global text-scaling fix already identified in Section 8.** Do not replace the platform text scaler with 0.92/1.0/1.14. Compose the app preference with the system scaler using bounded, tested behavior so device accessibility font size remains authoritative.
- [ ] **P1 — Add Flutter Accessibility Guideline tests to every primary surface.** Run Android/iOS tap-target, labelled-target and contrast checks for Calendar, Recurring, Balance, Debts, Settings, onboarding, lock screen, backup/restore and the layout picker.
- [ ] **P1 — Add TalkBack acceptance tests/manual scripts.** Verify complete reading order, meaningful control labels, selected states, financial value context, dialog focus trapping/return, validation announcements and Calendar day semantics without relying on sight.
- [ ] **P1 — Make large-text layouts reflow instead of clipping.** Replace fixed-height app bars/nav strips/dialog compositions where necessary; verify at large system font/display scale with long currency values and all 16 presets.
- [ ] **P1 — Verify high contrast against composited surfaces, not only raw colour tokens.** Glass transparency, alpha highlights, gradients, disabled states and selected navigation must pass rendered contrast checks in light/dark/high-contrast modes.
- [ ] **P1 — Ensure status is never conveyed by colour alone.** Positive/negative, low-balance, connected/error, selected, recorded/planned and destructive states need text/icon/semantic distinctions that remain clear in grayscale and common colour-vision deficiencies.
- [ ] **P1 — Add keyboard/switch-access focus support.** Interactive custom surfaces need visible focus, deterministic traversal and activation semantics on tablets/desktops/accessibility switches even though Android touch remains the primary platform.
- [ ] **P2 — Announce important dynamic changes accessibly.** Save failures, backup completion, sync/update status, validation errors and financial recalculation results should be surfaced through semantic/live-region-friendly UI rather than transient visual-only snackbars where critical.

### Section 13 — Performance

- [ ] **P1 — Cache/batch Recurring next-occurrence calculations.** The Recurring page repeatedly generates holidays and up to ~1100 days of occurrences per rule during sort and row rendering, and calls the same calculation multiple times per item. Compute one bounded next-occurrence result per rule/change and reuse it.
- [ ] **P1 — Stop reloading the complete financial snapshot after every small mutation.** `MoneyCalendarHome._refresh` performs a full snapshot reload and month reprojection after each financial change. Move to domain/range-scoped invalidation and incremental repository updates while keeping correctness tests.
- [ ] **P1 — Move integrity/diagnostic database scans off the UI isolate.** “Verify data” and Help/App health currently call database verification synchronously from UI flows; run integrity/foreign-key checks through the database worker with progress/cancellation-safe UI.
- [ ] **P1 — Cache debt projections and avoid rendering unbounded future schedules on every rebuild.** Debt cards can generate up to thousands of future payments per debt. Compute summaries lazily and page/expand the detailed future schedule on demand.
- [ ] **P1 — Use lazy list/sliver builders for potentially long finance/history pages.** Recurring, debts, activity/history and future-payment lists should not construct every row eagerly once realistic multi-year datasets exist.
- [ ] **P1 — Enforce the profile-mode performance budgets defined in Section 6.** Measure startup, Calendar month change, first-open of each tab, long-list scrolling, Forecast, layout switching, backup/import and large-history interaction on representative real Android hardware/profile mode.
- [ ] **P2 — Add binary/app-size budgets.** Track APK/AAB size and native dependency growth; investigate regressions with Flutter size analysis so adding themes, native libraries or sync support cannot silently bloat releases.
- [ ] **P2 — Profile theme/layout rebuild cost.** Applying appearance changes should not rebuild/reload finance state unnecessarily; verify that purely visual changes stay below frame/jank budgets.

### Section 14 — Dependencies, libraries & supply chain

- [ ] **P1 — Align the declared SDK floor with the locked toolchain.** `pubspec.yaml` currently says Dart >=3.10, while `pubspec.lock` requires Dart >=3.12 and Flutter >=3.44. Either raise the declared minimum/toolchain documentation or deliberately select compatible dependency versions; CI and local setup must agree.
- [ ] **P1 — Add a vulnerability/license/SBOM gate.** Dependabot and `dart pub outdated` are useful but do not constitute a release security gate. Generate a dependency inventory/SBOM and fail or require review on known vulnerable, withdrawn, disallowed-license or unexpected native packages.
- [ ] **P1 — Review direct dependency updates one at a time with regression tests.** At audit time `crypto` 3.0.7 is newer than pinned 3.0.6 and `excel_plus` 2.23.0 is newer than 2.22.0. Do not bulk-upgrade; validate security, import fixtures, native permissions, build output and lockfile diffs for each change.
- [ ] **P1 — Treat Excel parsing as a high-risk input dependency.** Maintain malformed/adversarial workbook fixtures, size/resource limits and deterministic parser tests around every `excel_plus` update before accepting imported financial data.
- [ ] **P1 — Reassess and preferably remove `open_filex`.** It is only used to hand a verified APK to Android and has had no stable update for roughly 18 months. Extend the existing native Android method channel to launch the verified installer directly if that reduces permissions/supply-chain surface safely.
- [ ] **P1 — Document and verify sqlite3mc native provenance on every `sqlite3` upgrade.** Record the exact native source/build inputs used by the hook, verify encrypted database compatibility, and include open/migrate/backup/restore tests before accepting a new native asset.
- [ ] **P2 — Keep exact direct pins plus lockfile, but separate security updates from routine churn.** Dependabot security fixes should receive priority; routine package updates should be grouped/limited so they remain reviewable and do not destabilise financial logic.
- [ ] **P2 — Periodically justify every direct dependency.** Remove packages whose functionality can be implemented safely with Flutter/Dart/platform APIs already present, especially when they add native code, permissions or large transitive graphs.

### Section 15 — Tests, CI & verification

- [ ] **P1 — Make static-analysis warnings fail CI.** The workflow currently runs `flutter analyze --no-fatal-infos --no-fatal-warnings`, allowing warning-level regressions to pass. Promote warnings to failures and suppress only individually justified rules.
- [ ] **P1 — Add a real Android `integration_test/` suite.** The repository currently has 11 unit/widget test files and no integration-test directory. Exercise onboarding/lock, Calendar, recurring, balance, debt, backup/restore, import, layout switching and update handoff through the complete app on Android.
- [ ] **P1 — Add release-critical install/update/restore device tests.** Install a signed prior build, create synthetic data, update to the candidate APK, verify migration/data continuity/signature identity, restore a Recovery Backup, then verify reinstall/device-transfer behavior.
- [ ] **P1 — Add a device/API/form-factor matrix.** Cover Android API 24 minimum, a mid-level version and current target; representative phone/tablet/wide layouts; portrait/landscape; large text; high contrast; reduce motion and process recreation.
- [ ] **P1 — Add visual golden/screenshot tests for all 16 presets.** Capture representative Calendar plus Recurring/Balance/Debts/Settings screens at phone and wide sizes so structural/theme regressions are reviewable, while keeping synthetic data only.
- [ ] **P1 — Add code-coverage reporting with risk-based gates.** Require strong coverage for finance engine, migrations, backup/restore, sync metadata, security/auth and update verification rather than relying on a single global percentage.
- [ ] **P1 — Add dependency/security review to PR CI.** Fail or require approval for unexpected dependency/native-permission changes, vulnerable packages, lockfile mutations and Android manifest permission expansion.
- [ ] **P1 — Add deterministic format/lint checks.** Run `dart format --output=none --set-exit-if-changed` (or current equivalent) plus fatal analysis before tests/build to keep review noise and style drift out of functional changes.
- [ ] **P1 — Persist useful failure artifacts.** On integration/golden/performance failures, upload screenshots, Flutter timelines, test logs and privacy-safe diagnostics so CI failures can be diagnosed without reproducing private user data.
- [ ] **P2 — Add stress/flakiness runs for lifecycle/navigation/gesture tests.** Repeat the historically fragile startup, lock/background, layout switch and pinch/scroll cases under deterministic clocks rather than masking flakes with automatic retries.
- [ ] **P2 — Keep PR #22 draft/red until production pinch logic lands.** Rebase it onto current `main`, add the actual fix and passing regression tests, then merge only when the normal CI and new gesture acceptance criteria are green.

### Section 16 — Updates, releases, signing & installation

- [ ] **P0 — Never expose release-signing secrets to pull-request builds.** The current workflow runs on `pull_request` and uses repository release-signing secrets whenever present. Same-repository PR workflows can access repository secrets. PRs must always build unsigned/debug/test artifacts; release signing must be impossible outside a protected trusted release event.
- [ ] **P0 — Isolate signing from arbitrary Flutter/Gradle/build-hook execution.** The current `flutter build apk/appbundle --release` runs while keystore/password secrets are in the environment, so project/dependency/native build code executes in the same secret-bearing step. Build unsigned release artifacts first, then sign in a minimal isolated signing job/step that does not execute project build scripts.
- [ ] **P0 — Put signing keys in a protected release environment and protect `main`.** Require approved release events/branch or tag rules before environment secrets are exposed; the repository currently reports `main` as unprotected. No trusted signed artifact should be produced from an unreviewed mutable branch.
- [ ] **P1 — Make Stable/Test update channels real security boundaries.** `update_channel` currently changes Settings text only; the APK verifier accepts any newer same-signed APK. Publish signed/verified channel metadata and refuse test builds when Stable is selected unless the user explicitly opts into the test channel.
- [ ] **P1 — Establish one release-version source of truth.** Version is manually duplicated across `pubspec.yaml`, `build.gradle.kts`, `app_metadata.dart`, workflow checks and artifact names. Generate/derive these from one version manifest and fail if generated files drift.
- [ ] **P1 — Publish a versioned signed release manifest.** Include package ID, versionName/versionCode, channel, minimum/maximum compatible database schema, signer fingerprint and APK SHA-256. The app’s update flow should display and validate this metadata before installation.
- [ ] **P1 — Add build provenance and SBOM attestation where the GitHub plan supports private-repo attestations.** Otherwise publish equivalent signed provenance/SBOM alongside the private release artifact. Verification must be part of the release/consumer procedure, not merely generated.
- [ ] **P1 — Move trusted releases out of ephemeral workflow artifacts.** Publish approved signed builds to a durable private release location/tag with release notes, checksums/provenance and clear distinction from CI/test artifacts; retain workflow artifacts only for review/testing.
- [ ] **P1 — Add post-update health confirmation and rollback/recovery policy.** On first launch after update, verify schema, database integrity and critical invariants before marking the update successful. Preserve the verified pre-update Safety/Recovery state and document what happens if the new build cannot start after a migration.
- [ ] **P1 — Improve the update UX without silently adding Internet permission.** The current flow sends the user to the private GitHub Actions page, requires manual download, then manual file selection. Keep the current local verifier, but design a lower-friction signed-manifest/download path only after explicit approval for networking/privacy changes.
- [ ] **P1 — Show release notes and exact identity before install.** Display current → candidate version/build, channel, signer verification, checksum/provenance status, database-migration impact and user-visible changes before the final Android installer handoff.
- [ ] **P2 — Reassess release-only `REQUEST_INSTALL_PACKAGES` as part of the final distribution design.** Keep it only if the chosen private update flow genuinely needs it and the distribution policy permits it; otherwise use a safer Android-supported installation handoff.

