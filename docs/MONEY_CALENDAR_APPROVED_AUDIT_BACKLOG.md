# Money Calendar — Approved Audit Implementation Backlog

Date: 2026-09-26

All findings below came from the completed 16-section full app audit and were approved for implementation on 2026-09-26. This file preserves the approved audit work after removal from the active review queue.

Current-state notice (2 October 2026): historical progress sections, counters, PR references and deferred/source-only instructions below describe their dated snapshots. Use `MONEY_CALENDAR_AUDIT_STATE.json` for changing item status and `../MONEY_CALENDAR_CONTEXT.md` for current execution policy. The state snapshot checked on 2 October records 39 not yet implemented and 99 not yet verified; a successful CI run does not by itself close every outstanding audit requirement. The user now authorizes merging the current update automatically after its exact head passes all required checks and signed APK verification/delivery gates; older no-merge instructions do not govern that authorized update.


## Priority 0 — Upload-efficiency and modularisation foundation

This user-approved engineering improvement must be completed **before continuing ordinary audit implementation**, because it reduces the size, conflict risk and review cost of nearly every later automated change. It is implementation infrastructure and does **not** add to or subtract from the original 200-audit-item counts.

Work in this order:

1. **Separate static audit specification from changing audit state.** Keep this approved backlog mostly immutable. Add a small machine-readable audit-state/checkpoint file for per-item implementation/verification state, counters, latest commit and current stage. Stop appending routine batch history to this large backlog/context.
2. **Split the highest-change large UI files at stable feature boundaries without changing behaviour.** Prioritise Calendar (~99 KB), Settings (~74 KB) and layout/theme code (~54 KB). Keep public behaviour and financial rules unchanged; initially use conservative Dart parts/imports where that avoids risky rewrites.
3. **Split oversized tests alongside their domains.** Prioritise the large database test file (~95 KB) and other repeatedly edited broad smoke suites so small changes update focused tests rather than monolithic files.
4. **Modularise the database layer only behind existing financial/migration tests.** Split by real responsibilities (migrations, finance snapshot/repositories, recurring, debts, preferences, backup/audit) rather than arbitrary file size. Do not combine this refactor with financial-rule/schema changes.
5. **Then resume the approved audit backlog** using smaller independently changeable modules. Prefer focused file edits and atomic commits; avoid touching large static/context files unless their authoritative content genuinely changes.

Acceptance criteria for this foundation:
- routine implementation batches update the small state/checkpoint file instead of rewriting the ~134 KB approved backlog;
- the large Calendar/Settings/layout files are decomposed into cohesive units with no user-visible behaviour change;
- database modularisation preserves schema, migrations and financial invariants and is covered by existing/focused tests;
- CI/build paths and imports remain deterministic;
- rollback is possible as coherent commits;
- full deferred verification remains required before any refactor is considered verified.

See `docs/MONEY_CALENDAR_UPLOAD_EFFICIENCY_PLAN.md` for the implementation boundaries and sequencing.

## Reconciled progress — 27 September 2026

