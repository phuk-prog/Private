# Database Migration Validation

Every supported Money Calendar schema migration is now gated by validation on both sides of the migration.

## Before migration

Before creating the verified rollback snapshot or executing migration SQL, Money Calendar verifies:

- SQLite integrity check returns exactly `ok`,
- declared foreign-key checks are clean,
- `PRAGMA user_version` matches the schema version being migrated,
- the single settings row exists,
- all tables/columns required for that supported historical schema version are present,
- schema-9-and-later semantic account/debt references are valid.

If this gate fails, migration does not start and the source database is left untouched.

## Rollback snapshot

Only a source database that passes the pre-migration gate is copied through SQLite's backup API into the rollback snapshot. The snapshot is independently reopened and verified before migration begins.

## After migration

After the complete migration chain reaches the current schema, but before startup accepts the database, Money Calendar repeats integrity, schema/required-column and semantic reference validation against the current schema.

If this post-migration gate fails, normal migration error handling closes the failed live connection and restores the independently verified pre-migration snapshot.

## Rule

Do not add a migration that bypasses these gates. New stored-data invariants must be added to the current-schema semantic validation and, where applicable, to version-specific historical validation.

Migration fixture tests must include malformed-source and rollback/failure cases as the supported schema history grows.
