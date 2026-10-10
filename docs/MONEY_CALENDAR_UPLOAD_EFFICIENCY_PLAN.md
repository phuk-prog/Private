# Money Calendar — Upload-Efficiency & Modularisation Plan

Status: **Approved — execute before ordinary remaining audit items**
Branch: `audit-implementation-source-only`
Scope: architecture/refactor only; no financial-rule, schema, permission, signing or product-feature changes unless separately approved.

## Why this is first

The current GitHub update path replaces complete file blobs. Several frequently changed files are large enough that small edits cause unnecessary transfer/review/conflict cost:

- `local_app/lib/database.dart` — about 150 KB
- `local_app/lib/features/calendar/calendar_tab.dart` — about 99 KB
- `local_app/test/database_test.dart` — about 95 KB
- `local_app/lib/features/settings/settings_tab.dart` — about 74 KB
- `local_app/lib/layout_designs.dart` — about 54 KB
- `docs/MONEY_CALENDAR_APPROVED_AUDIT_BACKLOG.md` — about 134 KB (split 10 October 2026 into `docs/audit_backlog/`, one file per section, items labelled with their state IDs)

The goal is not “small files at any cost”. The goal is **small independently changeable units with clear ownership**.

## Phase A — state/specification separation

Create a small state/checkpoint file (prefer JSON) containing:
- audit item implementation state;
- verification state;
- not-yet-implemented count;
- not-yet-verified count;
- latest implementation commit;
- current implementation/verification/release stage.

Keep the approved audit backlog as the immutable specification except when an approved requirement itself changes. Stop adding routine per-batch history to the large backlog and canonical context.

## Phase B — UI modularisation

### Calendar
Target cohesive units such as:
- `calendar_tab.dart` — orchestration only
- `calendar_grid.dart`
- `calendar_day_cell.dart`
- `calendar_day_details.dart`
- `calendar_month_header.dart`
- `calendar_zoom_controls.dart`
- `calendar_actions.dart`

### Settings
Target:
- `settings_tab.dart` — category/orchestration
- `appearance_settings.dart`
- `calendar_settings.dart`
- `security_privacy_settings.dart`
- `backup_sync_settings.dart`
- `update_settings.dart`
- `data_history_settings.dart`
- `help_about_settings.dart`

### Layout/design
Target:
- `design/layout_spec.dart`
- `design/layout_presets.dart`
- `design/money_theme.dart`
- `design/layout_picker.dart`
- `design/layout_preview.dart`

Use conservative Dart `part`/imports first when that materially lowers refactor risk. Convert to stronger module boundaries later only when tests and dependencies make the ownership clear.

## Phase C — focused test layout

Progress (10 October 2026): `database_test.dart` is split into eight `database_<topic>_test.dart` suites; the same 86 tests pass with identical names.

Split monolithic tests by responsibility, especially `database_test.dart`, into focused suites such as:
- migrations/integrity;
- financial snapshot/repository;
- recurring;
- debts;
- backup/restore/recovery;
- preferences/settings;
- audit/history.

Keep invariant tests close to the domain they protect.

## Phase D — database modularisation

Progress (10 October 2026): `LocalDatabase` instance methods are split by responsibility into part-file extensions (`database_schema`, `_preferences`, `_sync`, `_banking`, `_recurring`, `_debts`, `_backup`). Behaviour is unchanged; coverage is measured across `lib/database*.dart` at the same 80% minimum.

Do not split `database.dart` by arbitrary line count. Extract real responsibilities behind the existing LocalDatabase behaviour:
- connection/runtime profile;
- migrations/schema;
- finance snapshots/anchors/events;
- recurring persistence;
- debts/payments;
- preferences;
- backup/recovery/audit.

No schema or calculation change is permitted as part of this refactor. Any unavoidable behaviour change becomes a separate approved audit item with migration/invariant tests.

## Automation/write policy after modularisation

- One scheduled writer only.
- Read HEAD immediately before every write.
- Prefer atomic changes to focused modules.
- Do not rewrite large static documents for counters/checkpoints.
- Low-risk batches may contain several independent focused files.
- High-risk finance/migration/security changes stay small.
- Nightly verification remains separate from implementation.
