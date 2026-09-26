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

## Device-level failure coverage still required

True filesystem exhaustion, Android process death during native I/O, and storage-device write faults cannot be represented faithfully by an ordinary Dart unit test. Those remain required release-critical Android integration/failure-injection scenarios.

Do not replace those device tests with a fake exception and claim disk-full coverage.
