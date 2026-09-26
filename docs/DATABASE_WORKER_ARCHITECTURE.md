# Database Worker Architecture

Money Calendar uses a staged database-worker design to keep expensive startup database work away from Flutter's UI isolate without weakening the encrypted SQLite runtime profile.

## Startup worker

`DatabaseStartupWorker` runs in a dedicated Dart isolate and performs:

1. encrypted sqlite3mc open and key verification,
2. runtime-profile application,
3. pre-migration verified snapshot creation when needed,
4. schema migrations,
5. post-open financial snapshot loading.

The worker closes its native SQLite handle before returning. Only the immutable Dart `FinancialSnapshot`, current schema version and worker diagnostic name cross the isolate boundary.

The UI isolate then performs a short current-schema open and adopts the prepared snapshot instead of querying the complete financial dataset again. This preserves existing synchronous read APIs while removing migration/full-snapshot work from the startup event loop.

## Safety properties

- No SQLite `Database`/FFI handle is sent between isolates.
- The same installation database key and stable sync actor identity are used in worker and UI opens.
- The UI open still verifies the encrypted database and explicit SQLite runtime profile.
- A prepared snapshot is accepted only when the reopened database reports the current schema.
- Startup errors retain explicit phases so recovery/diagnostics can distinguish secure-storage, worker preparation and final-open failures.
- The loading screen remains live and reports the current startup phase.

## Remaining worker migration

This startup worker does **not** yet make every interactive persistence method asynchronous. The approved follow-up remains to move ongoing writes, large integrity checks, imports and other heavy database operations behind one controlled database-writer interface.

Do not introduce a second concurrent writer merely to make an individual screen asynchronous. The final architecture must preserve one authoritative writer path and refresh the UI snapshot only from committed results.

## Dependency decision

The current `sqlite3` package is intentionally retained for this stage. Its API is synchronous and its own documentation recommends background-isolate access for apps.

`sqlite_async` was evaluated but not adopted here because its normal configuration uses WAL, while Money Calendar has deliberately pinned rollback-journal mode pending encrypted backup/migration/crash-recovery evidence. Adding a new database abstraction at the same time as the worker boundary would also combine two independently risky changes.

References:
- https://pub.dev/packages/sqlite3
- https://api.dart.dev/dart-isolate/Isolate/run.html
- https://api.dart.dev/dart-isolate/SendPort/send.html
