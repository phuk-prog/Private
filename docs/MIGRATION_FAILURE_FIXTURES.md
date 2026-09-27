# Migration and Recovery Failure Fixtures

Money Calendar's database tests use real SQLite files rather than mocked repositories for migration and recovery failure coverage.

## Supported schema coverage

The migration suite now covers every supported historical schema version:

- v1 → current
- v2 → current
- v3 → current
- v4 → current
- v5 → current
- v6 → current
- v7 → current
- v8 → current

The v5-v8 fixtures are created as real SQLite databases with post-version tables/columns/triggers removed before `user_version` is set. Existing v1-v4 tests retain their historical schema-specific setup.

Each successful migration asserts preserved financial data and current-schema integrity.

## Failure injection

The suite also covers:

- **mid-chain migration failure:** a schema-7 database migrates through v8, then fails the v9 semantic-reference gate; Money Calendar must restore the exact schema-7 rollback snapshot rather than leaving the partially upgraded database.
- **corrupt source:** a truncated SQLite file is rejected without rewriting its bytes.
- **write/transaction failure:** a deliberate SQLite constraint failure during atomic financial replacement must roll the entire replacement back.
- **late restore failure:** a version-8 restore source passes historical schema validation but contains an invalid account reference; validation fails after staging/copy and the live financial database is rolled back unchanged.
- **verified rollback retention:** covered separately by the migration rollback retention tests.

## Recovery and import safety coverage

The same source test suite covers the chat-testable Section 4 recovery matrix:

- verified encrypted Safety Backup creation and re-open verification,
- truncated/corrupt Safety Backup rejection after it had previously verified,
- wrong Recovery Backup passphrase rejection,
- unsupported future-schema backup rejection,
- atomic financial replacement rollback on an injected write failure,
- late restore validation failure with the live database left unchanged,
- failed pre-database Recovery staging with the live database left untouched,
- generational retention selection across recent/daily/weekly generations,
- Recovery Backup restore into a different database path,
- portable-backup removal of live banking connection, consent, pending and sync-session state,
- restored bank-linked history returning as disconnected/manual account context.

Excel import preparation separately validates all ambiguous rows before apply, while
the apply path uses the same atomic financial replacement transaction tested above.

## Device-level failure coverage still required

True filesystem exhaustion, Android process death during native I/O, storage-device write faults, and a full uninstall/reinstall transfer on a real Android device cannot be represented faithfully by an ordinary Dart unit test. Those remain required release-critical Work/device integration and failure-injection scenarios.

Do not replace those device tests with a fake exception and claim disk-full coverage.
