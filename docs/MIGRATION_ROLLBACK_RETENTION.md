# Migration Rollback Snapshot Retention

Money Calendar keeps the verified pre-migration rollback snapshot only for the period in which it is still useful for safe recovery.

## Retention rule

1. Before migration, the source database must pass the pre-migration health gate.
2. A rollback snapshot is created through SQLite's backup API and independently verified.
3. The snapshot remains on disk through migration, post-migration validation and initial UI startup.
4. After the first usable app frame, Money Calendar records a successful-startup marker.
5. Rollback cleanup then re-runs the current-schema migration health gate.
6. Only if that health gate passes is the rollback snapshot deleted.
7. If validation or deletion fails, the app records diagnostics and leaves the snapshot in place.

The snapshot is therefore not removed merely because migration SQL completed.

## Failure behavior

- A migration failure retains/restores the verified rollback snapshot and startup does not mark success.
- A migrated database that later fails the post-startup health gate keeps the rollback snapshot.
- Cleanup failure is non-destructive: normal app use can continue, but the stale snapshot remains for later cleanup/investigation.

## Files

The canonical rollback file is:
`money_calendar.pre_migration.sqlite`

Cleanup also removes matching `-wal` and `-shm` sidecars defensively, although the current runtime profile uses DELETE rollback journal mode.

## Change rule

Do not rotate or delete a migration rollback snapshot before a confirmed healthy current-schema startup. Long-term user recovery belongs to verified Safety/Recovery Backups, not migration rollback files.
