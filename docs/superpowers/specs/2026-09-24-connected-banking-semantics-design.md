# Money Calendar — Connected Banking Semantics v0.5 Design

Date: 2026-09-24
Status: reviewed decisions consolidated for implementation
Branch: `money-calendar-v0.5-security-foundation`

## Purpose

Extend the existing local-first connected-banking foundation so bank data can be imported and reconciled without double-counting, false same-day corrections, ambiguous balance semantics, silent consent expiry, or destructive disconnect behavior.

The encrypted local SQLite database remains the authoritative working copy. Manual/offline finance features remain fully usable with no online account. This batch adds local/provider-neutral semantics and UI state only. It does not provision production Render/Supabase resources, connect a real Moneyhub tenant, add real provider credentials, or enable live bank networking.

## Approved architecture constraints

- Online identity is optional and required only for online services.
- Supabase Auth is the preferred online identity/passkey provider.
- Render + Render Postgres is the initial production backend target.
- Moneyhub is the first read-only Open Banking provider, behind a provider-neutral adapter.
- Provider access/refresh tokens are server-side only and are application-encrypted before database storage with AES-256-GCM, key versioning, and a KMS-ready abstraction.
- The app never stores bank passwords/PINs or provider secrets.
- Disconnecting a bank revokes access and removes credentials, but preserves already-imported local history unless the user explicitly chooses destructive history deletion.
- Pending transactions are temporary/non-canonical; only booked/posted transactions become canonical actuals.
- Automatic balance correction may use only verified booked-only balance types. Ambiguous/available/expected balances may be displayed but must not change the canonical ledger.
- Cash and liability reconciliation remain separate.

## Scope of this implementation batch

### 1. Schema v3

Bump the local database schema from 2 to 3 with a transactional v2→v3 migration and existing pre-migration rollback protection.

Add provider-neutral ordering/lifecycle metadata:

#### one_off_transactions
Add:
- `provider_status TEXT NOT NULL DEFAULT 'booked'`
- `observed_at TEXT`
- `provider_booked_at TEXT`
- `sync_batch_id INTEGER`

Booked bank transactions remain the only bank transactions in this canonical table.

#### balance_anchors
Add:
- `effective_at TEXT`
- `source_sync_batch_id INTEGER`

Manual anchors keep both fields null and retain existing date semantics.

#### balance_reconciliations
Add:
- `effective_at TEXT`
- `observed_at TEXT`
- `sync_batch_id INTEGER`
- `balance_type TEXT`
- `provider_key TEXT`

#### bank_sync_batches
New local operational table:
- integer primary key
- provider key
- opaque connection reference
- started/completed timestamps
- status: running/succeeded/failed
- retry count
- next retry timestamp
- sanitized error code only

This table must never store raw provider payloads or credentials.

#### bank_connection_states
New local provider-neutral connection state:
- opaque connection reference primary key
- provider key
- status: active/expiring_soon/reauth_required/expired/disconnected/error
- consent expiry timestamp
- last successful sync timestamp
- next retry timestamp
- failure count
- sanitized last error code
- disconnected timestamp

No credentials or tokens are stored here.

#### bank_pending_transactions
New temporary table:
- account id
- provider transaction reference
- transaction date
- signed amount
- direction
- name/category/icon
- observed timestamp
- provider-updated timestamp when available
- sync batch id
- provider status
- unique(account id, provider reference)

Pending rows do not create `MoneyEvent` canonical movements, do not suppress recurring plans, and do not create balance anchors.

### 2. Pending → booked lifecycle

Add a provider-neutral transaction ingest path.

Rules:
- `pending`: upsert into `bank_pending_transactions`; no canonical one-off is created.
- `booked`: remove any matching pending row, then idempotently insert/update the canonical bank one-off.
- `rejected`/removed pending item: remove temporary pending state; never create a canonical actual.
- A provider reference may transition pending→booked without creating a duplicate actual.
- Existing `importPostedTransaction` remains as a compatibility wrapper for booked inputs.

Stale pending rows may be pruned after seven days when they have not been observed in a later completed sync. This is cleanup only; it must not alter booked history.

### 3. Stricter recurring matching

Auto-match must be conservative.

