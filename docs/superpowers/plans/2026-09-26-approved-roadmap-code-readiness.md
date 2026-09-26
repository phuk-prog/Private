# Approved Roadmap Code-Readiness Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement the approved Money Calendar roadmap on an isolated branch so the source is ready for a future release without changing the visible app version, Android build code, package version, signing identity, or triggering a release build.

**Architecture:** Deliver the roadmap in five coherent phases matching the approved roadmap delivery order. Preserve the encrypted local SQLite database as authoritative, add migrations only when required by completed data-model work, move new finance semantics into focused domain services instead of adding more logic to UI files, and keep optional networking/notifications visibly opt-in. Existing delivered work is retained rather than reimplemented.

**Tech Stack:** Flutter/Dart, sqlite3/sqlite3mc, flutter_test, existing secure-storage/local-auth/file-picker stack, GitHub Actions checks.

**Spec:** `docs/MONEY_CALENDAR_APPROVED_ROADMAP.md`

## Global Constraints

- Work only on the isolated `roadmap-code-ready` branch until review/merge.
- Keep `appDisplayVersion = '0.05'`, `androidBuildCode = 5`, and `pubspec.yaml` version `0.0.5+5` unchanged.
- Do not create a release, tag, APK handoff, Play/Google registration dependency, or release-version upgrade in this work.
- Preserve package id `uk.local.moneycalendar.money_calendar` and signing identity.
- Encrypted local SQLite remains authoritative; manual finance use remains fully offline.
- No ads, analytics, telemetry, cloud AI categorisation, hidden remote services, bank passwords/PINs, or secrets in source/logs/fixtures.
- Financial behaviour must not change silently; every finance-rule/schema change gets migration and invariant tests first.
- Existing exact decimal-to-minor-unit parsing remains the only interactive money-entry conversion path.
- Existing Calendar zoom/pan, day totals, event indicators, future-day styling, Today recentering, long-press actions and semantics remain intact.
- Existing provider-neutral connected-banking foundation remains read-only; live provider credentials/networking are not introduced accidentally.
- Accessibility overrides theme decoration; target interactive controls at >=48dp where platform/layout constraints permit.
- Destructive or migration-sensitive actions require preview, explicit confirmation as appropriate, and recoverability.
- The committed `local_app/pubspec.lock` must remain reproducible; dependency additions require a deliberate lockfile update and security review.

## Already Delivered — Do Not Reimplement

- Pinned Flutter dependency lockfile and CI lockfile enforcement.
- Provider-neutral connected-banking semantic foundation, pending/booked separation, reconciliation provenance and lifecycle scaffolding.
- Exact financial input parsing and validation for interactive editors.
- Calendar native pinch zoom/pan, accessible zoom controls, progressive detail, Today recentering, event indicators, future-day styling, long-press actions and accessibility semantics.
- Screen privacy persisted default is off and database migration/test coverage exists; preserve the current explicit default.

## Review Focus

1. Any schema migration must preserve all existing money, recurring, debt, balance, banking and backup data and remain rollback-safe.
2. Transfers, balance corrections, liability payments and planned/actual values must be classified once and used consistently by Calendar, reports, imports and reconciliation.
3. Multi-currency must preserve original amount/currency and never silently convert using a current rate for historical data.
4. Backup/restore and destructive actions must never leave a partially mutated finance database after failure.
5. Optional sync/notifications/banking must never make core finance use network-dependent or expose private data without explicit user action.

---

## Phase 1 — Safety and Data Foundation

### Task 1: Shared transaction classification

**Files:**
- Create: `local_app/lib/finance/transaction_classification.dart`
- Modify: `local_app/lib/models.dart`
- Modify: `local_app/lib/engine.dart`
- Modify: `local_app/lib/services/banking_foundation.dart`
- Test: `local_app/test/transaction_classification_test.dart`
- Test: `local_app/test/engine_test.dart`

**Interfaces:**
- Produces `enum FinancialRecordClass { income, spending, transfer, balanceCorrection, liabilityPayment, planned }` and deterministic classification helpers used by all downstream reporting/import/reconciliation code.

