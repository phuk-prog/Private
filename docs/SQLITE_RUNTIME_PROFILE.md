# SQLite Runtime Profile

Money Calendar applies one explicit runtime profile to the live encrypted SQLite/sqlite3mc database immediately after the installation key is accepted and before schema reads or migrations.

## Current profile

- `foreign_keys = ON`
- `busy_timeout = 5000` milliseconds
- `journal_mode = DELETE`
- `synchronous = EXTRA`
- `temp_store = MEMORY`
- `locking_mode = NORMAL`

Startup verifies every setting and fails closed if SQLite cannot apply the required profile.

## Why rollback journal, not WAL

Money Calendar does not enable WAL merely for performance. WAL introduces persistent `-wal` and `-shm` state, checkpoint behavior and additional backup/migration/crash-recovery cases. The current app already prioritizes verified snapshots and conservative recovery over concurrent database throughput.

WAL may be reconsidered only after encrypted-device tests cover:
- clean and crash-recovery startup,
- migration snapshot and rollback,
- Safety Backup and Recovery Backup creation/restoration,
- interrupted writes and low-storage behavior,
- process death during checkpoint/write activity,
- representative Android device performance.

## Durability choice

`synchronous = EXTRA` is deliberately stronger than the ordinary rollback-journal default. In DELETE journal mode SQLite adds an extra directory sync after journal removal, reducing the risk that a power failure exposes a transaction whose journal-file deletion was not durable.

## Busy behavior

A five-second SQLite busy timeout prevents immediate transient lock failures while remaining bounded. Long-running database work must still be moved off the Flutter UI isolate; this timeout is not a substitute for the approved database-isolate work.

## Change rule

Any runtime-profile change must be reviewed with encryption, migration, backup/restore and crash-recovery tests. Do not silently switch journal or synchronous modes in a routine dependency update.

SQLite references:
- https://www.sqlite.org/pragma.html#pragma_journal_mode
- https://www.sqlite.org/pragma.html#pragma_synchronous
- https://www.sqlite.org/wal.html