A bank actual may auto-match a recurring occurrence only when:
- direction matches,
- amount is exactly equal,
- scheduled date is within ±1 day,
- transaction/recurring names are related by the existing normalization rule,
- and exactly one candidate satisfies all high-confidence conditions.

If exact amount/date matches but name relation is absent, or more than one high-confidence candidate exists, result is `review`, never automatic `matched`.

Looser candidates remain review-only:
- date within ±3 days, and
- amount difference within max(5%, £5).

Only `matched` canonical booked transactions suppress their corresponding planned recurring occurrence.

### 4. Trusted balance types

Define one central allowlist of booked-only balance types. Initial normalized trusted types:
- `interim_booked`
- `closing_booked`

All other/unknown types are informational only.

Reconciliation service behavior:
- reject automatic correction when any connected cash balance in the supplied snapshot is untrusted/ambiguous;
- still return/report the observed balance and type for UI/history;
- only trusted booked-only snapshots may produce automatic correction anchors;
- liability reconciliation uses the same trusted-type gate but updates liability/debt state, not Calendar cash.

### 5. Timestamp/sync-aware same-day reconciliation

Manual balance anchors remain date-based exactly as today.

Bank-origin anchors gain:
- `effective_at` when the provider supplies a trustworthy timestamp;
- `source_sync_batch_id` for deterministic ordering.

The sync batch is the fallback ordering boundary when provider balance time precision is insufficient.

Finance-engine rule for a bank anchor on date D:
- unmatched/unrecorded date-only recurring and debt-payment plans on D remain due after the bank snapshot, because they have no trustworthy intra-day timestamp proving that the reported balance already includes them;
- matched recurring plans are suppressed by their canonical booked bank transaction, and recorded debt payments remain historical actuals rather than being projected again;
- bank booked transactions imported in the same or an earlier sync batch are treated as already reflected in the reported balance;
- bank booked transactions on D from a later completed sync batch are applied after the anchor and therefore affect end-of-day balance;
- manual balance anchors keep the existing date-reset semantics.

Automatic whole-cash correction additionally requires a complete snapshot of every active cash account. Every active cash account must be connected and represented exactly once in the same trusted snapshot; otherwise automatic correction fails closed.

No timestamp behavior changes for manual anchors.

### 6. Consent/re-auth lifecycle

Add pure provider-neutral lifecycle helpers and local status persistence.

Rules:
- active connection with consent expiry within seven days → `expiring_soon`;
- expired consent or provider auth/consent error → `reauth_required`/expired and automatic retry stops;
- reconnect success returns state to active;
- disconnect sets state to disconnected and clears provider metadata from active accounts while preserving historical bank transaction provenance.

Settings gains a `Connected banking` section only when connection state exists. It shows:
- provider display name/key,
- connection status,
- last successful sync,
- consent expiry/renewal warning,
- whether action is required.

Because live bank linking is not enabled in this batch, no dead reconnect button is added. Re-auth action wiring is deferred until the live provider/backend transport exists.

### 7. Disconnect behavior

Implement a transactional local disconnect operation.

Default disconnect:
- mark connection disconnected;
- clear provider/connection metadata from currently connected accounts and convert them to manual accounts;
- delete temporary pending rows and local sync operational state for that connection;
- preserve canonical imported transactions, reconciliation history, balance anchors, and historical account entries.

Explicit destructive option:
- delete imported bank transactions/reconciliation history for affected account(s);
- delete associated temporary banking state;
- preserve unrelated manual data.

No destructive history deletion occurs implicitly.

### 8. Retry and failure policy

Add a deterministic retry policy helper for future transport use.

Retryable:
- transient network failures,
- provider 5xx,
- rate limiting/429.

Backoff sequence:
- 1 minute
- 5 minutes
- 15 minutes
- 1 hour
- 6 hours maximum thereafter

Non-retryable until user action:
- authentication/consent revoked,
- consent expired,
- invalid client/provider configuration.

Operational failures store only sanitized error codes/classes, never raw provider responses, tokens, account numbers, transaction descriptions, or user financial values.

Manual refresh may request an immediate attempt once live networking exists, but must still obey provider rate limits.