- [ ] Write failing tests for transfers, balance corrections, cash-to-liability payments, normal income/spending and planned values.
- [ ] Run focused tests and verify expected failures.
- [ ] Implement classification helpers and replace duplicated ad-hoc classification in touched code.
- [ ] Run focused tests and existing engine/banking tests.

### Task 2: Durable History & Undo infrastructure

**Files:**
- Create: `local_app/lib/history/history_models.dart`
- Create: `local_app/lib/history/history_service.dart`
- Modify: `local_app/lib/database.dart`
- Modify: `local_app/lib/features/recurring/recurring_tab.dart`
- Modify: `local_app/lib/features/debts/debts_tab.dart`
- Test: `local_app/test/history_service_test.dart`
- Test: `local_app/test/database_test.dart`

**Interfaces:**
- Produces append-only history entries with entity type/id, action, before/after payload, reversibility and compensating-action metadata.
- Replaces recurring/debt delete Undo reconstruction; undo restores exact persisted fields rather than recreating with `DateTime.now()` or guessed values.

- [ ] Write failing delete/undo tests preserving recurring start date and complete debt state.
- [ ] Add migration/table for durable history and exact snapshots needed for safe undo.
- [ ] Implement transactional history recording and safe compensation.
- [ ] Replace existing recurring/debt reconstruction Undo paths.
- [ ] Run database/history/widget tests.

### Task 3: Backup guarantees and bounded retention

**Files:**
- Create: `local_app/lib/services/backup_verifier.dart`
- Create: `local_app/lib/services/backup_retention.dart`
- Modify: `local_app/lib/backup_service.dart`
- Modify: `local_app/lib/database.dart`
- Modify: `local_app/lib/features/settings/settings_tab.dart`
- Test: `local_app/test/backup_service_test.dart`
- Test: `local_app/test/database_test.dart`

**Interfaces:**
- Produces verified-backup result containing checksum, reopen/integrity result, semantic validation result, created time and size.
- Enforces bounded retention for automatic Recovery Backups and Safety Backups without deleting the only verified restore point.

- [ ] Write failing verification/retention/failed-restore rollback tests.
- [ ] Implement reopen + SQLite integrity + semantic checks + checksum verification.
- [ ] Make large recovery export copy/stream in bounded memory where platform APIs permit.
- [ ] Apply one retention policy to automatic and safety snapshots.
- [ ] Expose last verified Recovery Backup/health in Settings.
- [ ] Fix duplicated Recovery Backup help copy while touching this area.

### Task 4: Shared form validation and unsaved-change guard

**Files:**
- Create: `local_app/lib/forms/financial_form_validation.dart`
- Create: `local_app/lib/forms/unsaved_changes_guard.dart`
- Modify: recurring/debt/balance/Calendar money editors as touched by later tasks.
- Test: `local_app/test/financial_form_validation_test.dart`
- Test: relevant widget tests.

**Interfaces:**
- Produces reusable exact-money validation, required-field state and navigation protection; Save/Apply is disabled until valid.

- [ ] Write tests for empty/invalid/too-many-decimal/valid values and dirty-form navigation.
- [ ] Implement reusable validation/guard widgets/helpers.
- [ ] Migrate current financial editors without changing finance semantics.

---

## Phase 2 — Core Financial Model

### Task 5: Account inclusion, thresholds, reconciliation status and currency foundation

**Files:**
- Create: `local_app/lib/finance/money.dart`
- Create: `local_app/lib/finance/account_policy.dart`
- Modify: `local_app/lib/models.dart`
- Modify: `local_app/lib/database.dart`
- Modify: `local_app/lib/engine.dart`
- Modify: `local_app/lib/features/balance/balance_tab.dart`
- Test: `local_app/test/money_test.dart`
- Test: `local_app/test/account_policy_test.dart`
- Test: `local_app/test/database_test.dart`
- Test: `local_app/test/engine_test.dart`

**Interfaces:**
- Adds explicit ISO currency code to accounts/transactions while preserving original minor-unit amounts.
- Adds per-account Calendar inclusion, optional per-account low-balance threshold with global inheritance, and reconciliation status (`upToDate`, `needsChecking`, `differenceFound`).
- Existing `other_asset` data migrates to a non-Calendar/net-worth classification without loss.