Reviewed development branch: `audit-implementation-source-only`, source commit [`eb7d289`](https://github.com/phuk-prog/Private/commit/eb7d28979ce41086789a6f5444e2ff6de68a3d44).

**200 audit items: 33 complete, 84 partial, 83 open/unverified. Remaining: 167.**

- Complete means the requested implementation is present with focused test evidence or direct structural inspection and passing CI. It does not mean merged, released, or Android-device acceptance-tested.
- Partial means relevant work exists but the original requirement or explicitly required verification is incomplete.
- Open/unverified means there is no sufficient evidence to close the item. It must not be reported as definitely untouched.
- Partial and open/unverified items retain unchecked boxes. Count remaining as all unchecked items.
- These are the original 200 audit entries, including overlapping requirements; they are not 200 equally sized or independent features.
- All 16 sections still contain remaining work.
- The reviewed source passed [CI run 36337395557](https://github.com/phuk-prog/Private/actions/runs/36337395557): 198 unit/widget tests, analysis, and the Android debug verification build. Signing/release jobs were skipped on this PR run.
- Test-only run 36337110875 reproduced both linked-debt partial-write cases and the root-dialog privacy gap (195 existing tests passed). The reviewed source fixes all three regressions.
- GitHub checks at reconciliation time: `main` at `c88b7b8f771bd06cca366537322ee83a1e59fffa` is unprotected; the repository ruleset list is empty; [PR #22](https://github.com/phuk-prog/Private/pull/22) is open and draft.
- This reconciliation does not replace the final 16-section re-audit or device/release acceptance checks.

| Section | Total | Complete | Partial | Open / unverified | Remaining |
|---|---:|---:|---:|---:|---:|
| 1 | 8 | 5 | 2 | 1 | 3 |
| 2 | 11 | 3 | 4 | 4 | 8 |
| 3 | 10 | 4 | 5 | 1 | 6 |
| 4 | 13 | 0 | 9 | 4 | 13 |
| 5 | 17 | 0 | 6 | 11 | 17 |
| 6 | 17 | 1 | 8 | 8 | 16 |
| 7 | 17 | 2 | 6 | 9 | 15 |
| 8 | 19 | 4 | 8 | 7 | 15 |
| 9 | 22 | 9 | 6 | 7 | 13 |
| 10 | 9 | 0 | 5 | 4 | 9 |
| 11 | 9 | 0 | 7 | 2 | 9 |
| 12 | 9 | 2 | 4 | 3 | 7 |
| 13 | 8 | 0 | 1 | 7 | 8 |
| 14 | 8 | 0 | 4 | 4 | 8 |
| 15 | 11 | 1 | 3 | 7 | 10 |
| 16 | 12 | 2 | 6 | 4 | 10 |
| **Total** | **200** | **33** | **84** | **83** | **167** |

Priority for continuation: unresolved P0 data-loss/security items, including restore/domain validation, sensitive async re-authentication and protected release controls. Do not reopen completed items without new evidence.

## Continuing implementation count — 27 September 2026

User-supplied baseline at `70cc856`: **103 not yet implemented / 167 not yet verified**.
This batch uploads S06-06, S13-07 and S15-06: **100 not yet implemented / 167 not yet verified**.
This is an implementation-upload counter, not a claim that partial acceptance or
verification gaps are closed. The historical reconciliation table above remains
at its stated reviewed commit. All three audit checkboxes remain unchecked.

Next smaller batch uploads S07-08: **99 not yet implemented / 167 not yet verified**.
It also fixes non-advancing counter loops encountered in the touched layout
previews, which could otherwise hang preview construction. No validation ran
for this batch, as explicitly requested; all changes remain unverified.

Next three-item source batch uploads S06-15, S04-10 and S10-04:
**96 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Preferences are batched per root rebuild; persistent caching and
streamed/device-calibrated backup export remain explicitly outstanding.
Restore preset defaults preserves accessibility. No checks ran.

Next three-item source-only test/accessibility batch uploads S11-09, S12-03 and S12-04:
**93 not yet implemented / 167 not yet verified** on the implementation-upload
counter. This batch adds tests/manual acceptance evidence only and changes no
finance logic, database schema, permissions or signing behavior. Checks remain deferred.

Next three-item custom-control accessibility batch uploads S11-01, S11-05 and S12-08:
**90 not yet implemented / 167 not yet verified** on the implementation-upload
counter. It adds explicit 48×48 custom hit bounds, selected/button semantics and
deterministic picker focus order. No finance/data/security behavior changes; checks remain deferred.

Next three-item appearance consistency/performance batch uploads S09-19, S10-06 and S13-08:
**87 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Appearance controls now use deterministic live root refresh, approved
group ordering, and a regression that prevents visual rebuilds from decoding finance again. Checks remain deferred.

Next three-item dependency/provenance batch uploads S14-02, S15-07 and S16-07:
**84 not yet implemented / 167 not yet verified** on the implementation-upload
counter. It adds a standard-library dependency policy gate, deterministic
CycloneDX SBOM evidence and carries the SBOM into signed-release artifacts. Live vulnerability/license data and signed provenance remain deferred.

Next two-item UI consistency/accessibility batch uploads S11-06 and S12-07:
**82 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Preset theming now covers additional Material control families and
low-balance day detail has explicit icon/text status independent of colour. Checks remain deferred.

Next three-item device/layout stress batch uploads S12-05, S15-04 and S15-10:
**79 not yet implemented / 167 not yet verified** on the implementation-upload
counter. It adds all-preset large-text/wide source coverage, repeated lifecycle/
zoom/layout stress and an explicit Android API/form-factor acceptance matrix. Device execution remains deferred.

Next three-item form/accessibility batch uploads S09-20, S11-04 and S12-09:
**76 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Recurring/Debt forms now use inline focused validation with semantic live
regions, and widget coverage includes a persisted Recurring create/delete/Undo flow. Checks remain deferred.

Next three-item wide/focus/contrast batch uploads S10-07, S11-07 and S12-06:
**73 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Wide presets gain a pinned landscape workspace, rail/drawer focus groups
are explicit, and rendered high-contrast checks cover all 16 presets. Checks remain deferred.

Next three-item Calendar interaction/matrix batch uploads S08-05, S08-07 and S08-18:
**70 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Production pinch/page-scroll ownership is explicit and the synthetic
Calendar matrix now spans all presets, core balance states, month shapes and zoom ownership. Checks remain deferred.

Next three-item navigation/design/async batch uploads S07-14, S10-09 and S11-02:
**67 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Navigation resize/Back regressions, structural design tokens and a shared
keyed async-action guard are now source-implemented. Checks remain deferred.

Next three-item Back/navigation-safety batch uploads S07-04, S07-05 and S07-09:
**64 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Contextual history, dirty-editor PopScope protection and explicit Android
predictive-Back opt-in are now source-implemented. Checks/device acceptance remain deferred.

Next three-item route/pageless batch uploads S07-06, S07-13 and S07-17:
**61 not yet implemented / 167 not yet verified** on the implementation-upload
counter. Substantial Settings categories are route-backed, lock coverage includes
those routes, and full pages share the Reduce-Motion-aware route policy. Checks remain deferred.

## Batch-upload mode — 27 September 2026

The user requested all pending implementation uploads before checks. PR #23 is draft. The workflow skips automatic CI only for draft PRs from `audit-implementation-source-only`; marking this PR ready for review triggers the full pipeline. Other PRs, main pushes and manual dispatches retain checks. Keep uploaded-but-unverified items unchecked and separate from the 33 verified completions. Do not merge main or publish a release.

## Completion rule

After the approved audit backlog is implemented, run the complete 16-section full app audit again from the current GitHub `main` state. Re-check security/privacy, data safety, financial correctness, backup/restore, sync, startup, navigation, every page, layouts/themes, controls, accessibility, performance, dependencies, tests/CI and updates/releases. Do not treat implementation as complete until the re-audit is clean or every remaining finding is explicitly documented and prioritised.

### Section 1 — Security & privacy

Evidence reviewed: [lib/secure_auth.dart](../local_app/lib/secure_auth.dart), [lib/app/bootstrap.dart](../local_app/lib/app/bootstrap.dart), [lib/backup_service.dart](../local_app/lib/backup_service.dart), [lib/database.dart](../local_app/lib/database.dart), [test/secure_auth_test.dart](../local_app/test/secure_auth_test.dart), [test/database_test.dart](../local_app/test/database_test.dart).

- [x] **P0 — Fail closed on database-key loss.** Split first-run database-key creation from existing-database unlock. If an encrypted database already exists and the secure-storage key is missing, invalid or reset, do not silently generate a replacement key; preserve the database and route the user to recovery/Recovery Backup guidance.

  **S01-01 — Complete:** Existing encrypted databases refuse replacement keys; bootstrap preserves the file and offers recovery. See secure_auth_test key-loss/invalid-key cases.

- [ ] **P0 — Strengthen Recovery/Safety Backup verification.** Reopen every created backup independently, run SQLite integrity and foreign-key checks, validate supported schema and critical data semantics, calculate a checksum, and only then mark the backup successful.

  **S01-02 — Partial (implementation uploaded; checks pending):** Created copies are reopened and checksummed, reuse the strict current-schema restore contract, independently decode financial records, and now run shared financial-domain validation before a backup is accepted. Added regressions for incomplete schema, unreadable money and invalid schedule/debt semantics. Broader historical/edge-domain review and deferred full checks remain.
- [x] **P1 — Upgrade legacy PIN verifiers after successful authentication.** When a `sha256-v0` verifier is successfully used, immediately replace it with a fresh Argon2id verifier and salt in secure storage.

  **S01-03 — Complete:** Successful legacy authentication upgrades the secure verifier to Argon2id; secure_auth_test covers the upgrade.
- [x] **P1 — Strengthen new PIN policy.** Make six digits the normal minimum and consider a longer PIN/passphrase option while preserving a safe migration path for existing four-digit users.

  **S01-04 — Complete:** New and changed PINs require six numeric digits; legacy unlock remains supported and policy tests pass.
- [x] **P1 — Make screen privacy enabled by default for new installs.** New installations should start with Android screenshot/screen-recording/Recents protection enabled, with an explicit user opt-out.

  **S01-05 — Complete:** Fresh schema defaults privacy on; bootstrap applies it and database_test verifies the default.
- [x] **P1 — Version the portable Recovery Backup encryption profile.** Pin and document cipher/KDF parameters, strengthen passphrase validation, retain backward restore compatibility, and add compatibility fixtures/tests before changing crypto defaults.

  **S01-06 — Complete:** Versioned cipher/KDF metadata, 15-character new passphrases and legacy compatibility are implemented and tested.
- [ ] **P2 — Reassess `REQUEST_INSTALL_PACKAGES`.** Keep only while the verified manual/GitHub APK update model requires it; remove if a safer signed update/distribution path makes it unnecessary.

  **S01-07 — Partial (implementation uploaded; checks pending):** `docs/ANDROID_INSTALL_PERMISSION.md` now records why `REQUEST_INSTALL_PACKAGES` is currently release-only, the verified user-initiated flow, release acceptance checks and explicit removal triggers. Final retention still depends on the chosen distribution policy and Android installer verification.
- [ ] **P1 — Protect `main`.** Enable branch/ruleset protection so required CI must pass before merge, destructive history changes are blocked, and release-source changes cannot bypass review/verification. Current audit observed `main` as unprotected.

  **S01-08 — Open / unverified:** GitHub reports main protected=false and no repository rulesets.

### Section 2 — Local database, storage architecture & data-loss protection

Evidence reviewed: [lib/database.dart](../local_app/lib/database.dart), [lib/data/financial_snapshot.dart](../local_app/lib/data/financial_snapshot.dart), [test/database_test.dart](../local_app/test/database_test.dart).

- [x] **P0 — Replace raw pre-migration file copies with a verified SQLite backup snapshot.** Do not rely on `File.copy` for migration rollback because future WAL/concurrent access can leave committed data outside the main database file. Create the rollback snapshot through SQLite's backup API, verify it, and restore from that verified snapshot on migration failure.

  **S02-01 — Complete:** Migration rollback uses SQLite backup(), independently verifies the snapshot and verifies restoration; snapshot regression test passes.
- [x] **P0 — Make financial upserts atomic and identity-preserving.** Replace delete-then-insert and `INSERT OR REPLACE` patterns for financial records with transactions and `ON CONFLICT ... DO UPDATE`/targeted `UPDATE` paths that preserve row IDs and sync UIDs. Cover repayment, balance-anchor, debt-change and debt-balance-anchor paths.

  **S02-02 — Complete:** Financial upserts preserve row/sync identity. Linked debt corrections now commit debt, linked entries, audit and sync metadata in one transaction/change group. New and existing-anchor failure injection proves rollback and successful retry; existing identity tests cover repayment, balance-anchor and debt-payment-change paths.
- [ ] **P0 — Make restore validation version-specific and strict.** Do not let a database claiming the current schema silently restore via generic common-column copying when required columns/constraints are missing. Validate exact expected schema for current backups, use explicit adapters for supported old schemas, run integrity/foreign-key/semantic checks, and fail without partial replacement on mismatch.

  **S02-03 — Partial (implementation uploaded; checks pending):** Current-schema signatures and version-specific required columns are checked. Current-schema restore now also rejects broken references and shared financial-domain violations before replacement; post-copy validation still protects supported legacy restores before commit. Regressions cover orphaned rows, malformed money and invalid debt/schedule semantics while preserving live data. Explicit legacy adapters and deferred full checks remain.
- [ ] **P1 — Strengthen relational integrity.** Add migration-safe foreign keys and/or explicit semantic constraints for critical account/transaction/debt references that are currently unconstrained, plus supporting indexes. Extend integrity checks because SQLite can only validate foreign keys that are actually declared.

  **S02-04 — Partial:** Existing foreign keys plus explicit orphan checks cover some references; complete migrated constraints/index coverage remains.
- [x] **P1 — Define and test an explicit SQLite runtime profile.** Deliberately set and test `foreign_keys`, busy timeout, journal mode, synchronous level and related pragmas for Android + sqlite3mc. Do not enable WAL blindly; select the profile only after encryption, backup, migration and crash-recovery tests pass.

  **S02-05 — Complete:** Foreign keys, busy timeout, DELETE journal and synchronous EXTRA are explicitly applied and tested.
- [ ] **P1 — Move database execution off the Flutter UI isolate.** Keep one controlled writer path and run database work in a background database isolate so large histories, migrations, integrity checks and imports cannot freeze the interface or create finance-state races.

  **S02-06 — Open / unverified:** Database open, queries and validation still execute synchronously; no database worker/isolate is present.
- [ ] **P1 — Stage a migration from the monolithic raw-SQL data layer to Drift over the same encrypted SQLite/sqlite3mc file.** Preserve the existing database file format and on-device authority. Use Drift for typed queries, repositories, transactions, schema snapshots and generated migration tests while retaining raw SQL where exact control is needed. Do not introduce a mandatory cloud database.

  **S02-07 — Open / unverified:** pubspec has sqlite3 but no Drift repositories or generated schema/migration layer.
- [ ] **P1 — Add complete migration fixtures and failure-injection tests.** Keep real schema snapshots for every supported database version and test v1→current, v2→current, v3→current, failed mid-migration rollback, corrupt source, disk-full/write failure and interrupted restore behavior.

  **S02-08 — Partial:** Migration tests exist for several old schemas; genuine fixtures for every version and disk-full/interruption/failure injection remain.
- [ ] **P1 — Verify database state before and after migrations.** Run an appropriate quick/integrity/semantic validation before destructive migration work, then validate the migrated database before considering the migration successful.

  **S02-09 — Partial:** The pre-migration snapshot is checked; normal migration completion does not run the required post-migration semantic validation.
- [ ] **P2 — Split `database.dart` by responsibility.** Separate connection/encryption setup, schema/migrations, backup/restore adapters and domain repositories so financial persistence changes are reviewable in smaller units and production code cannot bypass invariants through ad-hoc raw SQL.

  **S02-10 — Open / unverified:** Connection, migration, restore and domain persistence still share database.dart.
- [ ] **P2 — Define rollback-snapshot retention and cleanup.** Keep only the verified rollback state required for safe recovery and remove stale migration copies after a confirmed successful startup according to a documented retention rule.

  **S02-11 — Partial (implementation uploaded; checks pending):** Pre-destructive Safety Backups whose reason starts `before-` now retain only the latest 10 rollback copies (with checksum sidecars removed alongside pruned backups), while manual Safety Backups and Recovery Backups are excluded from this cleanup. The separate `money_calendar.pre_migration.sqlite` snapshot still needs verified-startup cleanup policy/implementation.

### Section 3 — Financial calculations, balances, recurring payments & debts

Evidence reviewed: [lib/engine.dart](../local_app/lib/engine.dart), [lib/models.dart](../local_app/lib/models.dart), [lib/services/banking_foundation.dart](../local_app/lib/services/banking_foundation.dart), [lib/features/debts/debts_tab.dart](../local_app/lib/features/debts/debts_tab.dart), [test/engine_test.dart](../local_app/test/engine_test.dart), [test/banking_foundation_test.dart](../local_app/test/banking_foundation_test.dart).

- [ ] **P0 — Preserve the original anchor day for month-based schedules.** The current iterative month arithmetic can permanently drift after a short month (for example 31 January → 30 April → 30 July for quarterly cadence, and monthly debt schedules can drift from the 31st to the 28th after February). Rework monthly/quarterly/yearly/custom-month schedule generation to advance from an immutable anchor day, with explicit end-of-month and leap-year semantics. Add boundary tests for days 28/29/30/31.

  **S03-01 — Partial (implementation uploaded; checks pending):** Immutable anchor-day arithmetic exists. Uploaded coverage now exercises month anchors 28/29/30/31 across leap-year February, quarterly day-31 recovery, yearly leap-day recovery, custom multi-month cadence, and quarterly/custom debt schedules. Keep open until deferred checks confirm the full matrix.
- [x] **P0 — Keep an unrecorded debt payment due today in today’s plan.** The current debt scheduler advances past all dates `<= asOf`, while only recorded payments are retained up to `asOf`; an unpaid payment due today can therefore disappear from Calendar/Forecast. Define boundary semantics so yesterday’s unrecorded payment is not assumed paid, today’s due payment remains planned, and tomorrow/future payments remain projected.

  **S03-02 — Complete:** An unrecorded payment due today remains planned; today and missed-payment boundary tests pass.
- [ ] **P0 — Preserve recurring/bank-match suppression when history is frozen or a recurring rule is deleted/edited.** A matched booked bank transaction currently suppresses the live recurring occurrence, but `freezeRecurringHistory` materialises the old schedule into `payment_occurrences` without carrying match provenance. Subsequent calculations can include both the booked bank transaction and the frozen occurrence. Add durable occurrence identity/provenance and suppression logic plus edit/delete regression tests.

  **S03-03 — Partial (implementation uploaded; checks pending):** Frozen recurring identity and suppression exist. Uploaded end-to-end database/engine regressions now cover a matched booked bank transaction remaining suppressive after both recurring-rule edit and delete. Durable cross-device occurrence provenance remains unresolved and is deferred to the larger sync/provenance work.
- [x] **P0 — Separate debt opening balance from current balance correction.** The debt editor labels `originalBalanceCents` as “Total amount owed” even after repayments exist. Re-entering today’s outstanding amount there while retaining prior repayments causes those payments to be subtracted again. Make the original/opening balance semantics explicit and immutable/effectively dated once history exists; route current lender balances through debt balance corrections instead.

  **S03-04 — Complete:** Opening debt balance is preserved once history exists; UI directs current lender balances to corrections, with database tests.
- [x] **P0 — Require a complete connected-cash snapshot before automatic cash correction.** `reconcileCashSnapshot` currently validates supplied accounts individually but does not prove that all required connected cash accounts are present. A partial provider snapshot could be summed and applied as a whole-cash balance anchor. Define snapshot scope/completeness and fail closed on incomplete account coverage before connected banking is enabled.

  **S03-05 — Complete:** Automatic cash correction rejects incomplete/mixed connected cash coverage; banking_foundation_test exercises it.
- [x] **P0 — Define same-day bank-anchor treatment for unmatched planned events.** A same-day bank balance correction currently only re-applies later booked bank one-offs. Date-only planned recurring/debt events on that day can be erased by the anchor even when they are still due after the snapshot. Define deterministic semantics for planned date-only events versus timed bank snapshots and add same-day salary/bill/debt tests before live banking.

  **S03-06 — Complete:** Unmatched recurring and unpaid debt plans remain after same-day bank anchors; Calendar/Forecast engine tests cover these rules.
- [ ] **P1 — Replace the algorithm-only UK bank-holiday model with a versioned offline holiday dataset plus custom overrides.** The current generator treats Easter Monday as a Scottish bank holiday and cannot represent one-off holidays. Seed authoritative England & Wales, Scotland and Northern Ireland dates for the supported forecast horizon, preserve offline operation, and test substitute days and exceptional holidays.

  **S03-07 — Open / unverified:** Holiday calculation is still algorithmic; no authoritative versioned offline regional dataset is present.
- [ ] **P1 — Remove wall-clock reads from the pure finance engine.** Functions such as debt event generation currently call `DateTime.now()` internally. Pass an explicit `asOf`/clock through projections so results and tests are deterministic, historical calculations are reproducible, and CI does not become date-sensitive.

  **S03-08 — Partial:** Some projections accept asOf, but allDebtPayments and debtRepaymentEvents still default to DateTime.now().
- [ ] **P1 — Enforce amount-sign/direction invariants at domain and persistence boundaries.** Models currently permit inconsistent combinations such as a negative amount with `direction='in'`. UI paths mostly normalise this, but imports/restores/bank adapters can bypass the UI. Centralise validation/normalisation and add invariant tests so matching, totals and reports cannot disagree about transaction direction.

  **S03-09 — Partial:** UI and import parsing normalise some inputs; model/persistence/restore boundaries do not centrally enforce all direction/sign invariants.
- [ ] **P1 — Expand property/boundary coverage for finance invariants.** Add tests for recurrence monotonicity and no unintended drift, end-of-month/leap-year behavior, anchor reset invariants, matched-bank suppression across edits, debt due-date boundaries, final-payment caps, balance-correction neutrality, and generated-event totals across large date ranges.

  **S03-10 — Partial:** Recurrence, anchor, suppression and debt tests exist; property coverage and the full boundary matrix remain incomplete.

### Section 4 — Backup, restore, recovery, import & data-replacement workflows

Evidence reviewed: [lib/backup_service.dart](../local_app/lib/backup_service.dart), [lib/database.dart](../local_app/lib/database.dart), [lib/excel_importer.dart](../local_app/lib/excel_importer.dart), [lib/finance/import_validation.dart](../local_app/lib/finance/import_validation.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [lib/app/home.dart](../local_app/lib/app/home.dart), [test/database_test.dart](../local_app/test/database_test.dart), [test/excel_importer_test.dart](../local_app/test/excel_importer_test.dart).

- [ ] **P0 — Gate every destructive workflow on a verified Safety Backup.** Import, restore, reset and update installation must not proceed merely because a backup file was written. Reopen the new Safety Backup independently, run integrity/foreign-key/schema/semantic checks, and refuse the destructive operation if verification fails. This operationalises the Section 1 backup-verification requirement across every destructive entry point.

  **S04-01 — Partial (implementation uploaded; checks pending):** Import, restore, reset and update await independently verified Safety Backups. Created-backup verification now enforces exact current schema, reference integrity, financial decoding and shared schedule/debt domain rules before success. Direct destructive-entry backup-failure coverage and deferred full checks remain.
- [ ] **P0 — Never claim recovery unless rollback was actually verified.** Restore currently swallows a failed Safety Backup rollback and still tells the user “previous data was recovered”; import has a similarly ambiguous success-of-rollback message. Track primary failure and rollback result separately, verify the recovered live database, and enter a clear recovery-required state if rollback fails.

  **S04-02 — Partial (implementation uploaded; checks pending):** Import/restore already distinguish verified rollback from failure. Uploaded follow-up now enters a blocking Recovery required state whenever the live database cannot be verified after a Safety Backup rollback, suppresses normal UI recovery and hides financial UI. That state is also persisted in a privacy-safe marker (operation/failure type only), checked before secure-storage/database startup, and routes the next launch directly into non-dismissible Recovery Mode until a verified recovery clears it. Marker persistence/fail-closed/startup regressions are uploaded. Keep open until the deferred full checks and direct destructive-flow failure injection pass.
- [ ] **P0 — Make Excel replacement import atomic.** `PreparedExcelImport.apply` currently commits `clearFinancialData()` before inserting imported records. Stage the entire import in a transaction or, preferably, a temporary/shadow database, validate the completed result, then atomically replace the live financial state. A mid-import failure must never leave a partially imported live database.

  **S04-03 — Partial (implementation uploaded; checks pending):** Replacement now validates integrity/references and decodes the completed financial snapshot before committing. It retains the prior cache on rollback and groups import writes for sync. Added actual PreparedExcelImport.apply failure/retry cases for a mid-import write abort, orphan injection and malformed money. Do not close until the deferred full checks pass.
- [ ] **P0 — Replace permissive Excel parsing with exact, row-level validation.** Remove binary floating-point money conversion and silent fallbacks such as invalid number → 0, unknown frequency → monthly, unknown working-day rule → exact, invalid/missing non-monthly anchor dates, and unchecked due days. Use the same exact minor-unit parser and domain invariants as normal app entry, report every rejected/ambiguous row, and require explicit user resolution before apply.

  **S04-04 — Partial (implementation uploaded; checks pending):** Exact money parsing and accumulated row errors are implemented. Imported schedules now reject ambiguous Active values, non-monthly Due day fields, missing non-monthly Start-date anchors, impossible ISO dates and zero debt defaults. XLSX preflight also caps compressed size at 25 MB, declared expanded ZIP content at 128 MB, internal entries at 4,096, worksheets at 32, rows at 20,000 per sheet, columns at 128 and total used-range cells at 500,000 before apply. Focused regressions cover compressed size, excessive worksheet count and excessive row range. Keep open until deferred full checks and broader malformed-container/device-memory validation pass.
- [ ] **P1 — Add a Safety Backup manager inside the app.** List internal Safety Backups by timestamp/reason/size/verification state, let the user preview and restore a verified backup, and support deliberate deletion. Current internal backups are useful for automatic rollback but are not exposed as a practical manual recovery history.

  **S04-05 — Open / unverified:** No in-app internal Safety Backup listing, preview, restore and deletion manager is present.
- [ ] **P1 — Use generational retention rather than only two automatic copies.** Keep a bounded set of verified recent/daily/weekly Safety Backups so unnoticed corruption or bad state cannot rotate out the last known-good copy after two runs. Apply separate retention rules to automatic and pre-destructive backups and surface storage usage.

  **S04-06 — Open / unverified:** Automatic retention still keeps only the latest two copies.
- [ ] **P1 — Health-gate automatic backups.** Automatic backup currently runs after the first usable frame without an integrity/semantic health check. Run database and critical-domain validation first; do not rotate healthy generations with a backup of a database that has already failed validation.

  **S04-07 — Partial:** Live integrity, foreign-key and orphan-reference checks run before automatic copies; broader critical-domain checks and retention failure tests remain.
- [ ] **P1 — Add explicit backup metadata.** Store backup type, creation time, app version/build, database schema, encryption-profile version, source-device-neutral identifier and checksum/verification result inside a versioned manifest so compatibility and provenance do not depend on filesystem modified time.

  **S04-08 — Partial (implementation uploaded; checks pending):** Newly created Recovery Backups now carry and verify a versioned manifest containing app version, Android build code, package ID, database schema and explicit PIN-verifier/live-banking exclusion flags alongside the existing encryption profile. The encrypted portable-backup regression test now asserts every manifest field, while older markerless backups remain covered/readable through the legacy path. Keep open until deferred backup creation/restore compatibility checks pass.
- [ ] **P1 — Expand restore preview before replacement.** Show schema/app compatibility plus counts for one-offs, accounts, preserved recurring occurrences and other durable finance records, not only recurring/balance/debt/repayment totals. Clearly identify settings that will also be restored and banking state that will deliberately not be restored.

  **S04-09 — Partial (implementation uploaded; checks pending):** Restore inspection now runs the schema-aware restore validator, reports current/compatible schema status plus current app version, shows counts for recurring/preserved occurrences/one-offs/balance accounts+entries+reconciliations/debts+repayments+future changes+balance corrections/holidays, and states which settings restore versus PIN/biometrics/live bank consent. Keep open until deferred restore-preview/widget compatibility checks pass.
- [ ] **P1 — Avoid whole-file memory duplication during large Recovery Backup export.** The current path permits up to 250 MiB, reads the entire encrypted backup into memory and then copies it into another `Uint8List`. Use the most memory-efficient supported save path, remove redundant copies, and set a tested device-safe limit. Current file_picker documentation recommends streaming reads for large files.

  **S04-10 — Partial (implementation uploaded; checks pending):** Recovery export now passes the Uint8List returned by File.readAsBytes directly to the file picker, eliminating the second complete backup buffer. The existing export/restore size limit remains unchanged. Streaming/native save support and device-memory calibration remain outstanding; no memory or device checks ran.
- [ ] **P1 — Warn explicitly that CSV export is plaintext financial data.** The CSV report contains balances, recurring-payment names/amounts and debt information. Add a privacy warning/confirmation and make clear that CSV is a readable report, not an encrypted backup.

  **S04-11 — Partial (implementation uploaded; checks pending):** CSV export now requires an explicit warning/confirmation that the report is unencrypted plaintext containing readable financial information before the save action starts. Keep open until deferred widget/device export checks pass.
- [ ] **P1 — Add end-to-end recovery and import failure tests.** Cover verified Safety Backup creation, truncated/corrupt backup, wrong key/passphrase, unsupported schema, failure halfway through restore/import, rollback failure, low-disk/write failure, automatic-retention behavior, reinstall/device-transfer Recovery Backup restore, and proof that live banking consent/credentials never reappear.

  **S04-12 — Partial:** Encrypted backup, schema rejection and recovery staging tests exist; complete device-transfer, low-disk, rollback and retention failure coverage remains.
- [ ] **P2 — Separate finance recovery from optional preference restore.** Recovery currently restores appearance/accessibility/update-channel/automatic-backup preferences alongside finance data. Make the scope explicit in preview and consider a user choice so a finance restore cannot unexpectedly change accessibility or operational settings.

  **S04-13 — Partial:** Banking restore exclusions are explained, but preference restore scope is not fully previewed or separately selectable.

### Section 5 — Same-WiFi sync, device pairing, conflicts & networking architecture

Evidence reviewed: [lib/database.dart](../local_app/lib/database.dart), [lib/secure_auth.dart](../local_app/lib/secure_auth.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [test/database_test.dart](../local_app/test/database_test.dart), [pubspec.yaml](../local_app/pubspec.yaml).

- [ ] **P0 — Replace scalar revision conflict logic with device-aware causal versioning.** A single integer `revision` can collide when two devices edit the same record offline, and wall-clock timestamps are not authoritative enough to pick a financial winner. Add a stable installation/device identity plus per-device sequence/base-version or equivalent causal metadata that can distinguish sequential updates from true concurrent edits.

  **S05-01 — Partial:** Actor identities, per-device sequence/version vectors and local tests exist; peer causal comparison and conflict decisions are not complete.
- [ ] **P0 — Make stable sync UIDs authoritative across devices and encode relationships by UID, never local integer IDs.** Debt repayments, debt balance anchors, recurring occurrences, linked accounts and other related records currently reference local row IDs. The wire format and apply layer must resolve relationships through stable cross-device UIDs so imported records cannot attach to the wrong local row.

  **S05-02 — Partial:** Entity UIDs exist; journal relationship payloads still contain local row IDs and no complete UID resolution/apply layer exists.
- [ ] **P0 — Add a durable idempotent change journal rather than relying on row triggers alone.** Record every outbound mutation with immutable operation/change IDs, origin device, sequence, entity UID, base version, payload/version and deletion state. Incoming changes must be safe to replay after interruption without duplicating money movement or incrementing revisions repeatedly.

  **S05-03 — Partial:** A durable outbound journal exists; incoming replay/idempotence and acknowledgement handling are not implemented.
- [ ] **P0 — Preserve transaction-level atomicity across sync.** Multi-row financial operations such as balance checks, linked liability corrections, recurring-history freezes and debt deletion must travel/apply as one logical change group. A peer must never observe only half of a financial operation if transfer is interrupted.

  **S05-04 — Partial:** Some local operations have change groups; all multi-row operations and atomic incoming group application remain incomplete.
- [ ] **P0 — Build authenticated pairing with per-device cryptographic identity.** Pair by QR/one-time code using short-lived high-entropy pairing material and persistent device public keys stored/trusted locally. Do not reuse the app PIN, database encryption key or backup passphrase as a sync secret. Provide mutual authentication, replay protection, key rotation/re-pairing and explicit Forget device/revocation.

  **S05-05 — Open / unverified:** No authenticated QR/code pairing or persistent peer cryptographic trust implementation is present.
- [ ] **P0 — Store unresolved concurrent edits instead of applying last-writer-wins.** Edit/edit and edit/delete conflicts must enter a local conflict/review store containing both versions and their provenance. Distinct independent records may merge automatically, but Money Calendar must never silently overwrite a concurrent financial edit.

  **S05-06 — Open / unverified:** No unresolved concurrent-edit review store/apply workflow is present.
- [ ] **P0 — Fix current sync-metadata identity/revision edge cases before enabling transport.** `INSERT OR REPLACE`, delete/reinsert paths and natural-key entities such as bank holidays can bypass or confuse current insert/update/delete trigger semantics, leave stale tombstones or assign a new logical identity. Replace these write paths with identity-preserving operations and add tombstone-resurrection tests.

  **S05-07 — Partial (implementation uploaded; checks pending):** Existing conflict upserts and undo paths preserve identities. Uploaded follow-up now reuses tombstoned numeric IDs when a deleted balance anchor, debt payment change or debt balance anchor is recreated for the same stable date/business key, so its original sync UID is revived instead of creating a second logical identity. Recurring/debt undo no longer performs an extra manual metadata revision bump after insert triggers already journal the resurrection, and no-op historical occurrence relinking is suppressed. Regressions assert UID/ID reuse, insert-delete-insert tombstone history and metadata revision equality with the latest journal entry. Keep open until deferred full checks and the broader incoming-sync/conflict-application audit pass.
- [ ] **P0 — Safety-backup and atomically validate every incoming sync apply.** Before applying an incoming batch, create and verify a Safety Backup. Apply into one transaction/staging layer, run schema/domain/integrity checks, then commit. On any failure, leave the pre-sync finance state intact and report the peer/batch as failed.

  **S05-08 — Open / unverified:** No incoming sync batch apply pipeline with verified backup and atomic validation is present.
- [ ] **P1 — Define an explicit sync allowlist and field policy.** Financial records approved for sync must be enumerated with a versioned schema. PIN/biometric state, database keys, secure-storage secrets, backup locations, permissions and device-local settings stay local. Live banking consent/session/operational tables remain unsynced; decide deliberately which non-secret provider/account provenance is portable.

  **S05-09 — Partial:** Triggers enumerate local financial entities, but no complete versioned wire allowlist/device-local field policy exists.
- [ ] **P1 — Add protocol/schema capability negotiation before exchanging data.** Peers must exchange app version, database schema, sync-protocol version and feature capabilities, then refuse or downgrade safely when compatibility is not proven. Never apply a record payload whose schema/invariants the receiving build does not understand.

  **S05-10 — Open / unverified:** No peer protocol/schema capability negotiation is implemented.
- [ ] **P1 — Use a privacy-preserving Android local-discovery adapter designed for Android 17+.** Prefer Android `NsdManager`/DNS-SD with the system service picker where practical so users approve the peer rather than the app broadly scanning the LAN. Handle Android 17 `ACCESS_LOCAL_NETWORK` rules explicitly, support older Android versions safely, and request only the minimum networking permissions when same-WiFi sync is enabled.

  **S05-11 — Open / unverified:** No Android local-discovery/system-picker adapter is implemented.
- [ ] **P1 — Keep service discovery swappable.** Bonsoir is a viable maintained cross-platform mDNS wrapper for older/current NSD/Bonjour discovery, but do not couple the sync engine to it or rely on it as the sole Android 17 path until system-picker/local-network-permission support is verified. Discovery, transport and record-sync layers must remain separate.

  **S05-12 — Open / unverified:** No swappable service-discovery abstraction is implemented.
- [ ] **P1 — Use a reviewed authenticated-encryption session protocol, not ad-hoc crypto.** The existing `cryptography` dependency provides X25519/Ed25519/AEAD primitives, but protocol construction must follow a reviewed handshake design or a thoroughly audited/pinned Noise/TLS implementation. Bind device identities and pairing transcript into session authentication and use monotonic sequence/nonces to reject replay.

  **S05-13 — Open / unverified:** No reviewed authenticated sync session protocol is implemented.
- [ ] **P1 — Track durable per-peer acknowledgements and safe tombstone retention.** Keep the last acknowledged change sequence/version per paired device. Do not purge deletion tombstones until every still-trusted peer has acknowledged them or a documented re-pair/full-resync rule makes removal safe.

  **S05-14 — Open / unverified:** No durable per-peer acknowledgements or safe tombstone-purge policy is implemented.
- [ ] **P1 — Add paired-device management and transparent sync status.** Show device name/identity fingerprint, last successful sync, last attempted sync, pending changes, conflicts, permission state and errors. Provide Sync now and Forget device. Keep normal finance use fully functional when networking is off or denied.

  **S05-15 — Open / unverified:** Settings describes sync as unavailable; no paired-device status/management UI exists.
- [ ] **P1 — Keep sync foreground-only initially.** Sync on explicit Sync now and app open/resume while both devices are reachable; do not add a persistent background service, wake lock or broad LAN scanning. Use bounded timeouts/backoff and stop cleanly when the app is backgrounded or the user disables sync.

  **S05-16 — Open / unverified:** Sync transport is not enabled; the required foreground sync flow/timeouts are not implemented.
- [ ] **P1 — Build deterministic two-database sync simulation tests before any real socket transport.** Test first pairing/full seed, repeated idempotent delivery, offline edits on both devices, edit/edit conflict, edit/delete conflict, deletion/recreation, parent-child ordering, interrupted batches, duplicate packets, out-of-order packets, lost acknowledgements, forgotten/re-paired peers and schema-version mismatch using synthetic finance data only.

  **S05-17 — Open / unverified:** Local journal tests exist, but no deterministic two-database delivery/conflict simulation suite is present.

### Section 6 — Startup, loading, crashes, lifecycle & reliability

Evidence reviewed: [lib/app/bootstrap.dart](../local_app/lib/app/bootstrap.dart), [lib/app/home.dart](../local_app/lib/app/home.dart), [lib/app/app_shell.dart](../local_app/lib/app/app_shell.dart), [lib/database.dart](../local_app/lib/database.dart), [lib/services/local_diagnostics.dart](../local_app/lib/services/local_diagnostics.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [test/startup_smoke_test.dart](../local_app/test/startup_smoke_test.dart), [test/page_smoke_test.dart](../local_app/test/page_smoke_test.dart).

- [ ] **P0 — Move encrypted database open/migration/full-snapshot work off the Flutter UI isolate.** `LocalDatabase.openAtPath` performs sqlite3 open, unlock validation, migrations and `refreshFinancialSnapshot()` synchronously from the startup path. On a large or migrating database this can stop the loading spinner and make Android appear hung/ANR. Use one controlled database worker/isolate and return explicit startup progress/results to the UI.

  **S06-01 — Open / unverified:** Encrypted open, migration and snapshot work remain on the synchronous startup path.
- [ ] **P0 — Eliminate duplicate full financial snapshot loading during startup.** `LocalDatabase.openAtPath` loads the complete financial snapshot and then `MoneyCalendarHome.initState` immediately calls `refreshFinancialSnapshot()` again. Establish one source-of-truth startup load and prove only one full load occurs before the first usable Calendar frame.

  **S06-02 — Partial (implementation uploaded; checks pending):** Home.initState no longer explicitly reloads the snapshot. A per-database full-snapshot load counter and startup widget regression now assert one decode at database open and still one at the first usable Calendar frame. Keep open until the deferred suite confirms the regression.
- [ ] **P0 — Bound current-month projection work so startup does not replay unbounded financial history.** `projectMonth` calculates its opening balance through `balanceAtEndOfDay`, which can regenerate recurring/debt events from the earliest applicable anchor through the month being opened. Introduce tested incremental/cached projection checkpoints or a date-bounded query strategy so years of history cannot make opening the app progressively slower.

  **S06-03 — Partial:** Opening balance uses the latest applicable anchor, but schedule generation can still replay long ranges; bounded performance proof remains.
- [ ] **P0 — Add an explicit pre-database Recovery Mode.** If secure storage/database unlock/migration fails, the current bootstrap offers only Try again. Provide a minimal local recovery screen that identifies the failing startup phase and can inspect/restore a Recovery Backup, export privacy-safe diagnostics and preserve the failed database for investigation without repeatedly mutating it.

  **S06-04 — Partial (implementation uploaded; checks pending):** Recovery Mode now identifies the startup phase and uses a two-step flow: decrypt/restore into a separate encrypted staging database, verify/open it for a record-count preview, then require an explicit second action before replacing the live database. A staged preview can be discarded without touching live data, and focused Recovery Mode UI/staging regressions are uploaded. Keep open until deferred full/device failure-path verification passes.
- [x] **P0 — Treat app-lock secure-storage load failures as a real error state, not a missing verifier.** `_PinGate._loadAuth` sets `authReady=true` in `finally` but does not catch/read-classify secure-storage/biometric failures. A transient platform error can therefore become a misleading “verifier unavailable; reinstall” path. Add explicit retry/recovery state and never imply permanent verifier loss unless that state is actually proven.

  **S06-05 — Complete:** App-lock load errors have a separate retry/error state and preserve the database; missing verifier is no longer equated with reinstall.
- [ ] **P1 — Separate finance-snapshot invalidation from audit logging.** `_audit` currently invalidates `FinancialSnapshot` for every audited action, including appearance/security/settings changes. Layout/theme/settings changes must not force the next finance read to reload all recurring, one-off, balance and debt history. Invalidate only the affected domain/cache.

  **S06-06 — Partial (implementation uploaded; checks pending):** Audit logging no longer invalidates finance data implicitly. Financial mutation call sites explicitly invalidate before auditing, including region changes that freeze history. Appearance/security/preferences and sync timestamps retain the immutable snapshot. Added regressions for repeated preference/security writes, ordinary finance writes and audit-write failure after a committed financial mutation. Flutter execution remains deferred.
- [ ] **P1 — Replace full-history in-memory snapshots with bounded/lazy repositories where practical.** The current snapshot loads all payment occurrences, one-offs, balance entries and debt history regardless of the visible month. Keep small reference/config data cached, but query/paginate historical rows by the date/range required by Calendar, Activity, reports and detail screens.

  **S06-07 — Open / unverified:** FinancialSnapshot still loads full histories into memory.
- [ ] **P1 — Defer automatic Safety Backup until the app is genuinely idle and run it through the database worker.** It currently starts immediately after the first usable frame. A due backup must not compete with first interaction or make the app appear to freeze; schedule it after startup readiness/idle while preserving foreground-only/local behavior and the Section 4 health checks.

  **S06-08 — Open / unverified:** Automatic backup still starts immediately after the first usable frame and uses synchronous database work.
- [ ] **P1 — Replace the layout-apply 80 ms timing workaround with deterministic route/frame coordination.** A previous Android layout-picker freeze was mitigated by closing the route and then waiting a fixed 80 ms before rebuilding MaterialApp. Await route completion / next-frame readiness explicitly and add repeated layout-switch stress tests so reliability does not depend on device speed/timing.

  **S06-09 — Partial (implementation uploaded; checks pending):** Layout apply now waits for Flutter’s completed frame after closing Appearance instead of a fixed 80 ms delay, removing device-speed-dependent timing. Keep open until deferred widget/device apply checks pass.
- [ ] **P1 — Make uncaught async-error handling visible and recoverable.** `PlatformDispatcher.instance.onError` currently records the error and returns `true`, which marks it handled but may leave the current workflow/UI in an inconsistent state. Keep privacy-safe local logging, but also transition affected UI to a controlled recoverable error state and preserve operation context without financial details.

  **S06-10 — Partial (implementation uploaded; checks pending):** Flutter and PlatformDispatcher uncaught errors still record privacy-safe diagnostics, but now also surface a live-region, non-blocking local error notice with explicit Dismiss and Return-to-Calendar recovery actions; the app does not automatically discard the current route. Keep open until deferred widget/lifecycle/error-injection checks verify the recovery notice.
- [ ] **P1 — Add local crash-loop/startup-phase breadcrumbs without telemetry.** Persist only privacy-safe phase markers such as secure-storage read, database unlock, migration, snapshot load, shell build and first usable frame. Detect repeated failure before successful startup and offer Recovery Mode instead of an endless open/crash/retry loop. Never log financial values/names or secrets.

  **S06-11 — Partial (implementation uploaded; checks pending):** Bootstrap now persists an allowlisted privacy-safe last-phase breadcrumb across secure-storage, recovery-required, database-key/open, verifier, recovery-finalization and ready phases; exported local diagnostics include that phase, with a no-financial-details regression test. Crash-loop counting/detection remains deferred.
- [ ] **P1 — Add end-to-end bootstrap tests rather than only constructing `MoneyCalendarApp` with an already-open database.** Cover fresh install, PIN-enabled secure verifier, legacy verifier migration, missing verifier, wrong/missing database key, v1/v2/v3 migration, corrupt database, failed migration rollback and successful first usable frame through the real `MoneyCalendarBootstrap` path.

  **S06-12 — Partial:** Tests cover app shell/startup and database recovery components; the requested real-bootstrap failure matrix is absent.
- [ ] **P1 — Add profile-mode startup/performance integration tests with large synthetic histories.** Measure cold/warm startup, database open, first Calendar frame, month change, tab first-open, layout change and due automatic backup on realistic low/mid-range Android hardware or emulator profiles. Define regression budgets and inspect Flutter timeline/CPU data when exceeded.

  **S06-13 — Open / unverified:** No profile-mode Android startup/performance integration suite or enforced budgets is present.
- [ ] **P1 — Add memory-pressure/large-history regression tests.** Use synthetic multi-year transaction/occurrence histories to verify bounded memory growth, no OOM during snapshot/projection/import/backup, and graceful behavior when Android kills/recreates the process.

  **S06-14 — Open / unverified:** No large-history memory-pressure/process-recreation regression suite is present.
- [ ] **P2 — Load app preferences as one cached settings object instead of many synchronous SQLite queries during MaterialApp builds.** Currency, date format, theme, layout, accent, density, text size, contrast, brightness and animation settings are currently fetched through separate synchronous SELECTs. Read/cache them together and update the cache transactionally when a preference changes.

  **S06-15 — Partial (implementation uploaded; checks pending):** MaterialApp now reads its ten presentation preferences in one SELECT into an immutable AppPreferences snapshot, reused by both themes and the MediaQuery builder. The next root rebuild reads current committed settings; no persistent database cache can outlive restore/rollback. Security getters remain live. Cross-build caching and measured query/frame-cost validation remain deferred.
- [ ] **P2 — Keep and expand the lazy-tab startup architecture that fixed the historical Android main-shell crash.** Preserve Calendar-first lazy construction of Recurring/Balance/Debts/Settings, and add a regression test that repeatedly opens/closes all primary destinations after cold start so future layout/navigation refactors cannot accidentally reintroduce eager heavy-tab construction.

  **S06-16 — Partial (implementation uploaded; checks pending):** The lazy Calendar-first shell now has a deterministic widget regression that opens all five primary tabs twice with bounded pumps and asserts navigation state/no exceptions, in addition to the existing per-page smoke tests. Repeated real cold-start/device coverage remains deferred.
- [ ] **P2 — Preserve the historical layout-picker and startup failure evidence in regression documentation/tests.** Record the known failure modes (eager five-tab startup termination, layout-picker rebuild freeze, startup test frame-settling timeout) as named regression scenarios so later refactors can distinguish old fixed issues from new performance problems instead of guessing.

  **S06-17 — Partial (implementation uploaded; checks pending):** `docs/STARTUP_LAYOUT_REGRESSIONS.md` now preserves the three named historical scenarios—eager five-tab startup termination, layout-picker rebuild freeze, and startup frame-settling timeout—with invariants, current source/test protection and required Android follow-up. Keep open until deferred device/profile regression runs complete.

### Section 7 — Navigation architecture, Back behaviour & state preservation

Evidence reviewed: [lib/app/app_shell.dart](../local_app/lib/app/app_shell.dart), [lib/app/home.dart](../local_app/lib/app/home.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [lib/features/recurring/recurring_tab.dart](../local_app/lib/features/recurring/recurring_tab.dart), [test/app_lock_controller_test.dart](../local_app/test/app_lock_controller_test.dart), [test/startup_smoke_test.dart](../local_app/test/startup_smoke_test.dart), [test/page_smoke_test.dart](../local_app/test/page_smoke_test.dart).

- [x] **P0 — Make app lock/privacy protection cover the entire Navigator stack.** The current `_PinGate` only replaces the Home child while dialogs, bottom sheets and other pageless routes live above it on the root Navigator. When the app backgrounds/locks, sensitive dialogs can remain visible/interactive above the lock surface. Move authentication/privacy gating above all app routes (for example a root overlay/guard) and ensure no financial/recovery/settings route can be used while locked.

  **S07-01 — Complete:** The app lock now wraps the root navigator in MaterialApp.builder, covering pages and pageless modal routes. Covered content excludes pointer interaction, keyboard focus and semantics. A root-dialog lifecycle regression proves its action is inaccessible while hidden and available after resume; navigation-state preservation also passes.
- [ ] **P0 — Re-authenticate sensitive async workflows after returning from external activities.** File pickers, APK installer handoff, biometric prompts and other external activities can background the app and trigger locking while an async callback is still in flight. Before any destructive/sensitive continuation, verify the app is still unlocked and the originating route is valid; otherwise pause/cancel and resume only after authentication.

  **S07-02 — Partial (implementation uploaded; checks pending):** A shared continuation guard now waits until the root app-lock is visible/unlocked again and confirms the originating widget is still mounted. Excel import, Recovery Backup restore and verified APK install re-check the guard after external file selection and again before destructive/installer continuation; biometric unlock also stops if its lock surface was disposed. Unit regressions for wait/resume/re-authentication and invalid origins are uploaded. Keep this item open until the deferred full checks and device lifecycle verification pass.
- [x] **P0 — Keep primary navigation state mounted across privacy hiding and app locking.** `MoneyCalendarHome` is currently removed from the widget tree whenever `privacyHidden` or locked state is shown, which disposes selected tab/month/zoom/filter/editor state and reruns Home startup when unlocked. Preserve the shell/branch state behind a non-interactive secure overlay so normal background/resume does not behave like a partial restart.

  **S07-03 — Complete:** The content navigator remains mounted under non-interactive privacy/lock overlays; the privacy state-preservation widget test passes.
- [ ] **P0 — Implement explicit Android Back/navigation-history semantics.** Contextual jumps such as Calendar → Recurring source, Calendar → Debt source and Calendar → Balance check currently mutate the selected tab with no origin history, while system Back on the root route can exit the app. Back should return through true contextual/navigation history, while ordinary manual switching between the five primary destinations must not create an endless back stack.

  **S07-04 — Partial (implementation uploaded; checks pending):** Contextual Calendar jumps to Balance/Recurring/Debt now push only the originating primary destination onto a dedicated contextual history; ordinary manual tab switching clears that history rather than creating an endless stack. Root `PopScope` consumes Back to return through contextual history. Widget coverage exercises Calendar→Balance→Back. Nested route/deep-link history remains.
- [ ] **P0 — Protect unsaved financial edits from Back/route changes and process interruption.** Recurring/debt editors currently prompt only through their explicit Cancel buttons; Android Back at the root can exit without that protection. Use route-aware dirty-state guards with current `PopScope`/Form `canPop` patterns, preserve drafts while temporarily switching primary destinations, and use encrypted local drafts rather than unencrypted platform restoration for sensitive unfinished finance data.

  **S07-05 — Partial (implementation uploaded; checks pending):** Recurring and Debt editors now expose draft state to the root `PopScope`; Android/system Back is vetoed while unsaved edits exist and reuses the same explicit Keep editing/Discard confirmation. IndexedStack tab switching still preserves in-memory drafts. Encrypted process-death draft persistence remains outstanding.
- [ ] **P1 — Move substantial Settings categories out of 68%-height AlertDialogs into real pages.** Appearance, Calendar & planning, Security & privacy, Backup & sync, Updates, Data & history and Connected banking should be route-backed pages with normal Back/up behavior, responsive layouts and stable state. Reserve dialogs for short confirmations and focused single decisions.

  **S07-06 — Partial (implementation uploaded; checks pending):** Appearance, Calendar & planning, Security & privacy, Backup & sync, Updates and Data & history now open as responsive route-backed Scaffold pages with normal AppBar Back/up behavior and a 720px readable content bound instead of 68%-height dialogs. Short confirmations remain dialogs. Connected-banking routing and deferred layout/device checks remain.
- [ ] **P1 — Make Recurring, Debt, Balance and Calendar source/detail/edit flows route-backed rather than GlobalKey-driven child-state commands.** Calendar source jumps currently switch an integer tab and invoke `beginEditById` through `GlobalKey.currentState`. Navigate using stable entity identifiers/UIDs and route state so deep links, Back, restoration, tests and future search/global actions do not depend on a mounted child State object.

  **S07-07 — Open / unverified:** Source jumps still use GlobalKey child-state commands.
- [ ] **P1 — Introduce one typed navigation model for the five primary destinations.** Replace repeated magic indices `0..4`, duplicated label/icon arrays and per-layout switching code with an `AppDestination`/route model consumed by bottom bar, rail, top navigation and drawer. All 16 themes should change presentation only, not navigation semantics.

  **S07-08 — Partial (implementation uploaded; checks pending):** AppDestination now owns the five destination identities, labels and icons. Production lazy pages, source jumps, bottom/floating/top/drawer/rail/side navigation and layout previews consume that shared model. Added six navigation-family regressions including in-memory draft retention; none executed in this batch. Contextual Back, process restoration and route architecture remain separate audit items.
- [ ] **P1 — Add Android predictive-Back support deliberately.** Add/verify the Android predictive-back manifest configuration and use `PopScope` rather than deprecated/late veto patterns for forms and nested routes. Test both gesture and button Back on supported Android versions.

  **S07-09 — Partial (implementation uploaded; checks pending):** Android manifest now explicitly enables the OnBackInvoked callback and the primary shell uses `PopScope` for contextual history and dirty financial-editor vetoes. Source regressions cover manifest opt-in, contextual Back and dirty-draft Back. Android 13+ predictive gesture/button acceptance remains deferred.
- [ ] **P1 — Add selective Android state restoration for non-sensitive navigation context.** Restore selected primary destination, selected Calendar month/day, zoom/pan mode, filters and route location after process death using `restorationScopeId`/restorable state where appropriate. Do not put transaction names, amounts, PINs, recovery passphrases or other sensitive form text into Android instance-state bundles.

  **S07-10 — Open / unverified:** No selective navigation state-restoration implementation is present.
- [ ] **P1 — Preserve branch-local context independently.** Each primary destination should keep its own scroll position, filters, selected item and nested-route stack when moving between destinations, while still allowing explicit Reset/Today behavior. Background/resume, theme/layout switching and orientation changes must not silently reset another branch.

  **S07-11 — Partial:** Lazy IndexedStack tabs preserve some context; independent nested route stacks and process restoration remain.
- [ ] **P1 — Stage adoption of a declarative router before navigation complexity expands further.** The approved roadmap adds full-page settings, search/direct jump, detail pages, reports, scenarios and review queues; this is beyond the current single-IndexedStack/tab integer model. Prefer `go_router` with a stateful shell (or an equivalently tested Router/Navigator-pages architecture) while keeping the five primary branches. With the current Dart >=3.10 line, use a compatible go_router release such as 17.5.x unless the Flutter/Dart toolchain is deliberately upgraded; do not blindly add 18.x, which requires Dart 3.12.

  **S07-12 — Open / unverified:** No declarative router/stateful shell migration is present.
- [ ] **P1 — Keep pageless routes short-lived and lock-aware during router migration.** Dialogs/bottom sheets that remain appropriate must be dismissed or securely covered when authentication state changes, and route removal must not strand callbacks tied to disposed page State objects.

  **S07-13 — Partial (implementation uploaded; checks pending):** Substantial Settings surfaces are now full pages rather than pageless dialogs, while short confirmation dialogs remain covered by the root app-lock/privacy overlay. A widget regression backgrounds a route-backed Security page and verifies its controls are non-interactive/hidden under privacy then restored on resume. Callback-lifetime review across every remaining modal is still deferred.
- [ ] **P1 — Add navigation regression tests for every structural navigation family.** Exercise bottom, floating, top, drawer, side and wide-rail layouts; verify destination selection, state retention, narrow/wide transitions, contextual source jumps, Back behavior and no duplicate destinations. Current tests mainly cover the default bottom NavigationBar and static layout metadata.

  **S07-14 — Partial (implementation uploaded; checks pending):** Navigation-family widget coverage now exercises bottom, floating, top, drawer, side and wide-rail destinations with draft retention, plus a wide-rail→phone transition that preserves selected destination/draft and a drawer Back case that closes navigation before app content. Contextual source-jump history/system Back and Android gesture acceptance remain.
- [ ] **P1 — Add lock/navigation integration tests.** Open a sensitive dialog/editor, background the app, trigger immediate and timed locks, resume, unlock and confirm that the modal cannot bypass authentication and that the prior navigation/editor context is safely preserved or deliberately cancelled according to policy.

  **S07-15 — Partial:** Controller lifecycle and privacy-preservation tests exist; sensitive-modal and timed-lock navigation integration tests are absent.
- [ ] **P1 — Add process-death/state-restoration tests.** Simulate Android state destruction while on a non-default tab/month/detail route and verify restoration of safe navigation context without restoring sensitive financial draft text into platform-managed state.

  **S07-16 — Partial (implementation uploaded; checks pending):** One app-wide route-transition policy now feeds the saved Reduce Motion preference into both light/dark ThemeData and replaces Material page transitions with a no-animation builder across all Flutter target platforms when enabled. A deterministic theme regression asserts the reduced-motion builder; process-death/navigation-restoration testing remains separate.
- [ ] **P2 — Define one route-transition policy that respects Reduce Motion.** Full pages, modal sheets and contextual transitions should use consistent platform-appropriate motion; accessibility Reduce Motion must suppress or simplify decorative transitions without changing route semantics.

  **S07-17 — Partial (implementation uploaded; checks pending):** Added one shared `moneyPageRoute` full-page route policy and moved Settings category pages plus layout-preview navigation onto it. It deliberately delegates transitions to ThemeData, whose existing app-wide PageTransitionsTheme becomes zero-motion when Reduce Motion is effective; a route-policy regression documents that contract. Short dialog/modal transition unification remains.

### Section 8 — Calendar page, daily totals, forecast, Activity & interactions

Evidence reviewed: [lib/features/calendar/calendar_tab.dart](../local_app/lib/features/calendar/calendar_tab.dart), [lib/app/calendar_policies.dart](../local_app/lib/app/calendar_policies.dart), [lib/finance/money_display.dart](../local_app/lib/finance/money_display.dart), [lib/app/accessibility_preferences.dart](../local_app/lib/app/accessibility_preferences.dart), [test/calendar_safety_test.dart](../local_app/test/calendar_safety_test.dart), [test/page_smoke_test.dart](../local_app/test/page_smoke_test.dart).

- [x] **P0 — Never render an unknown balance as a real zero balance.** The shared money formatter currently maps `null` to `£0.00`, so Calendar opening balance, daily EOD totals, closing balance, day details and Forecast metrics can display “£0.00” when there is no trusted balance at all. Preserve unknown/null through the presentation layer and render an explicit “No balance” / “Unknown” state with no low-balance judgement until a trusted anchor exists.

  **S08-01 — Complete:** Unknown balances render Unknown and receive no low-balance judgement; formatter and engine/policy evidence supports this.
- [x] **P0 — Clear or re-scope the selected Calendar day when the visible month changes.** `selectedDayDate` survives month navigation and `_defaultAddDate()` always prefers it. After selecting a day in one month and navigating to another, a global/floating/month-bar Add action can therefore create a transaction on the old month. Keep selection valid for the visible month or default Add to today/visible month unless the user explicitly picked a date.

  **S08-02 — Complete:** Selection is cleared/re-scoped on month change and Add ignores stale dates; calendar_safety_test covers it.
- [x] **P0 — Make provider-derived bank transactions canonical/read-only in the generic Calendar editor.** Bank `one_off` rows currently expose the same Edit/Delete actions as manual one-offs. The generic editor reconstructs the row without all provider provenance fields (including provider status/timestamps and sync-batch identity), and delete/Undo also recreates a new record with incomplete provenance. Route bank records to a bank-transaction detail/review flow that allows safe categorisation/matching actions without rewriting provider facts or stable identity.

  **S08-03 — Complete:** Bank one-offs route to read-only bank details instead of generic edit/delete; policy tests pass.
- [x] **P0 — Do not edit/delete bank balance corrections through the generic manual balance-correction editor.** Activity can open a bank-derived `BalanceAnchor`, but `replaceBalanceCheck` rewrites it with the default `sourceType='manual'` and drops bank effective-time/source-batch/correction provenance. Treat provider anchors as immutable facts or implement an explicit reviewed correction/override model that preserves the original bank observation.

  **S08-04 — Complete:** Bank balance corrections route to read-only details instead of the manual correction editor; policy tests pass.
- [ ] **P1 — Complete draft PR #22 with production gesture arbitration before merge.** The current draft contains only the intentionally failing pinch regression test. Implement and test the final rule: one-finger vertical page scroll remains natural at fit scale, two-pointer pinch owns the gesture while scaling, panning works once zoomed, pointer cancellation/end restores outer scrolling, and no stuck-scroll state occurs. Rebase on current `main` and do not merge the intentionally red test-only commit by itself.

  **S08-05 — Partial (implementation uploaded; checks pending):** Production Calendar now tracks active pointers around the InteractiveViewer: fit-scale one-finger page scrolling stays enabled, two-pointer pinch locks the outer Calendar ListView, and one-pointer panning stays owned by the zoomed Calendar until pointer up/cancel restores page scrolling. The PR #22 pinch regression is integrated and expanded with fit-scroll, zoomed-pan and cancellation cases. PR #22 remains draft/unmerged; deferred Flutter/device gesture checks remain.
- [ ] **P1 — Make Calendar layout presets structurally real rather than mostly cosmetic.** The 16 presets declare 11 `MoneyCalendarStructure` values, but the production Calendar currently has special handling only for ledger, bento, planner and minimal; summary-first, calendar-first, dashboard, glass and insights do not materially rearrange Calendar composition. Implement genuinely different information hierarchy/order/density for the approved structures while retaining the same financial semantics and always-visible daily EOD total.

  **S08-06 — Partial:** Preset structures exist, but several still share the same Calendar composition.
- [ ] **P1 — Preserve the approved Calendar invariants across every layout.** Keep the daily end-of-day balance visibly anchored at the bottom of every day cell, keep the low-balance threshold control below the calendar grid, and keep monthly closing balance at the bottom of the Calendar page. Add tests that enforce those invariants across all 16 presets, portrait/wide modes and long currency values.

  **S08-07 — Partial (implementation uploaded; checks pending):** Added all-16-preset Calendar invariant coverage at compact-phone and wide sizes with a long opening balance: every layout must retain day-cell EOD labels, the low-balance threshold below the grid and monthly closing balance at the page bottom. Wide-focused presets retain their pinned detail workspace without hiding those invariants. Deferred Flutter/device execution remains.
- [ ] **P1 — Remove hard-coded micro-text from day cells.** Default phone cells use labels around 6.5–8 logical pixels for EOD/event/detail text. Replace fixed micro-type with a responsive information-density strategy: prioritise date + EOD at fit scale, progressively reveal event detail at zoom, and maintain a readable minimum text size rather than depending on pinch zoom to make essential financial information legible.

  **S08-08 — Partial (implementation uploaded; checks pending):** Calendar day-cell labels, event details, movement text and EOD text no longer use 6.5–8 point micro-text; the compact floor is now 9 logical pixels and still participates in the platform/app text scaler. Keep open until deferred phone/large-text visual checks confirm no clipping across presets.
- [ ] **P1 — Respect the platform text scaler instead of replacing it with a fixed app-only scaler.** `MoneyCalendarApp.builder` currently overwrites `MediaQuery.textScaler` with 0.92/1.0/1.14, suppressing the Android/iOS accessibility font-size setting. Combine the app preference with the platform scaler using a bounded accessibility-safe policy, then make Calendar grid/mode controls reflow without clipping at large text.

  **S08-09 — Partial (implementation uploaded; checks pending):** Platform text scaling remains composed/tested, and the Calendar grid now detects large scaled text, increases weekday/cell height, and drops optional in-cell event-detail lines before the required date/count/EOD information can clip. Full phone/tablet/large-text widget verification remains deferred.
- [ ] **P1 — Add Flutter accessibility-guideline tests for the Calendar.** Run Android/iOS tap-target, labelled-target and contrast guidelines with semantics enabled, then add TalkBack/keyboard focus tests for day cells, month navigation, zoom controls, Calendar/Forecast/Activity mode switch, Add actions and day details. Flutter recommends at least 48×48 logical-pixel Android tap targets and explicit accessibility testing.

  **S08-10 — Partial (implementation uploaded; checks pending):** Calendar widget coverage now asserts day-cell button semantics, explicit Tap/Long-press action guidance, movement/reset status context and the Android minimum tap-target accessibility guideline. TalkBack traversal/focus order and real-device large-text coverage remain.
- [ ] **P1 — Give Calendar day semantics complete action/status context.** Day cells currently announce date, EOD balance, event count, low-balance and balance-check state but not the primary interaction or key movement summary. Add concise semantics hints/actions for opening the day and quick actions, distinguish unknown EOD from zero, and ensure planned/recorded/reset states can be understood without colour.

  **S08-11 — Partial (implementation uploaded; checks pending):** Day semantics now distinguish unknown versus numeric EOD balance, announce recorded/planned/scheduled item counts, net movement or balance-reset state, low-balance state, and explicit tap/long-press interaction hints. Keep open until deferred TalkBack/widget checks verify the complete day-cell interaction.
- [ ] **P1 — Make the Calendar/Forecast/Activity mode switch responsive.** Three icon+text buttons are forced into one Row. Rework this as a semantic segmented/navigation control that survives narrow screens, large platform text, translated labels and landscape without clipping or shrinking essential touch targets.

  **S08-12 — Partial (implementation uploaded; checks pending):** Calendar/Forecast/Activity mode controls now switch between a three-column composition and full-width stacked controls when available width or platform-scaled label size would make the horizontal layout unsafe. Keep open until deferred phone/tablet/large-text widget checks pass.
- [ ] **P1 — Correct Forecast’s headline time semantics.** The value labelled “Projected available cash” is the first forecast day’s closing balance, i.e. projected end-of-day rather than a live/current account balance. Label it explicitly (“Projected end of today” or equivalent) and keep real observed balances, projected balances and period-end balances visually distinct.

  **S08-13 — Partial (implementation uploaded; checks pending):** Forecast now labels the first-day amount “Today’s projected closing balance,” matching the value actually shown. Keep open until deferred UI/widget checks pass.
- [ ] **P1 — Make the Forecast chart interpretable without colour or visual inference.** Add labelled value scale/threshold, accessible text summary, low-balance markers and balance-reset descriptions. The current CustomPaint has start/end date labels and coloured lines but no numeric y-axis or semantic equivalent for screen-reader users.

  **S08-14 — Partial (implementation uploaded; checks pending):** Forecast now provides a visible icon/text legend, numeric projected range, explicit low-balance threshold and reset count, plus a screen-reader chart description with date range, min/max balances, threshold and balance-check reset markers. Keep open until deferred accessibility/widget/contrast checks pass.
- [ ] **P1 — Remove hard-coded white Forecast headline text.** `Projected available cash` currently uses `Colors.white` regardless of preset/brightness. Resolve foreground from the active theme/surface and add contrast tests across all 16 layouts, light/dark modes, user accents and high-contrast mode.

  **S08-15 — Partial (implementation uploaded; checks pending):** Forecast headline amount now uses the active theme’s on-surface colour instead of hard-coded white. Keep open until deferred contrast/theme checks pass.
- [ ] **P1 — Keep an open day breakdown live after financial edits.** A phone Day breakdown dialog captures the original `DayProjection`; editing/deleting an item refreshes the parent Calendar but can leave the open dialog showing stale amounts/EOD until it is closed and reopened. Drive day detail from current projection state or close/reopen deterministically after a mutation.

  **S08-16 — Partial (implementation uploaded; checks pending):** The phone Day breakdown dialog now resolves the current DayProjection on each dialog rebuild and refreshes after in-dialog add/edit/delete transaction actions, rather than remaining bound to the projection captured when opened. Keep open until deferred widget tests verify live updates across all edit paths.
- [ ] **P1 — Make preserved historical occurrences explicit when their source rule no longer exists.** Activity already explains this case, but Forecast source navigation can receive a null recurring source ID and silently switch to the Recurring page with nothing to edit. Show a historical read-only detail or clear explanation instead of a misleading navigation jump.

  **S08-17 — Partial (implementation uploaded; checks pending):** Activity already explains preserved history, and Forecast now refuses null recurring-source navigation with a clear preserved-history message instead of attempting to open a missing rule. Keep open until deferred widget/navigation checks pass.
- [ ] **P1 — Add a complete Calendar visual/interaction test matrix.** Cover every preset at representative phone/tablet/wide sizes; February/31-day months; first-day Sunday/Monday arrangements; no balance, zero balance, negative balance and very large values; empty/busy days; anchors; bank records; low-balance states; 1.0–2.6 zoom; large text; high contrast; reduced motion; orientation changes; and Calendar/Forecast/Activity state preservation.

  **S08-18 — Partial (implementation uploaded; checks pending):** Added a broader synthetic Calendar matrix covering all 16 presets at phone/wide sizes, unknown/zero/negative/large balances, low-balance semantics, busy-day event context, repeated 1.0→2.5 zoom, fit reset, pinch ownership/cancellation, and February/31-day month navigation. Bank-record, full orientation/process and golden/device visual coverage still remain.
- [ ] **P2 — Replace the fixed first-80 Forecast truncation with explicit paging/expansion.** A long 12-month forecast can contain more than 80 upcoming movements; provide “Show more”/pagination or grouped dates so the list does not silently hide later items while still displaying the total count.

  **S08-19 — Partial (implementation uploaded; checks pending):** Forecast Upcoming now starts with 80 items and provides explicit 80-item incremental expansion instead of silently truncating the remainder; changing the forecast range resets the page size. Keep open until deferred widget/analyze checks pass.

### Section 9 — Other app pages: Recurring, Balance, Debts & Settings

Evidence reviewed: [lib/database.dart](../local_app/lib/database.dart), [lib/features/recurring/recurring_tab.dart](../local_app/lib/features/recurring/recurring_tab.dart), [lib/features/balance/balance_tab.dart](../local_app/lib/features/balance/balance_tab.dart), [lib/features/debts/debts_tab.dart](../local_app/lib/features/debts/debts_tab.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [lib/services/banking_lifecycle.dart](../local_app/lib/services/banking_lifecycle.dart), [test/database_test.dart](../local_app/test/database_test.dart), [test/balance_safety_test.dart](../local_app/test/balance_safety_test.dart), [test/region_change_policy_test.dart](../local_app/test/region_change_policy_test.dart).

- [x] **P0 — Replace the global currency-symbol toggle with a real dataset currency policy.** The app stores amounts only as minor-unit integers with no per-record currency, while Settings can instantly relabel every historical value from GBP to EUR/USD without conversion. Store an ISO currency code as financial-domain metadata; once financial data exists, either make the base currency immutable or require an explicit reviewed migration/conversion. Never silently relabel money.

  **S09-01 — Complete:** ISO dataset currency is stored and changes are rejected after money exists; database_test verifies the restriction.
- [x] **P0 — Make region/bank-holiday changes prospective instead of rewriting history.** Recurring dates are generated using the current regional holiday rules for all dates, so changing England & Wales / Scotland / Northern Ireland can move past scheduled occurrences. Freeze historical recurrence state before a region change or make the regional-calendar choice effective-dated; clearly show the user-visible impact before applying it.

  **S09-02 — Complete:** Region change freezes prior recurring history transactionally and warns before apply; region policy tests pass.
- [x] **P0 — Make recurring-rule edit/pause/delete operations atomic with history freezing.** The UI currently freezes past occurrences and then performs the rule mutation as a separate operation. A failure between those writes can leave the old rule partially frozen or otherwise inconsistent. Apply freeze + edit/pause/delete in one transaction/change group with rollback and invariant tests.

  **S09-03 — Complete:** Recurring edit/pause/delete use transaction-backed frozen-history operations; identity/history tests pass.
- [x] **P0 — Make Recurring Delete → Undo a true identity-preserving undo.** Current delete detaches preserved occurrences and removes the rule; Undo creates a brand-new recurring row starting today. That loses the original ID/sync UID/history linkage and can invalidate bank-match suppression. Prefer soft delete/tombstone or restore the exact record identity and relationships.

  **S09-04 — Complete:** Delete/Undo restores original recurring identity and occurrence links; regression tests pass.
- [x] **P0 — Prevent future-dated “real balance” checks.** The Balance page labels entries as current/real account amounts but its date picker allows dates through 2100. A future balance check becomes a trusted forecast anchor and can overwrite projected cash with a hypothetical figure. Restrict actual balance checks to today/past; model future scenarios separately.

  **S09-05 — Complete:** Actual balance dates are restricted to today/past in UI and policy; balance_safety_test passes.
- [x] **P0 — Do not let the Balance page convert provider facts into manual data.** Bank-derived balance corrections currently expose “Edit balance check”, which loads them into the generic manual balance-check form; saving rewrites provenance as manual. Provider-derived anchors and account facts must be read-only canonical observations with separate reviewed override/correction actions.

  **S09-06 — Complete:** Bank anchors are excluded from the manual balance editor; policy tests pass.
- [x] **P0 — Coordinate connected-account removal with banking lifecycle state.** Generic “Remove account” only marks an account inactive and clears its linked debt; it can leave provider identifiers/connection state intact. Connected accounts need an explicit disconnect/archive flow that stops future ingestion safely, preserves historical records, and never leaves an apparently removed account receiving bank updates.

  **S09-07 — Complete:** Connected-account removal invokes the banking disconnect lifecycle while preserving history; lifecycle/policy tests support it.
- [x] **P0 — Support multiple debt repayments on the same date.** `debt_repayments` has `UNIQUE(debt_id,payment_date)` and the UI uses `upsertRepayment`, so a second genuine payment on the same day replaces the first. Give each repayment a stable identity and permit multiple same-day actuals; edit/delete by repayment ID, not date.

  **S09-08 — Complete:** Repayments have independent IDs, multiple same-day inserts and ID-based mutation paths; database_test covers same-day payments.
- [x] **P0 — Make Debt Delete → Undo restore the exact debt and all relationships.** Current Undo inserts a new debt ID and recreates child rows, but does not relink balance accounts that `deleteDebt` disconnected and cannot preserve sync identity/provenance. Use soft delete/tombstones or an exact transactional restore of the original identity, linked accounts and children.

  **S09-09 — Complete:** Debt Undo restores original debt/child IDs and linked accounts in one transaction; database regression tests pass.
- [ ] **P0 — Require current authentication for PIN/security-state changes and make secure-storage + database state fail-safe.** Changing or disabling the PIN currently needs only access to an unlocked Settings screen. Re-authenticate with current PIN/biometric before changing/removing protection, and treat secure-storage verifier changes plus the database `pin_enabled` flag as one recoverable state transition so a partial failure cannot create verifier/database mismatch.

  **S09-10 — Partial (implementation uploaded; checks pending):** PIN changes already require current authentication. Uploaded follow-up coordinates secure-storage and database changes as a verified compensating transition: it restores secure state before database state, verifies the final or restored state, records failures, and no longer swallows compensation errors. Cross-store failure-injection tests cover a database write failure with verified recovery plus an unrecoverable compensation path. Keep open until deferred checks and Android secure-storage/biometric lifecycle verification pass.
- [ ] **P1 — Make screen-privacy and biometric setting changes transactional from the user’s perspective.** Screen privacy is persisted before the Android secure-window call completes; platform failure can leave Settings claiming protection is enabled when it is not. Apply platform state first/verify it, then persist, or roll back with a clear error. Handle biometric read/write failures similarly.

  **S09-11 — Partial (implementation uploaded; checks pending):** Screen privacy changes now ask Android to apply the secure-window state before persisting the preference. Android channel failures leave the saved value unchanged, and a database-save failure attempts to restore the previous platform state with a visible warning if restoration cannot be confirmed. Biometric error/rollback handling remains incomplete; keep open until that work and deferred device/widget checks pass.
- [ ] **P1 — Give monthly recurring payments an explicit start/effective date.** Monthly rules currently hide the first/start-date picker and default `startDate` to today. Users need to be able to say when a monthly salary/bill actually begins, including a future first month, without relying on the due-day position relative to today.

  **S09-12 — Partial (implementation uploaded; checks pending):** Monthly recurring payments now require and expose an explicit schedule-effective date instead of silently substituting today; non-monthly rules continue to require their known/first payment date. Keep open until deferred widget/analyze and recurrence-boundary checks pass.
- [ ] **P1 — Make recurring schedule fields contextual and unambiguous.** Rules such as “first working day” / “last working day” make the monthly due-day field irrelevant, yet the UI still presents both. Show only schedule inputs that affect the chosen recurrence/rule and explain effective-date behavior before save.

  **S09-13 — Partial:** Custom fields are contextual, but irrelevant due-day/working-day combinations remain.
- [ ] **P1 — Define explicit same-day semantics for recurring edit/pause/resume.** History freezes only through yesterday, so an edit or pause today can change/remove today’s still-unrecorded occurrence. Offer/define “effective today” versus “from next occurrence” behavior and add regression tests around today’s matched/unmatched payment.

  **S09-14 — Partial:** History freezes through yesterday; explicit effective-today/next-occurrence policy and tests remain.
- [ ] **P1 — Preserve connected-account identity/type fields from accidental manual reclassification.** For connected accounts, provider account identity and provider-derived classification should not be freely rewritten through the generic account editor. Allow a user alias and deliberate local categorisation where safe, while keeping provider provenance immutable.

  **S09-15 — Partial (implementation uploaded; checks pending):** Connected accounts now expose provider-controlled account type as read-only in the manual editor, and save logic independently preserves the existing connected account type/kind plus provider/source identity fields. Keep open until deferred widget/database checks verify connected-account editing.
- [ ] **P1 — Add a non-destructive debt close/archive workflow.** The model supports `active`, but the UI offers only delete or paid-off-by-balance. Users need to stop future projections while retaining the debt and its history, with an explicit reopen path and no loss of recorded payments.

  **S09-16 — Partial (implementation uploaded; checks pending):** Debts now have an explicit reversible archive/reopen flow. Archiving preserves recorded payments, schedule changes and balance-correction history while pausing future projections; archived debts are kept in a separate expandable section and can be reopened. Keep open until deferred widget/finance regression checks pass.
- [ ] **P1 — Add debt balance-correction history management.** “Update current balance” creates effective-dated debt anchors but the page does not expose a clear list/edit/delete workflow for correcting an erroneous statement balance. Show correction history with provenance and allow safe reversal/replacement.

  **S09-17 — Partial (implementation uploaded; checks pending):** Debt cards now expose effective-dated balance-correction history with provenance. Manually entered corrections can be replaced on the same date or deleted after confirmation; linked Balance-check and connected-bank corrections are shown read-only so their source workflow is not silently broken. Keep open until deferred widget/database/finance regression checks pass.
- [ ] **P1 — Correct debt progress wording after balance corrections.** The card displays `original balance - current outstanding` as “recorded reduction”, but a lender balance correction can include interest, fees or other changes not represented by recorded repayments. Separate “change since opening balance” from “recorded repayments” and explain principal-only projection limits.

  **S09-18 — Partial (implementation uploaded; checks pending):** Debt card now describes opening-balance minus current-outstanding as a balance reduction, not a recorded repayment, so balance corrections are not misrepresented as payments. Keep open until deferred UI checks pass.
- [ ] **P1 — Apply appearance/settings changes through an explicit live-preview/apply model.** Most Appearance controls currently save immediately but tell the user they are “fully applied next time Money Calendar opens”, while layout selection rebuilds immediately. Use the approved miniature-preview + Apply workflow, make refresh deterministic, and preserve optional overrides rather than mixing immediate and next-launch semantics.

  **S09-19 — Partial (implementation uploaded; checks pending):** Non-structural Appearance controls now apply immediately through the shared root settings refresh instead of saving with misleading next-launch wording. Preset changes keep the explicit preview plus Save & apply flow. A widget regression proves appearance-only root rebuilds retain the loaded financial snapshot. A single staged Apply transaction for every optional override remains deferred.
- [ ] **P1 — Add full widget/integration coverage for Recurring, Balance, Debts and Settings workflows.** Current page tests are mainly smoke-level presence checks. Add form validation, create/edit/cancel/delete/Undo, history preservation, connected-account restrictions, balance-check replacement, multiple same-day debt payments, debt corrections, PIN re-auth/failure paths, currency/region safeguards, large text, Back/dirty-state and all 16 layout families.

  **S09-20 — Partial (implementation uploaded; checks pending):** Widget workflow coverage now includes Recurring inline validation plus create/delete/Undo with real persistence, Debt inline validation/focus, the existing navigation/draft preservation matrix, rapid debt actions, large-text/all-layout coverage and selected Settings workflows. Edit/cancel/history/connected-account/PIN/Back and Android integration coverage still remain.
- [ ] **P2 — Make Recurring Duplicate predictable.** Duplicate currently changes the start date to today and resets the working-day rule to the direction default while copying other fields. Define which fields are intentionally copied/reset, show them before save, and avoid silently changing schedule semantics.

  **S09-21 — Partial (implementation uploaded; checks pending):** Duplicate now preserves the original recurring payment’s start date and working-day rule instead of silently resetting them to today/direction defaults. Keep open until deferred recurring-form/widget checks pass.
- [ ] **P2 — Remove the arbitrary first-24-payment limit from “Change future payment”.** For long-running small-payment debts, users cannot choose an effective payment beyond the first 24 projected installments. Support a date/payment picker or paged schedule without forcing users to edit the debt’s base rule.

  **S09-22 — Partial (implementation uploaded; checks pending):** Change-future-payment no longer truncates selection to the first 24 dates; it uses a lazy full-plan picker so later projected payments remain selectable without eagerly building every option. Keep open until deferred widget/analyze checks pass.

### Section 10 — Layouts, themes, miniature previews & appearance system

Evidence reviewed: [lib/layout_designs.dart](../local_app/lib/layout_designs.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [lib/database.dart](../local_app/lib/database.dart), [test/layout_designs_test.dart](../local_app/test/layout_designs_test.dart).

- [ ] **P1 — Make all 16 presets genuinely different across the whole app, not just palette/navigation.** Calendar, Recurring, Balance, Debts and Settings should each use preset-specific information hierarchy, spacing, card composition, control placement and density while preserving the same financial semantics and accessibility invariants.

  **S10-01 — Partial:** Sixteen presets and navigation/geometry variants exist; whole-app structural differentiation is incomplete.
- [ ] **P1 — Make miniature/full previews faithfully render the production layout structure.** The current picker changes colours/navigation, but `_MiniCalendar` and `_DemoCalendar` use largely the same generic Calendar composition regardless of `calendarStructure`. Reuse the real design-system/layout composition with synthetic data so preview and applied UI cannot drift.

  **S10-02 — Partial:** Synthetic miniature/full previews exist; they do not faithfully share all production compositions.
- [ ] **P1 — Separate preset selection from user overrides.** Persist the chosen preset and optional overrides (accent, brightness, density, surfaces/borders, navigation preferences, Calendar display, accessibility) as distinct state so selecting a preset has deterministic defaults without destroying deliberate accessibility/user customisation.

  **S10-03 — Partial:** Preferences are stored separately in places, but deterministic preset defaults/override inheritance are incomplete.
- [ ] **P1 — Add “Restore preset defaults”.** Reset only the current preset’s optional appearance overrides while preserving financial data and accessibility overrides that must take precedence over decoration.

  **S10-04 — Partial (implementation uploaded; checks pending):** Appearance now offers a guarded, confirmed Restore preset defaults action. A single SQL UPDATE restores the preset accent and comfortable density; preset selection, Theme mode, brightness, text scaling, high contrast, Reduce animation, currency/date and financial data are preserved. Apply waits for the Appearance route’s completed frame. Validation remains deferred.
- [ ] **P1 — Do not silently overwrite Theme mode when applying a layout.** `_chooseAppLayout` currently changes `themeMode` to the preset’s native light/dark value. Let the preview show the preset’s native recommendation, but preserve System/Light/Dark unless the user explicitly chooses to change it.

  **S10-05 — Partial (implementation uploaded; checks pending):** Applying a layout now changes only the layout preset and preserves the user’s independent Theme mode instead of silently forcing the preset’s native light/dark value. Keep open until deferred widget/analyze checks verify Appearance behavior.
- [ ] **P1 — Rebuild Appearance around the approved control groups.** Use explicit sections: Presets; Colour & Brightness; Surfaces & Borders; Layout & Navigation; Calendar Display; Accessibility. Provide live preview where safe, then one Apply action for structural changes instead of mixing immediate-save and next-launch behavior.

  **S10-06 — Partial (implementation uploaded; checks pending):** Appearance now follows the approved group order exactly: Presets; Colour & Brightness; Surfaces & Borders; Layout & Navigation; Calendar Display; Accessibility. Non-structural controls apply live through one root refresh path; structural preset selection keeps miniature preview plus explicit Save & apply. Full staged override preview/commit remains deferred.
- [ ] **P1 — Give the two wide-focused presets a deliberate landscape-first composition without hard-locking orientation by default.** Their previews and applied UI should clearly differ on wide screens, while retaining a safe portrait fallback for accessibility and device rotation.

  **S10-07 — Partial (implementation uploaded; checks pending):** The two wide-focused presets now use a deliberate landscape workspace with a larger pinned day-details pane in production and matching synthetic preview composition, while widths below 900 logical pixels fall back to the normal portrait Calendar. Widget coverage asserts the pinned workspace appears only on wide surfaces. Deferred visual/device review remains.
- [ ] **P1 — Store stable preset identifiers instead of relying on list index.** `layout_style` currently maps directly to the ordered list index. Introduce stable IDs/keys and a migration so reordering, inserting or retiring presets cannot silently change an existing user’s chosen design.

  **S10-08 — Open / unverified:** Persistent layout_style still addresses the ordered preset list by integer/index.
- [ ] **P2 — Add preset design tokens for typography, spacing, icon treatment, surface depth and component geometry.** Reduce per-screen hard-coded dimensions and make each preset internally coherent rather than applying only colours/radii around otherwise shared widgets.

  **S10-09 — Partial (implementation uploaded; checks pending):** Added shared structural preset tokens for page spacing, section gaps, title/body typography, icon sizing, border depth and control padding, and wired them into ThemeData/card/app-bar/list-tile/button styling. Token catalogue tests require multiple structural signatures across the 16 presets. More screen-specific composition tokens and deferred visual review remain.

### Section 11 — Buttons, controls, forms & interaction consistency

Evidence reviewed: [lib/layout_designs.dart](../local_app/lib/layout_designs.dart), [lib/app/home.dart](../local_app/lib/app/home.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [lib/features/recurring/recurring_tab.dart](../local_app/lib/features/recurring/recurring_tab.dart), [test/page_smoke_test.dart](../local_app/test/page_smoke_test.dart).

- [ ] **P1 — Guarantee accessible hit targets independently of visual button height.** Some presets request visual button heights down to 38 logical pixels. Keep the intended visual geometry but enforce at least the platform-recommended interactive hit area for all buttons, nav destinations, icon actions and custom InkWells.

  **S11-01 — Partial (implementation uploaded; checks pending):** All layout themes force `MaterialTapTargetSize.padded`; layout-picker selection surfaces and preview top-navigation InkWells now also enforce at least 48×48 logical-pixel interactive bounds. Widget regressions apply Android tap-target guidance to those custom surfaces. Other custom controls and deferred full-device verification remain.
- [ ] **P1 — Create one reusable async-action guard.** Backup, restore, update install, security changes, imports and other async controls must disable/relabel while running so rapid taps cannot start duplicate operations or overlapping dialogs.

  **S11-02 — Partial (implementation uploaded; checks pending):** Added one reusable keyed `AsyncActionGuard` with duplicate suppression and observable busy state. Excel import, Safety Backup, Recovery Backup, restore and downloaded-update install now use it; backup/restore controls disable or relabel while running. PIN/security and a few specialised local actions still retain dedicated guards, so full consolidation remains.
- [ ] **P1 — Standardise destructive actions.** Delete/reset/disconnect/disable-security controls should use consistent danger styling, plain-language consequence text, appropriate confirmation, and verified Undo/rollback semantics where the data model can support it.

  **S11-03 — Partial (implementation uploaded; checks pending):** Destructive debt deletion and financial reset now use explicit error-colour danger actions and clearer irreversible labels while retaining confirmation, debt Undo, and pre-reset Safety Backup protections. Other destructive surfaces and end-to-end restoration verification still need the same consistency checks.
- [ ] **P1 — Replace silent form rejection with visible inline validation.** PIN mismatch/length, Recovery passphrase mismatch/length, empty account names, invalid custom-backup frequency and similar cases currently leave Save doing nothing. Show field-level errors, focus the failing field and announce errors accessibly.

  **S11-04 — Partial (implementation uploaded; checks pending):** Balance-account, custom backup frequency, Recovery passphrase and PIN dialogs now share the inline/focus pattern with Recurring and Debt add/edit forms. Recurring validates name, exact amount, effective/first date and custom interval; Debt validates name, opening balance and default payment, clears errors on edit and focuses the first invalid control. Other secondary dialogs still need the same treatment.
- [ ] **P1 — Give custom navigation/control surfaces full selected/focus semantics.** The custom top navigation and layout-picker cards use `InkWell` rather than semantic navigation widgets. Expose role, selected state, label, keyboard focus and activation consistently.

  **S11-05 — Partial (implementation uploaded; checks pending):** Custom production top navigation plus layout-picker selection cards and preview top tabs now expose explicit button/tab labels and selected state. Picker preview actions are separate focusable controls instead of being nested inside the selectable card surface. Other custom-control semantic coverage remains.
- [ ] **P1 — Apply the preset component system to every control family.** Filled/Outlined buttons are themed, but TextButton, IconButton, PopupMenu, Dropdown, Switch, chips, date controls and segmented/mode controls should also inherit consistent preset geometry/contrast without losing usability.

  **S11-06 — Partial (implementation uploaded; checks pending):** Preset theming now extends beyond Filled/Outlined controls to TextButton, IconButton, PopupMenu, DropdownMenu, Switch, SegmentedButton and DatePicker families, reusing each preset’s colour, border and geometry tokens while retaining padded interaction sizes. A catalogue regression checks all 16 themes expose the extended component styles. Remaining custom/non-Material controls and deferred visual verification keep this open.
- [ ] **P1 — Add keyboard/focus traversal for wide/tablet layouts.** Define logical focus order, Enter/Space activation, Escape/Back behavior and visible focus indicators for navigation, forms, dialogs and menus.

  **S11-07 — Partial (implementation uploaded; checks pending):** Top navigation retains explicit numeric ordering, while production rail/drawer and preview rail navigation now sit inside deterministic reading-order focus groups so native Navigation widgets keep Enter/Space semantics. Widget coverage checks rail/drawer participation. Real hardware keyboard, Escape/Back and switch-access acceptance remain deferred.
- [ ] **P2 — Standardise loading, disabled, empty and unavailable states.** Every active-looking control must either perform its action or clearly explain why it is unavailable; avoid no-op buttons and ambiguous disabled states.

  **S11-08 — Partial (implementation uploaded; checks pending):** Settings section dialogs reject re-entrant rapid taps; Recovery Backup creation/restore, manual Safety Backup creation and Reset financial data reject re-entry for their full async flows; downloaded-update installation rejects repeat taps; Set/Change PIN and Turn PIN off share one busy guard covering reauthentication and secure-state transitions; debt deletion now rejects repeat taps through confirmation/delete/Undo setup. Broader duplicate-write guards for remaining Save/Delete and other async actions remain.
- [ ] **P2 — Add rapid-interaction regression tests.** Double-tap Save/Delete/Backup/Install, repeated tab switching and fast dialog open/close sequences must not duplicate financial writes or create overlapping routes.

  **S11-09 — Partial (implementation uploaded; checks pending):** Added deterministic widget regressions for rapid primary navigation, double-action debt save and double-action debt delete confirmation, asserting one resulting write/dialog and a stable final destination. Backup/install platform-handoff rapid-tap coverage remains for deferred integration/device tests.

### Section 12 — Accessibility

Evidence reviewed: [lib/app/accessibility_preferences.dart](../local_app/lib/app/accessibility_preferences.dart), [lib/app/app_shell.dart](../local_app/lib/app/app_shell.dart), [lib/layout_designs.dart](../local_app/lib/layout_designs.dart), [lib/features/calendar/calendar_tab.dart](../local_app/lib/features/calendar/calendar_tab.dart), [test/accessibility_preferences_test.dart](../local_app/test/accessibility_preferences_test.dart).

- [x] **P0 — Preserve system Reduce Motion.** `MediaQuery.disableAnimations` is currently overwritten with the app’s `reduceAnimation` setting, so an OS-level reduce-motion request can be turned off by the app. Effective motion reduction must be `systemReduceMotion || appReduceMotion`, never weaker than the platform accessibility setting.

  **S12-01 — Complete:** Effective motion reduction ORs system and app preferences; accessibility_preferences_test covers every combination.
- [x] **P0 — Complete the global text-scaling fix already identified in Section 8.** Do not replace the platform text scaler with 0.92/1.0/1.14. Compose the app preference with the system scaler using bounded, tested behavior so device accessibility font size remains authoritative.

  **S12-02 — Complete:** App text preferences compose with the platform scaler and cannot shrink enlarged system text; regression tests pass.
- [ ] **P1 — Add Flutter Accessibility Guideline tests to every primary surface.** Run Android/iOS tap-target, labelled-target and contrast checks for Calendar, Recurring, Balance, Debts, Settings, onboarding, lock screen, backup/restore and the layout picker.

  **S12-03 — Partial (implementation uploaded; checks pending):** Added Flutter Accessibility Guideline coverage for Calendar, Recurring, Balance, Debts, Settings, onboarding, the locked app surface, Backup & sync and the layout picker, checking Android/iOS tap targets, labelled targets and rendered text contrast. Deferred Flutter execution and real-device review remain.
- [ ] **P1 — Add TalkBack acceptance tests/manual scripts.** Verify complete reading order, meaningful control labels, selected states, financial value context, dialog focus trapping/return, validation announcements and Calendar day semantics without relying on sight.

  **S12-04 — Partial (implementation uploaded; checks pending):** Added `docs/TALKBACK_ACCEPTANCE.md` with synthetic-data manual acceptance coverage for onboarding/lock, all primary destinations, Calendar day semantics, financial-value context, dialogs, validation, backup/restore, layout picker, focus return and announcements. Real-device TalkBack execution remains deferred.
- [ ] **P1 — Make large-text layouts reflow instead of clipping.** Replace fixed-height app bars/nav strips/dialog compositions where necessary; verify at large system font/display scale with long currency values and all 16 presets.

  **S12-05 — Partial (implementation uploaded; checks pending):** Added a production-shell widget matrix that cycles all 16 presets at 2× system text on a compact phone with a long currency balance, plus the two wide-focused presets in landscape, failing on Flutter layout exceptions/overflows. Real-device display-scale/TalkBack verification and any failures exposed by deferred execution remain.
- [ ] **P1 — Verify high contrast against composited surfaces, not only raw colour tokens.** Glass transparency, alpha highlights, gradients, disabled states and selected navigation must pass rendered contrast checks in light/dark/high-contrast modes.

  **S12-06 — Partial (implementation uploaded; checks pending):** Added rendered Flutter text-contrast guideline coverage across all 16 presets with High contrast enabled on the production Calendar, complementing the existing raw-token contrast tests and primary-surface accessibility suite. Light/dark composited screenshots, disabled-state review and real-device glass/gradient verification remain deferred.
- [ ] **P1 — Ensure status is never conveyed by colour alone.** Positive/negative, low-balance, connected/error, selected, recorded/planned and destructive states need text/icon/semantic distinctions that remain clear in grayscale and common colour-vision deficiencies.

  **S12-07 — Partial (implementation uploaded; checks pending):** The Calendar day breakdown now renders low-balance state with an explicit warning icon and `Low balance` text, while normal days state `Above threshold`, so the key threshold state no longer depends on border/value colour. Existing money-in/out, recorded/planned, connected, archived and destructive states retain text/icon cues. A widget regression covers the low-balance path; broader all-surface grayscale/device review remains deferred.
- [ ] **P1 — Add keyboard/switch-access focus support.** Interactive custom surfaces need visible focus, deterministic traversal and activation semantics on tablets/desktops/accessibility switches even though Android touch remains the primary platform.

  **S12-08 — Partial (implementation uploaded; checks pending):** Custom top navigation and layout-picker selection surfaces now explicitly support keyboard/switch focus with visible focus feedback. The 16-preset picker uses `OrderedTraversalPolicy` plus stable numeric ordering for each select/preview action, while native bars/rails retain Flutter focus behavior. Rail/drawer hardware-keyboard and real switch-access verification remain deferred.
- [ ] **P2 — Announce important dynamic changes accessibly.** Save failures, backup completion, sync/update status, validation errors and financial recalculation results should be surfaced through semantic/live-region-friendly UI rather than transient visual-only snackbars where critical.

  **S12-09 — Partial (implementation uploaded; checks pending):** Recurring and Debt validation now surface a visible semantic live-region summary in addition to field-level errors and focus movement, so failed saves are not transient visual-only snackbars. The existing unexpected-error banner is also a live region. Backup completion, sync/update status and financial recalculation announcements still need broader coverage.

### Section 13 — Performance

Evidence reviewed: [lib/features/recurring/recurring_tab.dart](../local_app/lib/features/recurring/recurring_tab.dart), [lib/features/debts/debts_tab.dart](../local_app/lib/features/debts/debts_tab.dart), [lib/features/calendar/calendar_tab.dart](../local_app/lib/features/calendar/calendar_tab.dart), [lib/app/home.dart](../local_app/lib/app/home.dart), [lib/database.dart](../local_app/lib/database.dart).

- [ ] **P1 — Cache/batch Recurring next-occurrence calculations.** The Recurring page repeatedly generates holidays and up to ~1100 days of occurrences per rule during sort and row rendering, and calls the same calculation multiple times per item. Compute one bounded next-occurrence result per rule/change and reuse it.

  **S13-01 — Partial (implementation uploaded; checks pending):** Recurring now builds one shared bounded holiday preview window per screen build and computes each displayed rule's next occurrence once for sorting/rendering; the draft preview reuses the same window. Keep open until the deferred analysis/widget checks pass.
- [ ] **P1 — Stop reloading the complete financial snapshot after every small mutation.** `MoneyCalendarHome._refresh` performs a full snapshot reload and month reprojection after each financial change. Move to domain/range-scoped invalidation and incremental repository updates while keeping correctness tests.

  **S13-02 — Open / unverified:** Home._refresh still reloads the full snapshot after mutations.
- [ ] **P1 — Move integrity/diagnostic database scans off the UI isolate.** “Verify data” and Help/App health currently call database verification synchronously from UI flows; run integrity/foreign-key checks through the database worker with progress/cancellation-safe UI.

  **S13-03 — Open / unverified:** Integrity and diagnostic scans still execute synchronously on UI paths.
- [ ] **P1 — Cache debt projections and avoid rendering unbounded future schedules on every rebuild.** Debt cards can generate up to thousands of future payments per debt. Compute summaries lazily and page/expand the detailed future schedule on demand.

  **S13-04 — Partial (implementation uploaded; checks pending):** Debt cards now reuse payoff projections across UI-only rebuilds while the immutable financial snapshot objects are unchanged, clear the cache when the snapshot/day changes, and bound future-payment row construction to 24 entries at a time with explicit incremental expansion. Keep open until deferred analysis/widget/performance checks confirm the cache and paging behavior.
- [ ] **P1 — Use lazy list/sliver builders for potentially long finance/history pages.** Recurring, debts, activity/history and future-payment lists should not construct every row eagerly once realistic multi-year datasets exist.

  **S13-05 — Partial (implementation uploaded; checks pending):** Debt future schedules now render in 24-row increments and Forecast Upcoming expands in 80-item pages rather than eagerly constructing the full visible list. Other finance/history surfaces still need lazy/sliver conversion and deferred long-history profiling.
- [ ] **P1 — Enforce the profile-mode performance budgets defined in Section 6.** Measure startup, Calendar month change, first-open of each tab, long-list scrolling, Forecast, layout switching, backup/import and large-history interaction on representative real Android hardware/profile mode.

  **S13-06 — Open / unverified:** No enforced real-device/profile performance budget suite is present.
- [ ] **P2 — Add binary/app-size budgets.** Track APK/AAB size and native dependency growth; investigate regressions with Flutter size analysis so adding themes, native libraries or sync support cannot silently bloat releases.

  **S13-07 — Partial (implementation uploaded; checks pending):** Offline CI gates now enforce separate debug APK/release APK/AAB archive ceilings and uncompressed native-library totals per ABI, retaining JSON size inventories. Synthetic gate tests cover ABI separation, bundle paths, oversize archives and native growth. Initial ceilings are explicitly uncalibrated until a real build runs; see docs/QUALITY_GATES.md.
- [ ] **P2 — Profile theme/layout rebuild cost.** Applying appearance changes should not rebuild/reload finance state unnecessarily; verify that purely visual changes stay below frame/jank budgets.

  **S13-08 — Partial (implementation uploaded; checks pending):** Added a root-rebuild regression proving theme/accent/density changes reuse the already-loaded immutable financial snapshot and do not trigger another full snapshot decode. Real Android profile-mode frame/jank measurements and explicit timing budgets remain deferred.

### Section 14 — Dependencies, libraries & supply chain

Evidence reviewed: [pubspec.yaml](../local_app/pubspec.yaml), [pubspec.lock](../local_app/pubspec.lock), [lib/app/home.dart](../local_app/lib/app/home.dart), [test/excel_importer_test.dart](../local_app/test/excel_importer_test.dart), [test/database_test.dart](../local_app/test/database_test.dart). Also [.github/workflows/local-only-build.yml](../.github/workflows/local-only-build.yml) and [.github/dependabot.yml](../.github/dependabot.yml).

- [ ] **P1 — Align the declared SDK floor with the locked toolchain.** `pubspec.yaml` currently says Dart >=3.10, while `pubspec.lock` requires Dart >=3.12 and Flutter >=3.44. Either raise the declared minimum/toolchain documentation or deliberately select compatible dependency versions; CI and local setup must agree.

  **S14-01 — Partial (implementation uploaded; checks pending):** pubspec now declares Dart >=3.12, matching the committed lockfile floor while retaining the existing <4.0 upper bound. No dependency versions changed. Keep open until deferred lockfile/pub-get/analyze/build checks pass.
- [ ] **P1 — Add a vulnerability/license/SBOM gate.** Dependabot and `dart pub outdated` are useful but do not constitute a release security gate. Generate a dependency inventory/SBOM and fail or require review on known vulnerable, withdrawn, disallowed-license or unexpected native packages.

  **S14-02 — Partial (implementation uploaded; checks pending):** CI now runs a deterministic local dependency policy gate and generates a CycloneDX 1.5 SBOM from the committed Dart lockfile. It fails on unexpected direct dependencies, non-exact direct hosted pins, pin/lock mismatches, unapproved package sources and missing hosted SHA-256 lock hashes, and reports native-sensitive direct packages. Current vulnerability/advisory and license-policy enforcement still needs a trusted live data source, so this item remains open.
- [ ] **P1 — Review direct dependency updates one at a time with regression tests.** At audit time `crypto` 3.0.7 is newer than pinned 3.0.6 and `excel_plus` 2.23.0 is newer than 2.22.0. Do not bulk-upgrade; validate security, import fixtures, native permissions, build output and lockfile diffs for each change.

  **S14-03 — Partial:** Individual dependency PRs exist, but the requested reviewed/tested update sequence is not complete.
- [ ] **P1 — Treat Excel parsing as a high-risk input dependency.** Maintain malformed/adversarial workbook fixtures, size/resource limits and deterministic parser tests around every `excel_plus` update before accepting imported financial data.

  **S14-04 — Partial:** Import size limits and parser tests exist; adversarial/resource-exhaustion workbook fixtures remain.
- [ ] **P1 — Reassess and preferably remove `open_filex`.** It is only used to hand a verified APK to Android and has had no stable update for roughly 18 months. Extend the existing native Android method channel to launch the verified installer directly if that reduces permissions/supply-chain surface safely.

  **S14-05 — Open / unverified:** open_filex 4.7.0 is still a direct dependency and updater dependency.
- [ ] **P1 — Document and verify sqlite3mc native provenance on every `sqlite3` upgrade.** Record the exact native source/build inputs used by the hook, verify encrypted database compatibility, and include open/migrate/backup/restore tests before accepting a new native asset.

  **S14-06 — Partial (implementation uploaded; checks pending):** `docs/SQLITE_NATIVE_PROVENANCE.md` now records the pinned `sqlite3` version/lockfile hash, sqlite3mc hook selection, Flutter/Gradle build inputs and mandatory encrypted open/migrate/backup/restore/native-output checks. The remaining gap is build-environment capture of the exact upstream sqlite3mc source identifier and deterministic native-library/output hashes. Keep open until that evidence is produced during deferred build verification.
- [ ] **P2 — Keep exact direct pins plus lockfile, but separate security updates from routine churn.** Dependabot security fixes should receive priority; routine package updates should be grouped/limited so they remain reviewable and do not destabilise financial logic.

  **S14-07 — Partial (implementation uploaded; checks pending):** `docs/DEPENDENCY_REVIEW_POLICY.md` now explicitly prioritises security advisories over routine version churn, requires one-at-a-time review of direct production dependency changes, retains exact pins/lockfile discipline and defines extra review for native/security-sensitive packages. Keep open until the deferred supply-chain/CI review validates the policy against the final dependency workflow.
- [ ] **P2 — Periodically justify every direct dependency.** Remove packages whose functionality can be implemented safely with Flutter/Dart/platform APIs already present, especially when they add native code, permissions or large transitive graphs.

  **S14-08 — Partial (implementation uploaded; checks pending):** `docs/DEPENDENCY_REVIEW_POLICY.md` now records every direct runtime/dev dependency, its current role, why it is direct and its main risk/removal condition, including `open_filex` as the preferred removal candidate. Keep open until the deferred dependency review confirms the table against the final source/build graph.

### Section 15 — Tests, CI & verification

Evidence reviewed: [pubspec.yaml](../local_app/pubspec.yaml), [test/page_smoke_test.dart](../local_app/test/page_smoke_test.dart), [test/startup_smoke_test.dart](../local_app/test/startup_smoke_test.dart). Also [.github/workflows/local-only-build.yml](../.github/workflows/local-only-build.yml) and [.github/dependabot.yml](../.github/dependabot.yml).

- [x] **P1 — Make static-analysis warnings fail CI.** The workflow currently runs `flutter analyze --no-fatal-infos --no-fatal-warnings`, allowing warning-level regressions to pass. Promote warnings to failures and suppress only individually justified rules.

  **S15-01 — Complete:** CI uses flutter analyze --no-fatal-infos without --no-fatal-warnings; warning failures are enabled and current CI passes.
- [ ] **P1 — Add a real Android `integration_test/` suite.** The repository currently has 11 unit/widget test files and no integration-test directory. Exercise onboarding/lock, Calendar, recurring, balance, debt, backup/restore, import, layout switching and update handoff through the complete app on Android.

  **S15-02 — Open / unverified:** No Android integration_test directory/suite exists.
- [ ] **P1 — Add release-critical install/update/restore device tests.** Install a signed prior build, create synthetic data, update to the candidate APK, verify migration/data continuity/signature identity, restore a Recovery Backup, then verify reinstall/device-transfer behavior.

  **S15-03 — Open / unverified:** No signed prior-install/update/restore device test pipeline exists.
- [ ] **P1 — Add a device/API/form-factor matrix.** Cover Android API 24 minimum, a mid-level version and current target; representative phone/tablet/wide layouts; portrait/landscape; large text; high contrast; reduce motion and process recreation.

  **S15-04 — Partial (implementation uploaded; checks pending):** Added `docs/ANDROID_DEVICE_ACCEPTANCE_MATRIX.md` defining API 24 minimum, API 30 mid-level, pinned target-SDK phone, tablet/wide and physical-profile lanes across portrait/landscape, large text, high contrast, Reduce Motion and process recreation. Source widget coverage exercises compact/wide large-text layout switching; emulator/device execution is still deferred.
- [ ] **P1 — Add visual golden/screenshot tests for all 16 presets.** Capture representative Calendar plus Recurring/Balance/Debts/Settings screens at phone and wide sizes so structural/theme regressions are reviewable, while keeping synthetic data only.

  **S15-05 — Open / unverified:** No all-16-preset golden/screenshot suite exists.
- [ ] **P1 — Add code-coverage reporting with risk-based gates.** Require strong coverage for finance engine, migrations, backup/restore, sync metadata, security/auth and update verification rather than relying on a single global percentage.

  **S15-06 — Partial (implementation uploaded; checks pending):** Flutter CI now emits LCOV and enforces individual critical-file coverage floors for finance, database/migrations/sync metadata, backup/import, authentication and update verification. Missing/empty coverage fails; duplicate LCOV records cannot inflate line counts. JSON summaries and raw LCOV are retained. Targets are acceptance criteria, not measured current coverage; deferred Flutter CI may expose tests still needed.
- [ ] **P1 — Add dependency/security review to PR CI.** Fail or require approval for unexpected dependency/native-permission changes, vulnerable packages, lockfile mutations and Android manifest permission expansion.

  **S15-07 — Partial (implementation uploaded; checks pending):** PR CI now adds an explicit direct-dependency policy gate on top of lockfile/secret/permission checks: unreviewed direct dependency names or sources fail until the reviewed policy changes with them, exact pins must match the lockfile, and native-sensitive direct packages are surfaced in JSON evidence. Vulnerability/license advisory enforcement remains outstanding.
- [ ] **P1 — Add deterministic format/lint checks.** Run `dart format --output=none --set-exit-if-changed` (or current equivalent) plus fatal analysis before tests/build to keep review noise and style drift out of functional changes.

  **S15-08 — Partial (implementation uploaded; checks pending):** CI now runs `dart format --output=none --set-exit-if-changed` across app/test Dart sources and fully fatal `flutter analyze` before tests/build. Keep open until the deferred PR checks execute successfully.
- [ ] **P1 — Persist useful failure artifacts.** On integration/golden/performance failures, upload screenshots, Flutter timelines, test logs and privacy-safe diagnostics so CI failures can be diagnosed without reproducing private user data.

  **S15-09 — Partial (implementation uploaded; checks pending):** CI now captures and uploads privacy-safe Dart-format, Flutter-analysis and unit/widget-test logs on failure with short retention. Integration/golden/performance screenshots and timelines remain to be added when those suites exist. Keep open pending deferred workflow validation.
- [ ] **P2 — Add stress/flakiness runs for lifecycle/navigation/gesture tests.** Repeat the historically fragile startup, lock/background, layout switch and pinch/scroll cases under deterministic clocks rather than masking flakes with automatic retries.

  **S15-10 — Partial (implementation uploaded; checks pending):** Deterministic stress coverage now repeats primary navigation, screen-privacy inactive/resume cycles, Calendar zoom-in/Fit cycles and sequential switching through all 16 layout presets using bounded pumps rather than retries. True pinch/scroll gesture repetition and Android process/device stress remain deferred.
- [ ] **P2 — Keep PR #22 draft/red until production pinch logic lands.** Rebase it onto current `main`, add the actual fix and passing regression tests, then merge only when the normal CI and new gesture acceptance criteria are green.

  **S15-11 — Partial:** PR #22 is still draft and unmerged; production pinch changes and passing acceptance checks are not integrated.

### Section 16 — Updates, releases, signing & installation

Evidence reviewed: [android/app/build.gradle.kts](../local_app/android/app/build.gradle.kts), [android/app/src/release/AndroidManifest.xml](../local_app/android/app/src/release/AndroidManifest.xml), [lib/services/apk_update_verifier.dart](../local_app/lib/services/apk_update_verifier.dart), [lib/features/settings/settings_tab.dart](../local_app/lib/features/settings/settings_tab.dart), [lib/app/app_metadata.dart](../local_app/lib/app/app_metadata.dart). Also [.github/workflows/local-only-build.yml](../.github/workflows/local-only-build.yml) and [.github/dependabot.yml](../.github/dependabot.yml).

- [x] **P0 — Never expose release-signing secrets to pull-request builds.** The current workflow runs on `pull_request` and uses repository release-signing secrets whenever present. Same-repository PR workflows can access repository secrets. PRs must always build unsigned/debug/test artifacts; release signing must be impossible outside a protected trusted release event.

  **S16-01 — Complete:** PR jobs build debug only; signing is gated to workflow_dispatch on main, and current PR CI skips both release jobs.
- [x] **P0 — Isolate signing from arbitrary Flutter/Gradle/build-hook execution.** The current `flutter build apk/appbundle --release` runs while keystore/password secrets are in the environment, so project/dependency/native build code executes in the same secret-bearing step. Build unsigned release artifacts first, then sign in a minimal isolated signing job/step that does not execute project build scripts.

  **S16-02 — Complete:** Unsigned builds and signing are separate jobs; the signing job has no checkout or project build execution.
- [ ] **P0 — Put signing keys in a protected release environment and protect `main`.** Require approved release events/branch or tag rules before environment secrets are exposed; the repository currently reports `main` as unprotected. No trusted signed artifact should be produced from an unreviewed mutable branch.

  **S16-03 — Partial:** Workflow names a release-signing environment, but configured protection/secrets are unverified and main remains unprotected.
- [ ] **P1 — Make Stable/Test update channels real security boundaries.** `update_channel` currently changes Settings text only; the APK verifier accepts any newer same-signed APK. Publish signed/verified channel metadata and refuse test builds when Stable is selected unless the user explicitly opts into the test channel.

  **S16-04 — Open / unverified:** Update channel remains a preference label without verified signed channel metadata enforcement.
- [ ] **P1 — Establish one release-version source of truth.** Version is manually duplicated across `pubspec.yaml`, `build.gradle.kts`, `app_metadata.dart`, workflow checks and artifact names. Generate/derive these from one version manifest and fail if generated files drift.

  **S16-05 — Open / unverified:** Version declarations remain duplicated across Dart, pubspec, Gradle and CI.
- [ ] **P1 — Publish a versioned signed release manifest.** Include package ID, versionName/versionCode, channel, minimum/maximum compatible database schema, signer fingerprint and APK SHA-256. The app’s update flow should display and validate this metadata before installation.

  **S16-06 — Partial:** Build-info includes checksums/signer identity; a versioned signed manifest consumed by the app is absent.
- [ ] **P1 — Add build provenance and SBOM attestation where the GitHub plan supports private-repo attestations.** Otherwise publish equivalent signed provenance/SBOM alongside the private release artifact. Verification must be part of the release/consumer procedure, not merely generated.

  **S16-07 — Partial (implementation uploaded; checks pending):** Unsigned release preparation now generates a deterministic CycloneDX SBOM from the exact committed lockfile, records its SHA-256 in build info, and carries the SBOM through the signing-only job alongside signed APK/AAB artifacts. A GitHub/private-repo attestation or equivalent signed provenance plus consumer verification procedure is still outstanding.
- [ ] **P1 — Move trusted releases out of ephemeral workflow artifacts.** Publish approved signed builds to a durable private release location/tag with release notes, checksums/provenance and clear distinction from CI/test artifacts; retain workflow artifacts only for review/testing.

  **S16-08 — Open / unverified:** Trusted outputs remain workflow artifacts rather than durable private releases.
- [ ] **P1 — Add post-update health confirmation and rollback/recovery policy.** On first launch after update, verify schema, database integrity and critical invariants before marking the update successful. Preserve the verified pre-update Safety/Recovery state and document what happens if the new build cannot start after a migration.

  **S16-09 — Partial:** Pre-update backups and startup markers exist; complete version-specific health confirmation and recovery/rollback policy remain.
- [ ] **P1 — Improve the update UX without silently adding Internet permission.** The current flow sends the user to the private GitHub Actions page, requires manual download, then manual file selection. Keep the current local verifier, but design a lower-friction signed-manifest/download path only after explicit approval for networking/privacy changes.

  **S16-10 — Open / unverified:** Update UX still opens GitHub Actions and uses manual local APK selection.
- [ ] **P1 — Show release notes and exact identity before install.** Display current → candidate version/build, channel, signer verification, checksum/provenance status, database-migration impact and user-visible changes before the final Android installer handoff.

  **S16-11 — Partial (implementation uploaded; checks pending):** The pre-install dialog now shows current → candidate version/build, package ID, the verified signer SHA-256, selected local channel and explicit warnings that signed channel metadata/release notes/schema-compatibility provenance are not yet published by the APK. Keep open until the signed release-manifest work can supply and verify those remaining fields.
- [ ] **P2 — Reassess release-only `REQUEST_INSTALL_PACKAGES` as part of the final distribution design.** Keep it only if the chosen private update flow genuinely needs it and the distribution policy permits it; otherwise use a safer Android-supported installation handoff.

  **S16-12 — Partial (implementation uploaded; checks pending):** The installer permission now has a documented least-privilege rationale and removal triggers tied to the final distribution/native-installer design. Keep open until Android/device testing and the final distribution policy determine whether it can be removed.
