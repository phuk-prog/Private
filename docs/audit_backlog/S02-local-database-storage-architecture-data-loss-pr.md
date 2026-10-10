# Section 2 — Local database, storage architecture & data-loss protection

Evidence reviewed: [lib/database.dart](../../local_app/lib/database.dart), [lib/data/financial_snapshot.dart](../../local_app/lib/data/financial_snapshot.dart), [test/database_test.dart](../../local_app/test/database_test.dart).

- [x] S02-01 · **P0 — Replace raw pre-migration file copies with a verified SQLite backup snapshot.** Do not rely on `File.copy` for migration rollback because future WAL/concurrent access can leave committed data outside the main database file. Create the rollback snapshot through SQLite's backup API, verify it, and restore from that verified snapshot on migration failure.

  **S02-01 — Complete:** Migration rollback uses SQLite backup(), independently verifies the snapshot and verifies restoration; snapshot regression test passes.
- [x] S02-02 · **P0 — Make financial upserts atomic and identity-preserving.** Replace delete-then-insert and `INSERT OR REPLACE` patterns for financial records with transactions and `ON CONFLICT ... DO UPDATE`/targeted `UPDATE` paths that preserve row IDs and sync UIDs. Cover repayment, balance-anchor, debt-change and debt-balance-anchor paths.

  **S02-02 — Complete:** Financial upserts preserve row/sync identity. Linked debt corrections now commit debt, linked entries, audit and sync metadata in one transaction/change group. New and existing-anchor failure injection proves rollback and successful retry; existing identity tests cover repayment, balance-anchor and debt-payment-change paths.
- [ ] S02-03 · **P0 — Make restore validation version-specific and strict.** Do not let a database claiming the current schema silently restore via generic common-column copying when required columns/constraints are missing. Validate exact expected schema for current backups, use explicit adapters for supported old schemas, run integrity/foreign-key/semantic checks, and fail without partial replacement on mismatch.

  **S02-03 — Partial (implementation uploaded; checks pending):** Current-schema signatures and version-specific required columns are checked. Current-schema restore now also rejects broken references and shared financial-domain violations before replacement; post-copy validation still protects supported legacy restores before commit. Regressions cover orphaned rows, malformed money and invalid debt/schedule semantics while preserving live data. Explicit legacy adapters and deferred full checks remain.
- [ ] S02-04 · **P1 — Strengthen relational integrity.** Add migration-safe foreign keys and/or explicit semantic constraints for critical account/transaction/debt references that are currently unconstrained, plus supporting indexes. Extend integrity checks because SQLite can only validate foreign keys that are actually declared.

  **S02-04 — Partial:** Existing foreign keys plus explicit orphan checks cover some references; complete migrated constraints/index coverage remains.
- [x] S02-05 · **P1 — Define and test an explicit SQLite runtime profile.** Deliberately set and test `foreign_keys`, busy timeout, journal mode, synchronous level and related pragmas for Android + sqlite3mc. Do not enable WAL blindly; select the profile only after encryption, backup, migration and crash-recovery tests pass.

  **S02-05 — Complete:** Foreign keys, busy timeout, DELETE journal and synchronous EXTRA are explicitly applied and tested.
- [ ] S02-06 · **P1 — Move database execution off the Flutter UI isolate.** Keep one controlled writer path and run database work in a background database isolate so large histories, migrations, integrity checks and imports cannot freeze the interface or create finance-state races.

  **S02-06 — Open / unverified:** Database open, queries and validation still execute synchronously; no database worker/isolate is present.
- [ ] S02-07 · **P1 — Stage a migration from the monolithic raw-SQL data layer to Drift over the same encrypted SQLite/sqlite3mc file.** Preserve the existing database file format and on-device authority. Use Drift for typed queries, repositories, transactions, schema snapshots and generated migration tests while retaining raw SQL where exact control is needed. Do not introduce a mandatory cloud database.

  **S02-07 — Open / unverified:** pubspec has sqlite3 but no Drift repositories or generated schema/migration layer.
- [ ] S02-08 · **P1 — Add complete migration fixtures and failure-injection tests.** Keep real schema snapshots for every supported database version and test v1→current, v2→current, v3→current, failed mid-migration rollback, corrupt source, disk-full/write failure and interrupted restore behavior.

  **S02-08 — Partial:** Migration tests exist for several old schemas; genuine fixtures for every version and disk-full/interruption/failure injection remain.
- [ ] S02-09 · **P1 — Verify database state before and after migrations.** Run an appropriate quick/integrity/semantic validation before destructive migration work, then validate the migrated database before considering the migration successful.

  **S02-09 — Partial:** The pre-migration snapshot is checked; normal migration completion does not run the required post-migration semantic validation.
- [ ] S02-10 · **P2 — Split `database.dart` by responsibility.** Separate connection/encryption setup, schema/migrations, backup/restore adapters and domain repositories so financial persistence changes are reviewable in smaller units and production code cannot bypass invariants through ad-hoc raw SQL.

  **S02-10 — Open / unverified:** Connection, migration, restore and domain persistence still share database.dart.
- [ ] S02-11 · **P2 — Define rollback-snapshot retention and cleanup.** Keep only the verified rollback state required for safe recovery and remove stale migration copies after a confirmed successful startup according to a documented retention rule.

  **S02-11 — Partial (implementation uploaded; checks pending):** Pre-destructive Safety Backups whose reason starts `before-` now retain only the latest 10 rollback copies (with checksum sidecars removed alongside pruned backups), while manual Safety Backups and Recovery Backups are excluded from this cleanup. The separate `money_calendar.pre_migration.sqlite` snapshot still needs verified-startup cleanup policy/implementation.