- [ ] Write migration and finance-invariant tests first.
- [ ] Add schema migration preserving legacy global symbol as the base/reporting currency mapping.
- [ ] Implement account inclusion and threshold inheritance.
- [ ] Update Calendar available-cash computation to include only eligible cash accounts.
- [ ] Keep long-term assets out of Calendar cash and expose them for Net Worth.

### Task 6: Atomic transfers and split semantics

**Files:**
- Create: `local_app/lib/finance/transfer_service.dart`
- Modify: `local_app/lib/models.dart`
- Modify: `local_app/lib/database.dart`
- Modify: `local_app/lib/engine.dart`
- Test: `local_app/test/transfer_service_test.dart`
- Test: `local_app/test/engine_test.dart`

**Interfaces:**
- Produces atomic linked two-sided transfer records with stable transfer id/group id.
- Transfer principal is neutral for income/spending; explicit cross-currency fee is spending.
- Own-account detection returns a suggestion only; never silently reclassifies imported records.

- [ ] Write atomicity/idempotency/classification tests.
- [ ] Add transfer-link persistence and migration.
- [ ] Implement manual transfer creation/edit/delete as one database transaction.
- [ ] Add deterministic bank/import matching hooks that cannot duplicate cash movement.

### Task 7: Safe-to-spend, goals/reserves/refunds and planning period

**Files:**
- Create: `local_app/lib/finance/safe_to_spend.dart`
- Create: `local_app/lib/finance/planning_models.dart`
- Modify: `local_app/lib/database.dart`
- Modify: `local_app/lib/engine.dart`
- Modify: `local_app/lib/features/calendar/calendar_tab.dart`
- Modify: Settings Calendar & Planning page created in Phase 3.
- Test: `local_app/test/safe_to_spend_test.dart`
- Test: `local_app/test/planning_models_test.dart`

**Interfaces:**
- Conservative default Safe-to-spend includes confirmed/expected regular income and known commitments, excludes uncertain refunds/reimbursements/forecast money until received, and subtracts virtual earmarks/reserves without changing account balances.
- Supports Calendar month or user-selected payday cycle; never guesses payday source.

- [ ] Write safe-to-spend tests for pending outgoing/incoming, refunds, reserves, internal transfers and projected shortfall.
- [ ] Add storage for goals/sinking funds, reserves and refunds/reimbursements.
- [ ] Implement planning engine and settings persistence.
- [ ] Add compact optional Calendar Safe-to-spend display.

### Task 8: Debt interest/APR/promo/minimum-payment model

**Files:**
- Create: `local_app/lib/finance/debt_projection.dart`
- Modify: `local_app/lib/models.dart`
- Modify: `local_app/lib/database.dart`
- Modify: `local_app/lib/features/debts/debts_tab.dart`
- Test: `local_app/test/debt_projection_test.dart`

**Interfaces:**
- Blank APR remains principal-only and labelled as such.
- Supports optional APR/fees, promotional periods, variable minimum rules and extra-payment scenarios without mutating real data until Apply.
- Actual lender balance corrections remain authoritative.

- [ ] Write principal-only/interest/promo/minimum/final-payment-cap tests.
- [ ] Add migration fields/tables.
- [ ] Implement deterministic projection service.
- [ ] Wire factual sort views and scenario comparisons.

---

## Phase 3 — Core UI, Navigation, Settings and Accessibility

### Task 9: Recurring and Debt dashboard/detail/editor separation

**Files:**
- Create: `local_app/lib/features/recurring/recurring_editor_page.dart`
- Create: `local_app/lib/features/recurring/recurring_detail_page.dart`
- Create: `local_app/lib/features/debts/debt_editor_page.dart`
- Create: `local_app/lib/features/debts/debt_detail_page.dart`
- Modify: `recurring_tab.dart`, `debts_tab.dart`
- Test: `local_app/test/page_smoke_test.dart` plus focused widget tests.

