# Database Relational Integrity Policy

Money Calendar distinguishes **live relational references** from **historical provenance**.

## Enforced live references

Schema 9 adds migration-safe SQLite guard triggers for these references:

- `balance_accounts.linked_debt_id -> debts.id`
- `one_off_transactions.account_id -> balance_accounts.id`
- `balance_anchors.source_account_id -> balance_accounts.id`
- `balance_account_entries.account_id -> balance_accounts.id`
- `balance_reconciliations.account_id -> balance_accounts.id`
- `bank_pending_transactions.account_id -> balance_accounts.id`

Insert/update operations fail if the referenced live row does not exist. Deleting a balance account or debt also fails while a protected live reference still exists.

Supporting indexes are kept on the guarded reference paths so integrity checks and guarded deletes do not become expensive as history grows.

The same semantic checks are included in:
- database migration to schema 9,
- live database integrity reporting,
- newly created backup verification,
- restore validation before commit.

## Existing SQLite foreign keys

Debt child tables continue to use declared SQLite foreign keys with `ON DELETE CASCADE`:
- `debt_repayments.debt_id`
- `debt_payment_changes.debt_id`
- `debt_balance_anchors.debt_id`

`PRAGMA foreign_keys=ON` remains required.

## Intentionally historical references

Some identifiers are provenance rather than live ownership and must survive deletion/editing of the original rule or operational batch. They are therefore **not** converted into strict live foreign keys:

- `payment_occurrences.recurring_payment_id`
- `one_off_transactions.matched_recurring_payment_id`
- bank/sync batch provenance identifiers that may outlive ephemeral operational rows

Do not add strict foreign keys to these fields without first changing the product semantics and migration behavior; doing so could erase valid historical matching/frozen-occurrence provenance.

## Destructive workflows

Restore temporarily removes the semantic guard triggers, copies/stages data, runs the complete semantic reference validation, and only commits if the resulting current-schema database is valid. Guards are recreated whether restore succeeds or rolls back.

Financial reset deletes dependent account history before parent accounts/debts so guard checks cannot be bypassed by leaving an orphaned intermediate state.
