# Money Calendar: quick start for Claude

This is a summary to keep sessions short. The full policy is in `MONEY_CALENDAR_CONTEXT.md`. Open that file only for the section you need (search for its heading) instead of reading all of it.

## Facts you need every time
- Flutter app in `local_app/`. Android package `uk.local.moneycalendar.money_calendar`.
- Version: `local_app/pubspec.yaml` (`0.0.N+build` gives visible version `0.NN`) and `local_app/lib/app/app_metadata.dart`.
- CI: `.github/workflows/local-only-build.yml`, about 13 minutes per run. It runs only when `local_app/**`, the workflow or `.github/dependabot.yml` change.
- Develop on a non-main branch through a PR. Never force-push, skip tests, weaken gates or change the signing identity.
- Never add network permissions, telemetry or remote services. Never commit financial data, keys or secrets.

## Keep token use low
- Don't read `local_app/pubspec.lock` whole; Grep it for the package you need.
- Skip `docs/superpowers/` (old plans) and `money_calendar_local_source.b64` / `source_parts/` (old base64 archives) unless the task names them.
- For audit progress, read `docs/MONEY_CALENDAR_AUDIT_STATE.json`. For an item's requirement, open only its
  section file `docs/audit_backlog/Sxx-*.md` and search for the ID (e.g. `S08-03`). Skip
  `docs/audit_backlog/00-overview-and-history.md` (dated history) unless asked.
- Don't re-verify things the user or this file already states. Check live PR/CI state once at the start, not repeatedly.
- CI: check once about 3 minutes after a push (fast format/analyzer failures), then about every 5 minutes. Read only the failing step's log, not the whole run.
- Push each coherent change as one commit. Every push to an open PR starts a full build.
- Don't start subagents for searches you can do with one Grep.

## Database layout
`LocalDatabase` is one Dart library split into part files. Open only the part you need:
`database.dart` (open, snapshot, integrity, balances, one-offs, audit), `database_schema.dart`
(schema, triggers, migrations), `database_preferences.dart`, `database_sync.dart`,
`database_banking.dart`, `database_recurring.dart`, `database_debts.dart`, `database_backup.dart`
(restore, verify, export). Each part is an `extension ... on LocalDatabase`; static members stay
in the class and are written `LocalDatabase.name` inside the parts.
Database tests are split the same way: `test/database_<topic>_test.dart` (preferences, integrity,
backup, migration, sync, recurring, banking, debts_accounts). Each file has its own setUp/tearDown.

## Calendar and Settings screens
The screen State classes keep fields, lifecycle and `build`; most methods live in part-file
extensions (all `part`s are declared in `lib/main.dart`). Calendar: `calendar_grid.dart` (month
grid), `calendar_forecast_view.dart`, `calendar_day_details.dart`, `calendar_editors.dart`.
Settings: `settings_security.dart`, `settings_backup.dart`, `settings_sections.dart`. Inside these
extensions call `_update(...)` instead of `setState(...)` (setState is protected). Methods that the
existing `_...Module` mixins declare abstract must stay in the class.

## Local checks (fast, run before pushing)
- `python3 -m unittest discover -s local_app/tool -p 'test_*.py'`
- With Flutter available: `dart format local_app/lib local_app/test`, `flutter analyze`, then focused tests (`flutter test test/<file>_test.dart`) before the full suite.