- [ ] Add failing navigation/state-preservation tests.
- [ ] Split list/dashboard from add/edit.
- [ ] Add recurring groups Due soon/Later/Paused/Ended and monthly summary.
- [ ] Add Fixed/Estimated, per-occurrence exceptions, optional account assignment and reminder metadata.
- [ ] Add debt dashboard totals, original→current→paid and payoff timing labels.

### Task 10: Calendar detail, Forecast scrubber and Activity grouping

**Files:**
- Modify: `local_app/lib/features/calendar/calendar_tab.dart`
- Create: `local_app/lib/features/calendar/day_breakdown_page.dart`
- Create: `local_app/lib/features/calendar/forecast_view.dart`
- Create: `local_app/lib/features/calendar/activity_view.dart`
- Test: focused Calendar widget tests.

- [ ] Preserve every day-cell end-of-day total and existing zoom behavior.
- [ ] Add actionable deterministic running-balance breakdown with source/account context.
- [ ] Add Forecast scrubber with exact date/balance, threshold/check markers, payday-cycle range and What-if entry.
- [ ] Group Activity by day with Money in, Money out and Net plus approved filters.

### Task 11: Settings information architecture and live appearance preview

**Files:**
- Create full-page settings modules under `local_app/lib/features/settings/` for Appearance, Calendar & Planning, Security & Privacy, Backup & Sync, Updates, Data & History, Help/Diagnostics/About, and Connected Banking status.
- Modify: `settings_tab.dart`
- Modify: `layout_designs.dart`
- Test: `local_app/test/layout_designs_test.dart` and settings widget tests.

- [ ] Add lightweight category hub and full-page routes.
- [ ] Implement true live preview with Apply/Cancel exact restoration and Restore preset defaults affecting visuals only.
- [ ] Keep all 16 structurally distinct presets and local favourites/recent presets/custom overrides.
- [ ] Add optional automatic system/scheduled light/dark preset switching.
- [ ] Move currency/date configuration outside Appearance.

### Task 12: Global navigation/search/Quick Add/accessibility

**Files:**
- Modify: `local_app/lib/app/app_shell.dart`, `home.dart`, `layout_designs.dart`
- Create: `local_app/lib/features/search/global_search_page.dart`
- Create: `local_app/lib/features/quick_add/quick_add_sheet.dart`
- Test: navigation/search/accessibility widget tests.

- [ ] Keep exactly five primary destinations.
- [ ] Add layout-adaptive Quick Add and local app-wide search/direct jump.
- [ ] Preserve originating month/day/zoom/filter/search/scroll context where practical.
- [ ] Make Android Back follow route history without tab-switch loops.
- [ ] Remediate controls below the 48dp floor and verify text scaling, semantics, focus/keyboard and reduced motion/transparency behavior.

---

## Phase 4 — Data Workflows, Review, Reports, Scenarios and Net Worth

### Task 13: Import Centre and import batches

**Files:**
- Create: `local_app/lib/import/import_models.dart`
- Create: `local_app/lib/import/import_service.dart`
- Create: `local_app/lib/features/import/import_centre_page.dart`
- Modify legacy Excel importer only behind the new batch/preview boundary.
- Modify: `local_app/lib/database.dart`
- Test: import preview/duplicate/rollback tests.

- [ ] Add traceable import batch persistence and rollback consequences.
- [ ] Default to merge/reconcile; replacement limited to restore/migration.
- [ ] Deterministically skip only high-confidence duplicates; route possible duplicates to review.
- [ ] Add CSV, OFX/QFX and CAMT parsers where feasible with reusable profiles and schema-change revalidation.

### Task 14: Review Inbox, rules, splits, notes/tags

**Files:**
- Create review/rules domain services and pages.
- Modify database/models.
- Test deterministic classification, split-total preservation and transfer/debt semantics.

- [ ] Add ambiguous/unmatched Review Inbox.
- [ ] Add local deterministic categorisation rules created only by deliberate user action.
- [ ] Add splits that preserve original total exactly.
- [ ] Add universal notes/tags to relevant records and global search indexing.

### Task 15: Reports/watchlists/history views and What-if scenarios

**Files:**
- Create report, watchlist and scenario domain services/pages.
- Reuse `transaction_classification.dart` and planning engine.
- Test actual/planned separation, prior-period comparison and atomic scenario Apply.