### 9. Retention/minimisation

Local database:
- canonical booked transactions/history are retained until the user edits/deletes them;
- pending rows are temporary;
- raw provider payloads are never persisted;
- provider credentials/tokens never enter SQLite or backups;
- connection state stores opaque identifiers and lifecycle metadata only.

Future backend:
- no durable raw transaction cache unless proven necessary;
- encrypted provider tokens are retained only while a connection is active;
- disconnect revokes provider access and deletes token ciphertext;
- audit/logging is metadata-only and redacted.

Portable restore behavior:
- provider credentials remain absent;
- any restored connected-account configuration must not imply an authenticated live session;
- restored connection lifecycle state is treated as requiring re-authentication once live networking is introduced.

### 10. UI

Settings:
- retain the existing app-wide bank correction threshold;
- add Connected banking status only when there is connection-state data;
- explain pending vs booked behavior and consent state without exposing provider internals.

Balance history/details:
- show bank correction balance type when available;
- show observed/effective timestamp when useful;
- preserve existing correction amount and cash/liability separation.

No new network permission is added in this batch.

## Tests / acceptance criteria

### Migration/data safety
- fresh database is schema v3;
- v2→v3 migration preserves all existing v2 finance data;
- migration failure still restores the pre-migration rollback copy;
- schema-v1 and schema-v2 Recovery Backups remain restorable through common-column import;
- new optional columns default safely.

### Pending/booked
- pending import creates no canonical one-off and no Calendar movement;
- pending→booked transition creates exactly one actual and removes pending state;
- duplicate booked provider reference remains idempotent;
- rejected/disappeared pending transaction never becomes an actual.

### Matching
- exact amount/date/name unique candidate auto-matches;
- exact amount/date with unrelated name is review;
- multiple high-confidence candidates are review;
- looser tolerated candidate is review;
- only matched booked actual suppresses recurring.

### Reconciliation
- untrusted/unknown/available balance type never creates an automatic anchor;
- trusted booked-only balance above threshold does;
- below-threshold trusted balance does not;
- liability trusted correction does not alter Calendar cash.

### Same-day ordering
- bank anchor from sync batch N suppresses same-day booked movements from ≤N;
- same-day bank booked movement from batch N+1 is applied after the anchor;
- manual anchor behavior remains unchanged.

### Consent/disconnect/retry
- seven-day consent warning boundary is deterministic;
- auth/consent failure stops retries and marks reauth required;
- transient errors use bounded exponential backoff;
- default disconnect preserves imported history and converts active account to manual;
- destructive disconnect deletes only affected bank-imported history.

### Security/privacy
- no raw provider payload field is added;
- no token/secret field is added to SQLite;
- audit/error data remains sanitized;
- Android manifest still has no INTERNET permission after this batch.

### Regression
- existing finance-engine, backup, migration, layout/widget and security tests continue to pass;
- Android static analysis/tests/release build remain green in GitHub Actions.

## Risks and mitigations

- **Financial double counting / omission:** covered by strict pending/booked separation, idempotency, high-confidence matching, and same-day sync-batch tests.
- **Migration/data loss:** schema v3 migration remains transactional and uses the existing pre-migration rollback copy.
- **Ambiguous bank balance semantics:** only explicit booked-only types may auto-correct.
- **Consent drift:** lifecycle state is explicit; auth failures stop retry loops.
- **Privacy leakage:** no raw provider payloads/tokens; sanitized operational metadata only.
- **Provider lock-in:** all app-side models use provider-neutral status/type fields and opaque references.

## Rollback

If schema-v3 migration fails during startup, the existing pre-migration database copy is restored.

If this feature batch later proves unsuitable, code can revert to schema-v2 behavior while preserving schema-v3 files for forward compatibility; destructive downgrade is not supported. A release rollback must use an app build that understands schema v3 rather than forcing the database back to schema v2.

No production backend/provider resource is created by this batch, so there is no external service rollback requirement yet.

## Non-goals

- Live Moneyhub OAuth/consent flow
- Supabase account creation/passkey UI
- Render service/database provisioning
- Android INTERNET permission
- background network jobs
- payment initiation
- cloud sync transport
- provider secrets/tokens on device