- [ ] Historical reports default to actuals; planned is explicit overlay.
- [ ] Exclude transfers, balance corrections and cash-to-liability payments from spending.
- [ ] Add watchlists that alert but never block spending or silently alter Safe-to-spend.
- [ ] Add saved hypothetical-delta scenarios with persistent scenario mode and selective atomic Apply.

### Task 16: Net Worth

**Files:**
- Create: `local_app/lib/features/net_worth/net_worth_page.dart`
- Create: `local_app/lib/finance/net_worth.dart`
- Modify database/models.
- Test asset/link/history and Calendar isolation invariants.

- [ ] Add manual asset/liability categories and dated valuation history.
- [ ] Link existing debts by reference rather than duplication.
- [ ] Ensure revaluation/sale never creates Calendar cash automatically.

---

## Phase 5 — Recovery, Alerts and Optional Local Integration

### Task 17: App Health, Offline Help and Alerts Centre

**Files:**
- Extend `services/local_diagnostics.dart`.
- Create local help/alerts models/services/pages.
- Test privacy-safe diagnostic output and alert lifecycle.

- [ ] Cover database relationships, backup health, secure storage, migrations, signer, storage and permission/configuration checks.
- [ ] Add searchable Offline Help with contextual links.
- [ ] Add in-app Alerts Centre independent of OS notification availability.

### Task 18: Local-only notifications

**Files:**
- Dependency change only after current-package/platform review.
- Create notification service and tests.
- Android manifest changes must request only the minimum permission and avoid exact-alarm privilege unless proven necessary.

- [ ] Verify maintained Flutter notification option and Android permission behavior before dependency change.
- [ ] Keep notifications opt-in/off by default; request permission only when enabled.
- [ ] Default lock-screen content to generic/private; detailed content is explicit opt-in.
- [ ] No cloud push.

### Task 19: Same-WiFi sync foundation and pairing

**Files:**
- Create transport-independent sync domain under `local_app/lib/sync/`.
- Reuse existing stable sync metadata.
- Create paired-device UI/settings and tests.
- Network permission/transport activation is isolated and visibly optional.

- [ ] Implement QR/one-time-code pairing with per-device cryptographic identity.
- [ ] Foreground-only sync on open/resume plus Sync now; no persistent background service.
- [ ] Create Safety Backup before incoming sync.
- [ ] Use record/delta sync; conflicts require review rather than overwrite.
- [ ] Keep PIN/biometric/keys/backup paths/permissions device-local.
- [ ] Add paired-device status/Forget device and optional both-devices-unlocked requirement.

### Task 20: Update-readiness UI and final regression gate

**Files:**
- Modify updater/settings UI only; do not change version/build metadata.
- Add regression coverage for migrations, backup/restore, import rollback, accessibility and critical install/update/recovery flows.

- [ ] Show version/build, notes, migration impact, signer, compatibility and verified pre-update backup before install.
- [ ] Keep Stable/Test channels strictly separated; Stable default and Test explicit opt-in.
- [ ] Keep installation user-confirmed and existing package/signer/newer-build verification mandatory.
- [ ] Re-run all static/unit/widget/security/privacy checks available in CI.
- [ ] Confirm `app_metadata.dart` and `pubspec.yaml` still report 0.05/build 5/0.0.5+5.
- [ ] Update `MONEY_CALENDAR_CONTEXT.md` only for work actually implemented and verified.

## Execution Order and Commit Boundaries

Implement tasks in numeric order, with one coherent commit per task or tightly coupled test/code pair. Do not stack later phases on a failing task. Re-check branch head before each write batch. Open a draft PR once the first executable task is ready so CI can verify static analysis/tests without publishing a release artifact; inspect the workflow first to ensure PR checks cannot publish an official APK.

## Completion Definition

This branch is code-ready only when all applicable tasks are implemented, migrations are covered by rollback/restore tests, finance invariants pass, accessibility-critical flows are tested, security/privacy checks pass, and no app/version/build/release metadata was advanced. A future release/version bump is a separate explicit task.
