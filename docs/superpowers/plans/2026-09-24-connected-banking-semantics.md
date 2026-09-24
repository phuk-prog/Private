# Connected Banking Semantics v0.5 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (\`- [ ]\`) syntax for tracking.

**Goal:** Implement provider-neutral connected-banking semantics so pending/booked transactions, balance reconciliation, same-day ordering, consent lifecycle, disconnect behavior, retry handling, retention, and read-only banking status are financially safe and migration-safe without enabling live bank networking.

**Architecture:** Extend the encrypted SQLite schema to v3 with provenance and local operational banking tables. Keep canonical booked transactions in the existing one-off ledger, keep pending transactions separate, and add a provider-neutral lifecycle/retry service. Finance ordering uses trustworthy provider timestamps when available and sync-batch ordering otherwise; manual balance anchors retain their current date-only semantics.

**Tech Stack:** Flutter/Dart, sqlite3 / SQLite3 Multiple Ciphers, flutter_test, existing Money Calendar finance engine, GitHub Actions Android workflow.

**Spec:** \`docs/superpowers/specs/2026-09-24-connected-banking-semantics-design.md\`

## Global Constraints

- Encrypted local SQLite remains the authoritative working copy.
- Manual/offline finance features remain fully usable with no online account.
- Do not provision production Render/Supabase resources, connect a real Moneyhub tenant, add provider credentials, or enable live bank networking in this batch.
- Do not add Android INTERNET permission.
- Never store provider tokens/secrets, bank passwords/PINs, account numbers, sort codes, or raw provider payloads in SQLite, backups, logs, diagnostics, or fixtures.
- Only booked/posted bank transactions become canonical actuals.
- Pending transactions never suppress planned recurring items or create balance anchors.
- Only normalized booked-only balance types \`interim_booked\` and \`closing_booked\` may auto-correct.
- Manual balance-anchor behavior must not change.
- Liability reconciliation must not alter Calendar available cash.
- Default disconnect preserves imported local history and converts formerly connected accounts to manual.
- Destructive history deletion is explicit and scoped to the selected connection.
- Schema-v1 and schema-v2 Recovery Backups remain restorable.
- All financial-behavior changes get deterministic tests first.

## Review Focus

1. Same-day bank correction followed by a later booked transaction: later transaction must affect end-of-day balance rather than disappear behind the anchor. Task 3 pins this.
2. Pending→booked update with changed description/timestamps: exactly one canonical actual must exist and pending state must disappear. Task 2 pins this.
3. Unexpected balance-type casing/spelling: unknown types remain informational and never auto-correct. Task 3 pins this.
4. Disconnect with multiple accounts on one connection plus unrelated accounts: only the chosen connection changes. Task 4 pins this.
5. Restore v2 backup into schema v3: new operational state defaults safely and must not imply authenticated banking. Task 6 pins this.

---

## File Structure

**Modify**
- \`local_app/lib/app/app_metadata.dart\` — schema version.
- \`local_app/lib/models.dart\` — banking provenance and operational models.
- \`local_app/lib/database.dart\` — schema v3, migration, persistence, restore, disconnect transaction.
- \`local_app/lib/services/banking_foundation.dart\` — pending/booked ingest, matching, balance trust gate.
- \`local_app/lib/engine.dart\` — same-day bank-anchor ordering.
- \`local_app/lib/main.dart\` — lifecycle service import.
- \`local_app/lib/features/settings/settings_tab.dart\` — read-only banking status.
- \`local_app/lib/features/balance/balance_tab.dart\` — reconciliation detail.
- \`local_app/test/database_test.dart\`
- \`local_app/test/banking_foundation_test.dart\`
- \`local_app/test/engine_test.dart\`
- \`MONEY_CALENDAR_CONTEXT.md\`

**Create**
- \`local_app/lib/services/banking_lifecycle.dart\`
- \`local_app/test/banking_lifecycle_test.dart\`

---

### Task 1: Schema v3 and provenance models

**Files:**
- Modify: \`local_app/lib/app/app_metadata.dart\`
- Modify: \`local_app/lib/models.dart\`
- Modify: \`local_app/lib/database.dart\`
- Test: \`local_app/test/database_test.dart\`

**Interfaces:**
- Consumes: schema-v2 database and existing \`LocalDatabase.openAtPath()\`.
- Produces: schema v3, \`BankPendingTransaction\`, \`BankConnectionState\`, \`BankSyncBatch\`, timestamp/batch provenance on one-offs, anchors, entries and reconciliations.

- [ ] **Step 1: Write failing schema tests**

Add:

\`\`\`dart
test('fresh database creates schema 3 banking state safely', () {
  expect(store.schemaVersion, 3);
  final tables = store.db
      .select("SELECT name FROM sqlite_master WHERE type='table'")
      .map((r) => r['name'].toString())
      .toSet();
  expect(tables, containsAll(<String>{
    'bank_pending_transactions',
    'bank_connection_states',
    'bank_sync_batches',
  }));
  expect(store.bankConnectionStates(), isEmpty);
  expect(store.bankPendingTransactions(), isEmpty);
});

test('schema 2 migrates to schema 3 without losing finance data', () async {
  final path = store.path;
  store.addAnchor(BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 123400));
  store.close();

  final raw = sqlite3.open(path);
  raw.execute('PRAGMA user_version = 2');
  raw.dispose();

  store = await LocalDatabase.openAtPath(path);
  expect(store.schemaVersion, 3);
  expect(store.anchors().single.totalCents, 123400);
  expect(store.bankConnectionStates(), isEmpty);
});
\`\`\`

- [ ] **Step 2: Run RED**

\`\`\`bash
cd local_app
flutter test test/database_test.dart --plain-name "fresh database creates schema 3 banking state safely"
flutter test test/database_test.dart --plain-name "schema 2 migrates to schema 3 without losing finance data"
\`\`\`

Expected: FAIL because schema version is 2 and v3 tables/loaders do not exist.

- [ ] **Step 3: Extend models**

Extend \`OneOffTransaction\` with:

\`\`\`dart
final String providerStatus;
final DateTime? observedAt;
final DateTime? providerBookedAt;
final int? syncBatchId;
\`\`\`

Constructor defaults:

\`\`\`dart
this.providerStatus = 'booked',
this.observedAt,
this.providerBookedAt,
this.syncBatchId,
\`\`\`

Carry them through \`copyWith\`.

Extend \`BalanceAnchor\`:

\`\`\`dart
final DateTime? effectiveAt;
final int? sourceSyncBatchId;
\`\`\`

Extend \`BalanceReconciliationRecord\`:

\`\`\`dart
final DateTime? effectiveAt;
final DateTime? observedAt;
final int? syncBatchId;
final String? balanceType;
final String? providerKey;
\`\`\`

Add:

\`\`\`dart
class BankPendingTransaction {
  final int? id;
  final int accountId;
  final String externalReference;
  final DateTime date;
  final String name;
  final int amountCents;
  final String direction;
  final String category;
  final String iconKey;
  final DateTime observedAt;
  final DateTime? providerUpdatedAt;
  final int? syncBatchId;
  final String providerStatus;

  const BankPendingTransaction({
    this.id,
    required this.accountId,
    required this.externalReference,
    required this.date,
    required this.name,
    required this.amountCents,
    required this.direction,
    this.category = 'Other',
    this.iconKey = 'repeat',
    required this.observedAt,
    this.providerUpdatedAt,
    this.syncBatchId,
    this.providerStatus = 'pending',
  });
}

class BankConnectionState {
  final String connectionRef;
  final String providerKey;
  final String status;
  final DateTime? consentExpiresAt;
  final DateTime? lastSuccessfulSyncAt;
  final DateTime? nextRetryAt;
  final int failureCount;
  final String? lastErrorCode;
  final DateTime? disconnectedAt;

  const BankConnectionState({
    required this.connectionRef,
    required this.providerKey,
    this.status = 'active',
    this.consentExpiresAt,
    this.lastSuccessfulSyncAt,
    this.nextRetryAt,
    this.failureCount = 0,
    this.lastErrorCode,
    this.disconnectedAt,
  });
}

class BankSyncBatch {
  final int? id;
  final String providerKey;
  final String connectionRef;
  final DateTime startedAt;
  final DateTime? completedAt;
  final String status;
  final int retryCount;
  final DateTime? nextRetryAt;
  final String? errorCode;

  const BankSyncBatch({
    this.id,
    required this.providerKey,
    required this.connectionRef,
    required this.startedAt,
    this.completedAt,
    this.status = 'running',
    this.retryCount = 0,
    this.nextRetryAt,
    this.errorCode,
  });
}
\`\`\`

- [ ] **Step 4: Implement schema v3**

Set:

\`\`\`dart
const int currentDatabaseSchemaVersion = 3;
\`\`\`

Add columns to fresh schema:

\`\`\`sql
-- one_off_transactions
provider_status TEXT NOT NULL DEFAULT 'booked',
observed_at TEXT,
provider_booked_at TEXT,
sync_batch_id INTEGER

-- balance_anchors
effective_at TEXT,
source_sync_batch_id INTEGER

-- balance_account_entries
source_type TEXT NOT NULL DEFAULT 'manual',
source_sync_batch_id INTEGER

-- balance_reconciliations
effective_at TEXT,
observed_at TEXT,
sync_batch_id INTEGER,
balance_type TEXT,
provider_key TEXT
\`\`\`

Create:

\`\`\`sql
CREATE TABLE bank_sync_batches (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  provider_key TEXT NOT NULL,
  connection_ref TEXT NOT NULL,
  started_at TEXT NOT NULL,
  completed_at TEXT,
  status TEXT NOT NULL DEFAULT 'running',
  retry_count INTEGER NOT NULL DEFAULT 0,
  next_retry_at TEXT,
  error_code TEXT
);

CREATE TABLE bank_connection_states (
  connection_ref TEXT PRIMARY KEY,
  provider_key TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  consent_expires_at TEXT,
  last_successful_sync_at TEXT,
  next_retry_at TEXT,
  failure_count INTEGER NOT NULL DEFAULT 0,
  last_error_code TEXT,
  disconnected_at TEXT
);

CREATE TABLE bank_pending_transactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id INTEGER NOT NULL,
  external_reference TEXT NOT NULL,
  transaction_date TEXT NOT NULL,
  name TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  direction TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'Other',
  icon_key TEXT NOT NULL DEFAULT 'repeat',
  observed_at TEXT NOT NULL,
  provider_updated_at TEXT,
  sync_batch_id INTEGER,
  provider_status TEXT NOT NULL DEFAULT 'pending',
  UNIQUE(account_id, external_reference)
);

CREATE INDEX idx_bank_pending_account
  ON bank_pending_transactions(account_id, transaction_date);
CREATE INDEX idx_bank_sync_connection
  ON bank_sync_batches(connection_ref, started_at);
\`\`\`

Do not register \`sync_metadata\` triggers for these operational tables.

Create \`_migrateV2ToV3()\` with \`BEGIN IMMEDIATE\`, matching ALTER/CREATE statements, \`PRAGMA user_version = 3\`, commit/rollback, and register it in \`_migrateFrom\`.

- [ ] **Step 5: Add persistence APIs**

Implement:

\`\`\`dart
List<BankPendingTransaction> bankPendingTransactions({int? accountId});
void upsertBankPendingTransaction(BankPendingTransaction transaction);
void deleteBankPendingTransaction(int accountId, String externalReference);
int deleteStaleBankPendingTransactions(DateTime observedBefore);

List<BankConnectionState> bankConnectionStates();
BankConnectionState? bankConnectionState(String connectionRef);
void upsertBankConnectionState(BankConnectionState state);

int createBankSyncBatch(BankSyncBatch batch);
void completeBankSyncBatch(
  int id, {
  required String status,
  DateTime? completedAt,
  int? retryCount,
  DateTime? nextRetryAt,
  String? errorCode,
});
\`\`\`

Update one-off, anchor, entry and reconciliation loaders/writers to round-trip every new field.

- [ ] **Step 6: Run database suite GREEN**

\`\`\`bash
cd local_app
flutter test test/database_test.dart
\`\`\`

Expected: PASS.

- [ ] **Step 7: Commit**

\`\`\`bash
git add local_app/lib/app/app_metadata.dart local_app/lib/models.dart \
        local_app/lib/database.dart local_app/test/database_test.dart
git commit -m "Add schema v3 banking lifecycle state"
\`\`\`

---

### Task 2: Pending/booked ingest and stricter recurring matching

**Files:**
- Modify: \`local_app/lib/services/banking_foundation.dart\`
- Modify: \`local_app/lib/database.dart\`
- Test: \`local_app/test/banking_foundation_test.dart\`

**Interfaces:**
- Consumes: Task 1 pending table and provenance fields.
- Produces: \`BankTransactionIngestResult\`, \`ingestTransaction()\`, compatibility \`importPostedTransaction()\`, stricter auto-match.

- [ ] **Step 1: Write failing tests**

\`\`\`dart
test('pending transaction stays temporary and never suppresses recurring', () {
  final accountId = addConnectedCash();
  store.addRecurring(RecurringPayment(
    name: 'Netflix',
    amountCents: -1299,
    direction: 'out',
    frequency: 'monthly',
    dueDay: 24,
    startDate: DateTime(2026, 1, 1),
  ));

  final result = banking.ingestTransaction(BankTransactionInput(
    accountId: accountId,
    externalReference: 'provider-1',
    date: DateTime(2026, 9, 24),
    name: 'NETFLIX.COM',
    amountCents: 1299,
    direction: 'out',
    providerStatus: 'pending',
    observedAt: DateTime.utc(2026, 9, 24, 10),
    syncBatchId: 1,
  ));

  expect(result.status, 'pending');
  expect(store.oneOffs(), isEmpty);
  expect(store.bankPendingTransactions().single.externalReference, 'provider-1');
});

test('pending becoming booked creates exactly one canonical actual', () {
  final accountId = addConnectedCash();

  banking.ingestTransaction(BankTransactionInput(
    accountId: accountId,
    externalReference: 'provider-2',
    date: DateTime(2026, 9, 24),
    name: 'Coffee pending',
    amountCents: 450,
    direction: 'out',
    providerStatus: 'pending',
    observedAt: DateTime.utc(2026, 9, 24, 10),
    syncBatchId: 1,
  ));

  banking.ingestTransaction(BankTransactionInput(
    accountId: accountId,
    externalReference: 'provider-2',
    date: DateTime(2026, 9, 24),
    name: 'COFFEE SHOP',
    amountCents: 450,
    direction: 'out',
    providerStatus: 'booked',
    observedAt: DateTime.utc(2026, 9, 24, 12),
    providerBookedAt: DateTime.utc(2026, 9, 24, 11, 55),
    syncBatchId: 2,
  ));

  expect(store.bankPendingTransactions(), isEmpty);
  expect(store.oneOffs(), hasLength(1));
  expect(store.oneOffs().single.syncBatchId, 2);
});

test('exact amount and date with unrelated name requires review', () {
  final accountId = addConnectedCash();
  store.addRecurring(RecurringPayment(
    name: 'Netflix',
    amountCents: -1299,
    direction: 'out',
    frequency: 'monthly',
    dueDay: 24,
    startDate: DateTime(2026, 1, 1),
  ));

  final result = banking.importPostedTransaction(BankTransactionInput(
    accountId: accountId,
    externalReference: 'unrelated-1',
    date: DateTime(2026, 9, 24),
    name: 'RANDOM MERCHANT',
    amountCents: 1299,
    direction: 'out',
  ));

  expect(result.match.state, 'review');
});
\`\`\`

- [ ] **Step 2: Run RED**

\`\`\`bash
cd local_app
flutter test test/banking_foundation_test.dart --plain-name "pending transaction stays temporary and never suppresses recurring"
flutter test test/banking_foundation_test.dart --plain-name "pending becoming booked creates exactly one canonical actual"
flutter test test/banking_foundation_test.dart --plain-name "exact amount and date with unrelated name requires review"
\`\`\`

Expected: FAIL.

- [ ] **Step 3: Extend input/result**

Add to \`BankTransactionInput\`:

\`\`\`dart
final String providerStatus;
final DateTime? observedAt;
final DateTime? providerUpdatedAt;
final DateTime? providerBookedAt;
final int? syncBatchId;
\`\`\`

with defaults:

\`\`\`dart
this.providerStatus = 'booked',
this.observedAt,
this.providerUpdatedAt,
this.providerBookedAt,
this.syncBatchId,
\`\`\`

Add:

\`\`\`dart
class BankTransactionIngestResult {
  final String status;
  final int? transactionId;
  final bool duplicate;
  final BankMatchDecision match;

  const BankTransactionIngestResult({
    required this.status,
    this.transactionId,
    this.duplicate = false,
    this.match = BankMatchDecision.unmatched,
  });
}
\`\`\`

- [ ] **Step 4: Tighten matcher**

Replace the high-confidence decision with:

\`\`\`dart
if (amountDelta == 0 && dateDistance <= 1 && candidate.nameRelated) {
  high.add(candidate);
  continue;
}
if (amountDelta == 0 && dateDistance <= 1) {
  review.add(candidate);
  continue;
}
\`\`\`

Exactly one high candidate → \`matched\`. Multiple high candidates → \`review\`. Looser ±3 day / max(5%, £5) candidates remain review-only.

- [ ] **Step 5: Implement \`ingestTransaction\`**

Rules implemented exactly:
- empty external reference → \`FormatException\`;
- \`pending\` → upsert \`BankPendingTransaction\`, return no canonical id;
- \`rejected\` or \`removed\` → delete temporary pending row only;
- unknown status → \`FormatException\`;
- \`booked\` → delete matching pending row, check canonical idempotency, run matcher once, insert canonical bank \`OneOffTransaction\` with status/timestamps/batch;
- \`importPostedTransaction\` delegates to booked ingest and preserves its current public result type.

Core canonical insert:

\`\`\`dart
final id = store.addOneOff(OneOffTransaction(
  date: day(input.date),
  name: input.name.trim().isEmpty ? 'Bank transaction' : input.name.trim(),
  amountCents: signedPaymentAmount(input.amountCents.abs(), direction),
  direction: direction,
  category: input.category ?? (direction == 'in' ? 'Income' : 'Other'),
  iconKey: input.iconKey ?? (direction == 'in' ? 'salary' : 'repeat'),
  sourceType: 'bank',
  accountId: account.id,
  externalReference: ref,
  matchState: match.state,
  matchedRecurringPaymentId: match.recurringPaymentId,
  matchedScheduledDate: match.scheduledDate,
  providerStatus: 'booked',
  observedAt: observedAt,
  providerBookedAt: input.providerBookedAt,
  syncBatchId: input.syncBatchId,
));
\`\`\`

- [ ] **Step 6: Add stale-pending cleanup test**

\`\`\`dart
test('stale pending cleanup never removes booked history', () {
  final accountId = addConnectedCash();
  store.upsertBankPendingTransaction(BankPendingTransaction(
    accountId: accountId,
    externalReference: 'old-pending',
    date: DateTime(2026, 9, 1),
    name: 'Old pending',
    amountCents: -1000,
    direction: 'out',
    observedAt: DateTime.utc(2026, 9, 1),
  ));
  store.addOneOff(OneOffTransaction(
    date: DateTime(2026, 9, 1),
    name: 'Booked',
    amountCents: -2000,
    sourceType: 'bank',
    accountId: accountId,
    externalReference: 'booked-stays',
  ));

  store.deleteStaleBankPendingTransactions(DateTime.utc(2026, 9, 8));

  expect(store.bankPendingTransactions(), isEmpty);
  expect(store.oneOffs().single.externalReference, 'booked-stays');
});
\`\`\`

- [ ] **Step 7: Run GREEN**

\`\`\`bash
cd local_app
flutter test test/banking_foundation_test.dart
flutter test test/database_test.dart
\`\`\`

Expected: PASS.

- [ ] **Step 8: Commit**

\`\`\`bash
git add local_app/lib/services/banking_foundation.dart local_app/lib/database.dart \
        local_app/test/banking_foundation_test.dart local_app/test/database_test.dart
git commit -m "Add pending and booked bank transaction lifecycle"
\`\`\`

---

### Task 3: Trusted balance types and same-day ordering

**Files:**
- Modify: \`local_app/lib/models.dart\`
- Modify: \`local_app/lib/services/banking_foundation.dart\`
- Modify: \`local_app/lib/database.dart\`
- Modify: \`local_app/lib/engine.dart\`
- Test: \`local_app/test/banking_foundation_test.dart\`
- Test: \`local_app/test/engine_test.dart\`

**Interfaces:**
- Consumes: Task 1 provenance and Task 2 booked transaction timestamps/batches.
- Produces: \`BankBalanceSnapshotEntry\`, trusted booked-type gate, bank-anchor timestamp/batch ordering.

- [ ] **Step 1: Write failing balance trust tests**

\`\`\`dart
test('available balance is informational and cannot auto-correct', () {
  final accountId = addConnectedCash();
  final result = banking.reconcileCashSnapshot(
    date: DateTime(2026, 9, 24),
    calculatedAvailableCashCents: 100000,
    balances: [
      BankBalanceSnapshotEntry(
        entry: BalanceAccountEntry(
          accountId: accountId,
          date: DateTime(2026, 9, 24),
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 99000,
        ),
        balanceType: 'Available',
      ),
    ],
    syncBatchId: 3,
    observedAt: DateTime.utc(2026, 9, 24, 12),
  );

  expect(result.applied, false);
  expect(result.trustedBalanceType, false);
  expect(store.anchors(), isEmpty);
});

test('interim booked balance can auto-correct', () {
  final accountId = addConnectedCash();
  final result = banking.reconcileCashSnapshot(
    date: DateTime(2026, 9, 24),
    calculatedAvailableCashCents: 100000,
    balances: [
      BankBalanceSnapshotEntry(
        entry: BalanceAccountEntry(
          accountId: accountId,
          date: DateTime(2026, 9, 24),
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 99000,
        ),
        balanceType: 'InterimBooked',
      ),
    ],
    syncBatchId: 3,
    effectiveAt: DateTime.utc(2026, 9, 24, 11, 30),
    observedAt: DateTime.utc(2026, 9, 24, 12),
  );

  expect(result.applied, true);
  expect(result.trustedBalanceType, true);
  expect(store.anchors().single.sourceSyncBatchId, 3);
});
\`\`\`

- [ ] **Step 2: Write failing ordering tests**

\`\`\`dart
test('later sync-batch bank transaction applies after same-day bank anchor', () {
  final balance = balanceAtEndOfDay(
    target: DateTime(2026, 9, 24),
    anchors: [
      BalanceAnchor(
        date: DateTime(2026, 9, 24),
        totalCents: 100000,
        sourceType: 'bank',
        sourceSyncBatchId: 10,
      ),
    ],
    recurring: const [],
    oneOffs: [
      OneOffTransaction(
        date: DateTime(2026, 9, 24),
        name: 'Already reflected',
        amountCents: -1000,
        sourceType: 'bank',
        syncBatchId: 10,
      ),
      OneOffTransaction(
        date: DateTime(2026, 9, 24),
        name: 'Later booked',
        amountCents: -500,
        sourceType: 'bank',
        syncBatchId: 11,
      ),
    ],
    debts: const [],
    holidays: const {},
  );
  expect(balance, 99500);
});

test('manual same-day anchor keeps existing date-only behavior', () {
  final balance = balanceAtEndOfDay(
    target: DateTime(2026, 9, 24),
    anchors: [BalanceAnchor(date: DateTime(2026, 9, 24), totalCents: 100000)],
    recurring: const [],
    oneOffs: [
      OneOffTransaction(
        date: DateTime(2026, 9, 24),
        name: 'Same day',
        amountCents: -500,
      ),
    ],
    debts: const [],
    holidays: const {},
  );
  expect(balance, 100000);
});
\`\`\`

- [ ] **Step 3: Run RED**

\`\`\`bash
cd local_app
flutter test test/banking_foundation_test.dart --plain-name "available balance is informational and cannot auto-correct"
flutter test test/engine_test.dart --plain-name "later sync-batch bank transaction applies after same-day bank anchor"
\`\`\`

Expected: FAIL.

- [ ] **Step 4: Add trusted balance normalizer**

\`\`\`dart
String normalizedBankBalanceType(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'_+'), '_')
    .replaceAll(RegExp(r'^_|$'), '');

bool isTrustedBookedBalanceType(String value) {
  final t = normalizedBankBalanceType(value);
  return t == 'interim_booked' ||
      t == 'interimbooked' ||
      t == 'closing_booked' ||
      t == 'closingbooked';
}

class BankBalanceSnapshotEntry {
  final BalanceAccountEntry entry;
  final String balanceType;
  const BankBalanceSnapshotEntry({required this.entry, required this.balanceType});
  bool get isTrustedBooked => isTrustedBookedBalanceType(balanceType);
}
\`\`\`

The final regexp must be \`RegExp(r'^_|$')\` after serialization replacement, yielding \`RegExp(r'^_|$')\` in the plan file.

Extend reconciliation result with:

\`\`\`dart
final bool trustedBalanceType;
final String? balanceType;
\`\`\`

- [ ] **Step 5: Gate cash/liability reconciliation**

Change cash signature to:

\`\`\`dart
BankBalanceReconciliationResult reconcileCashSnapshot({
  required DateTime date,
  required int calculatedAvailableCashCents,
  required List<BankBalanceSnapshotEntry> balances,
  required int syncBatchId,
  DateTime? effectiveAt,
  DateTime? observedAt,
})
\`\`\`

Rules:
- non-empty complete snapshot required;
- if any cash entry is untrusted, record a non-applied reconciliation row and return \`applied:false\`;
- threshold logic runs only for trusted snapshots;
- applied bank balance check stores \`effectiveAt\`, \`sourceSyncBatchId\`, bank entry source provenance, normalized type, observed time and batch id;
- liability method takes \`balanceType\`, \`syncBatchId\`, optional timestamps and uses the same trust gate without touching cash anchors.

- [ ] **Step 6: Carry banking order metadata through MoneyEvent**

Extend \`MoneyEvent\`:

\`\`\`dart
final String sourceType;
final int? syncBatchId;
final DateTime? providerBookedAt;
\`\`\`

with defaults \`sourceType='manual'\`.

When mapping a one-off:

\`\`\`dart
MoneyEvent(
  day(tx.date),
  tx.name,
  tx.amountCents,
  'one_off',
  sourceId: tx.id,
  category: tx.category,
  iconKey: tx.iconKey,
  sourceType: tx.sourceType,
  syncBatchId: tx.syncBatchId,
  providerBookedAt: tx.providerBookedAt,
)
\`\`\`

Add:

\`\`\`dart
bool _eventIsAfterBankAnchor(MoneyEvent event, BalanceAnchor anchor) {
  if (!anchor.isBankCorrection ||
      event.kind != 'one_off' ||
      event.sourceType != 'bank' ||
      !sameDay(event.date, anchor.date)) {
    return false;
  }

  if (anchor.effectiveAt != null && event.providerBookedAt != null) {
    return event.providerBookedAt!.isAfter(anchor.effectiveAt!);
  }

  if (anchor.sourceSyncBatchId != null && event.syncBatchId != null) {
    return event.syncBatchId! > anchor.sourceSyncBatchId!;
  }

  return false;
}
\`\`\`

Update \`balanceAtEndOfDay\`, \`projectMonth\`, and \`projectForecast\` so bank-anchor days execute:
1. events not after anchor;
2. anchor reset;
3. same-day bank events after anchor.

Manual anchors retain existing behavior.

- [ ] **Step 7: Run GREEN**

\`\`\`bash
cd local_app
flutter test test/banking_foundation_test.dart
flutter test test/engine_test.dart
\`\`\`

Expected: PASS.

- [ ] **Step 8: Commit**

\`\`\`bash
git add local_app/lib/models.dart local_app/lib/services/banking_foundation.dart \
        local_app/lib/database.dart local_app/lib/engine.dart \
        local_app/test/banking_foundation_test.dart local_app/test/engine_test.dart
git commit -m "Make bank reconciliation booked-only and order-aware"
\`\`\`

---

### Task 4: Consent lifecycle, retry policy and disconnect

**Files:**
- Create: \`local_app/lib/services/banking_lifecycle.dart\`
- Modify: \`local_app/lib/database.dart\`
- Create: \`local_app/test/banking_lifecycle_test.dart\`

**Interfaces:**
- Consumes: Task 1 connection/sync/pending state.
- Produces: \`BankRetryPolicy.nextDelay()\`, \`BankingLifecycleService\`, transactional disconnect.

- [ ] **Step 1: Write failing lifecycle tests**

\`\`\`dart
test('consent expiring in seven days is marked expiring soon', () {
  final now = DateTime.utc(2026, 9, 24, 12);
  store.upsertBankConnectionState(BankConnectionState(
    connectionRef: 'conn-1',
    providerKey: 'moneyhub',
    consentExpiresAt: now.add(const Duration(days: 7)),
  ));
  lifecycle.refreshConsentState('conn-1', now: now);
  expect(store.bankConnectionState('conn-1')!.status, 'expiring_soon');
});

test('auth failure requires reauth and stops retries', () {
  final now = DateTime.utc(2026, 9, 24, 12);
  store.upsertBankConnectionState(const BankConnectionState(
    connectionRef: 'conn-1',
    providerKey: 'moneyhub',
  ));
  lifecycle.recordSyncFailure(
    'conn-1',
    failureClass: 'auth',
    sanitizedCode: 'consent_revoked',
    now: now,
  );
  final state = store.bankConnectionState('conn-1')!;
  expect(state.status, 'reauth_required');
  expect(state.nextRetryAt, isNull);
});

test('transient retry schedule is bounded', () {
  expect(BankRetryPolicy.nextDelay(1), const Duration(minutes: 1));
  expect(BankRetryPolicy.nextDelay(2), const Duration(minutes: 5));
  expect(BankRetryPolicy.nextDelay(3), const Duration(minutes: 15));
  expect(BankRetryPolicy.nextDelay(4), const Duration(hours: 1));
  expect(BankRetryPolicy.nextDelay(5), const Duration(hours: 6));
  expect(BankRetryPolicy.nextDelay(20), const Duration(hours: 6));
});
\`\`\`

- [ ] **Step 2: Run RED**

\`\`\`bash
cd local_app
flutter test test/banking_lifecycle_test.dart
\`\`\`

Expected: FAIL because service does not exist.

- [ ] **Step 3: Implement lifecycle service**

Create:

\`\`\`dart
import '../database.dart';
import '../models.dart';

class BankRetryPolicy {
  static Duration nextDelay(int failureCount) {
    if (failureCount <= 1) return const Duration(minutes: 1);
    if (failureCount == 2) return const Duration(minutes: 5);
    if (failureCount == 3) return const Duration(minutes: 15);
    if (failureCount == 4) return const Duration(hours: 1);
    return const Duration(hours: 6);
  }
}

class BankingLifecycleService {
  final LocalDatabase store;
  const BankingLifecycleService(this.store);

  void refreshConsentState(String connectionRef, {DateTime? now}) {
    final current = store.bankConnectionState(connectionRef);
    if (current == null || current.status == 'disconnected') return;
    final clock = (now ?? DateTime.now()).toUtc();
    final expiry = current.consentExpiresAt?.toUtc();

    var status = current.status;
    if (expiry != null && !expiry.isAfter(clock)) {
      status = 'expired';
    } else if (expiry != null &&
        !expiry.isAfter(clock.add(const Duration(days: 7)))) {
      status = 'expiring_soon';
    } else if (status == 'expired' || status == 'expiring_soon') {
      status = 'active';
    }

    store.upsertBankConnectionState(BankConnectionState(
      connectionRef: current.connectionRef,
      providerKey: current.providerKey,
      status: status,
      consentExpiresAt: current.consentExpiresAt,
      lastSuccessfulSyncAt: current.lastSuccessfulSyncAt,
      nextRetryAt: current.nextRetryAt,
      failureCount: current.failureCount,
      lastErrorCode: current.lastErrorCode,
      disconnectedAt: current.disconnectedAt,
    ));
  }

  void recordSyncFailure(
    String connectionRef, {
    required String failureClass,
    required String sanitizedCode,
    DateTime? now,
  }) {
    final current = store.bankConnectionState(connectionRef);
    if (current == null) throw ArgumentError('Unknown bank connection');
    final clock = (now ?? DateTime.now()).toUtc();
    final blocked = failureClass == 'auth' ||
        failureClass == 'consent' ||
        failureClass == 'configuration';
    final failures = current.failureCount + 1;

    store.upsertBankConnectionState(BankConnectionState(
      connectionRef: current.connectionRef,
      providerKey: current.providerKey,
      status: blocked ? 'reauth_required' : 'error',
      consentExpiresAt: current.consentExpiresAt,
      lastSuccessfulSyncAt: current.lastSuccessfulSyncAt,
      nextRetryAt: blocked ? null : clock.add(BankRetryPolicy.nextDelay(failures)),
      failureCount: failures,
      lastErrorCode: sanitizedCode,
      disconnectedAt: current.disconnectedAt,
    ));
  }

  void disconnect(String connectionRef, {bool deleteImportedHistory = false}) {
    store.disconnectBankConnection(
      connectionRef,
      deleteImportedHistory: deleteImportedHistory,
    );
  }
}
\`\`\`

- [ ] **Step 4: Write disconnect isolation tests**

\`\`\`dart
test('default disconnect preserves history and converts only selected account', () {
  final connectedId = store.insertBalanceAccount(const FinanceAccount(
    name: 'Connected',
    accountType: 'current',
    accountKind: 'cash',
    sourceType: 'connected',
    providerKey: 'moneyhub',
    providerAccountRef: 'acct-1',
    connectionRef: 'conn-1',
  ));
  final manualId = store.insertBalanceAccount(const FinanceAccount(
    name: 'Manual',
    accountType: 'savings',
    accountKind: 'cash',
  ));

  store.upsertBankConnectionState(const BankConnectionState(
    connectionRef: 'conn-1',
    providerKey: 'moneyhub',
  ));
  store.addOneOff(OneOffTransaction(
    date: DateTime(2026, 9, 20),
    name: 'Imported',
    amountCents: -1000,
    sourceType: 'bank',
    accountId: connectedId,
    externalReference: 'tx-1',
  ));

  lifecycle.disconnect('conn-1');

  final accounts = store.balanceAccounts(activeOnly: false);
  final connected = accounts.firstWhere((a) => a.id == connectedId);
  final manual = accounts.firstWhere((a) => a.id == manualId);

  expect(connected.sourceType, 'manual');
  expect(connected.providerKey, isNull);
  expect(connected.connectionRef, isNull);
  expect(manual.sourceType, 'manual');
  expect(store.oneOffs().single.externalReference, 'tx-1');
  expect(store.bankConnectionState('conn-1')!.status, 'disconnected');
});

test('destructive disconnect deletes only selected connection bank history', () {
  final accountA = store.insertBalanceAccount(const FinanceAccount(
    name: 'A',
    accountType: 'current',
    accountKind: 'cash',
    sourceType: 'connected',
    providerKey: 'moneyhub',
    providerAccountRef: 'acct-a',
    connectionRef: 'conn-a',
  ));
  final accountB = store.insertBalanceAccount(const FinanceAccount(
    name: 'B',
    accountType: 'current',
    accountKind: 'cash',
    sourceType: 'connected',
    providerKey: 'moneyhub',
    providerAccountRef: 'acct-b',
    connectionRef: 'conn-b',
  ));

  store.upsertBankConnectionState(const BankConnectionState(
    connectionRef: 'conn-a',
    providerKey: 'moneyhub',
  ));
  store.upsertBankConnectionState(const BankConnectionState(
    connectionRef: 'conn-b',
    providerKey: 'moneyhub',
  ));

  store.addOneOff(OneOffTransaction(
    date: DateTime(2026, 9, 1),
    name: 'A item',
    amountCents: -100,
    sourceType: 'bank',
    accountId: accountA,
    externalReference: 'a-1',
  ));
  store.addOneOff(OneOffTransaction(
    date: DateTime(2026, 9, 1),
    name: 'B item',
    amountCents: -200,
    sourceType: 'bank',
    accountId: accountB,
    externalReference: 'b-1',
  ));

  lifecycle.disconnect('conn-a', deleteImportedHistory: true);

  expect(store.oneOffs(), hasLength(1));
  expect(store.oneOffs().single.externalReference, 'b-1');
  expect(store.bankConnectionState('conn-a')!.status, 'disconnected');
  expect(store.bankConnectionState('conn-b')!.status, 'active');
});
\`\`\`

For the second test, implement the complete fixture rather than a comment:
two connected accounts with different connection refs, two bank one-offs, disconnect A, assert only B remains.

- [ ] **Step 5: Implement transactional disconnect**

In \`database.dart\`:
- begin \`IMMEDIATE\`;
- collect account ids and sync batch ids for the connection;
- clear provider metadata and set affected accounts to \`source_type='manual'\`;
- delete pending rows for affected accounts;
- if destructive, delete bank one-offs/reconciliations/bank-source entries for affected account ids and bank anchors/reconciliations tied to affected batch ids;
- delete operational sync batches;
- update connection state to \`disconnected\`, clear retry/error state, set timestamp;
- commit and invalidate financial snapshot;
- rollback on error.

Do not delete unrelated manual rows or other connection history.

- [ ] **Step 6: Run GREEN**

\`\`\`bash
cd local_app
flutter test test/banking_lifecycle_test.dart
flutter test test/database_test.dart
\`\`\`

Expected: PASS.

- [ ] **Step 7: Commit**

\`\`\`bash
git add local_app/lib/services/banking_lifecycle.dart local_app/lib/database.dart \
        local_app/test/banking_lifecycle_test.dart
git commit -m "Add bank consent retry and disconnect lifecycle"
\`\`\`

---

### Task 5: Read-only connected-banking UI

**Files:**
- Modify: \`local_app/lib/main.dart\`
- Modify: \`local_app/lib/services/banking_lifecycle.dart\`
- Modify: \`local_app/lib/features/settings/settings_tab.dart\`
- Modify: \`local_app/lib/features/balance/balance_tab.dart\`
- Test: \`local_app/test/banking_lifecycle_test.dart\`

**Interfaces:**
- Consumes: Task 4 connection state.
- Produces: safe status labels and conditional Settings surface.

- [ ] **Step 1: Write label test**

\`\`\`dart
test('bank connection status copy never implies access after disconnect', () {
  expect(bankConnectionStatusLabel('active'), 'Connected');
  expect(bankConnectionStatusLabel('expiring_soon'), 'Renewal needed soon');
  expect(bankConnectionStatusLabel('reauth_required'), 'Reconnect required');
  expect(bankConnectionStatusLabel('expired'), 'Consent expired');
  expect(bankConnectionStatusLabel('disconnected'), 'Disconnected');
});
\`\`\`

- [ ] **Step 2: Run RED**

\`\`\`bash
cd local_app
flutter test test/banking_lifecycle_test.dart --plain-name "bank connection status copy never implies access after disconnect"
\`\`\`

Expected: FAIL.

- [ ] **Step 3: Add status helper**

\`\`\`dart
String bankConnectionStatusLabel(String status) {
  switch (status) {
    case 'active':
      return 'Connected';
    case 'expiring_soon':
      return 'Renewal needed soon';
    case 'reauth_required':
      return 'Reconnect required';
    case 'expired':
      return 'Consent expired';
    case 'disconnected':
      return 'Disconnected';
    case 'error':
      return 'Sync unavailable';
    default:
      return 'Status unavailable';
  }
}
\`\`\`

Import \`services/banking_lifecycle.dart\` in \`main.dart\`.

- [ ] **Step 4: Add conditional Connected banking settings section**

Only render the settings button when \`widget.store.bankConnectionStates().isNotEmpty\`.

The dialog shows:
- provider key/display name;
- status label;
- last successful sync;
- consent expiry;
- explanation that booked transactions are canonical, pending are temporary, and only booked-only balances can auto-correct;
- a passive reconnect-required message when applicable.

Do not add a connect/reconnect button until live provider transport exists.

- [ ] **Step 5: Show reconciliation provenance in balance history**

For bank corrections, show:
- normalized balance type when available;
- effective timestamp when available;
- existing correction amount.

Never expose opaque provider ids, connection refs, or sanitized backend error codes in the normal finance UI.

- [ ] **Step 6: Run lifecycle tests and analysis**

\`\`\`bash
cd local_app
flutter test test/banking_lifecycle_test.dart
flutter analyze
\`\`\`

Expected: PASS/no analysis errors.

- [ ] **Step 7: Commit**

\`\`\`bash
git add local_app/lib/main.dart local_app/lib/services/banking_lifecycle.dart \
        local_app/lib/features/settings/settings_tab.dart \
        local_app/lib/features/balance/balance_tab.dart \
        local_app/test/banking_lifecycle_test.dart
git commit -m "Show safe connected banking status"
\`\`\`

---

### Task 6: Backup/restore minimisation and old-schema compatibility

**Files:**
- Modify: \`local_app/lib/database.dart\`
- Test: \`local_app/test/database_test.dart\`

**Interfaces:**
- Consumes: schema v3.
- Produces: schema-v1/v2 restore compatibility and no restored authenticated session.

- [ ] **Step 1: Write failing schema-v2 restore test**

\`\`\`dart
test('schema 2 backup restores into schema 3 without authenticated bank state', () async {
  final sourcePath =
      '${dir.path}${Platform.pathSeparator}schema2.sqlite';
  final source = await LocalDatabase.openAtPath(sourcePath);
  source.addAnchor(BalanceAnchor(
    date: DateTime(2026, 9, 1),
    totalCents: 123400,
  ));
  source.close();

  final raw = sqlite3.open(sourcePath);
  raw.execute('DROP TABLE IF EXISTS bank_pending_transactions');
  raw.execute('DROP TABLE IF EXISTS bank_connection_states');
  raw.execute('DROP TABLE IF EXISTS bank_sync_batches');
  raw.execute('PRAGMA user_version = 2');
  raw.dispose();

  store.restoreFromBackup(sourcePath);

  expect(store.anchors().single.totalCents, 123400);
  expect(store.bankPendingTransactions(), isEmpty);
  expect(store.bankConnectionStates(), isEmpty);
});
\`\`\`

- [ ] **Step 2: Run RED**

\`\`\`bash
cd local_app
flutter test test/database_test.dart --plain-name "schema 2 backup restores into schema 3 without authenticated bank state"
\`\`\`

Expected: FAIL until restore behavior is updated for v3.

- [ ] **Step 3: Implement restore rules**

- Accept versions 1 through current schema.
- Clear \`bank_pending_transactions\` and \`bank_sync_batches\` before copy.
- Never copy pending/sync batches from portable restore.
- If \`bank_connection_states\` exists in source, copy common columns, then normalize every non-disconnected restored row to \`reauth_required\`; clear retry/error state.
- Continue common-column copy for finance tables so v1/v2 backups receive safe v3 defaults.

Normalize with:

\`\`\`dart
db.execute(
  "UPDATE bank_connection_states "
  "SET status=CASE WHEN status='disconnected' THEN 'disconnected' ELSE 'reauth_required' END,"
  "next_retry_at=NULL,failure_count=0,last_error_code=NULL"
);
\`\`\`

- [ ] **Step 4: Add schema credential-minimisation test**

\`\`\`dart
test('bank operational schema contains no credential columns', () {
  final rows = store.db.select(
    "SELECT sql FROM sqlite_master WHERE type='table' AND name IN "
    "('bank_connection_states','bank_sync_batches','bank_pending_transactions')",
  );
  final ddl = rows.map((r) => r['sql'].toString().toLowerCase()).join('\n');

  expect(ddl, isNot(contains('access_token')));
  expect(ddl, isNot(contains('refresh_token')));
  expect(ddl, isNot(contains('client_secret')));
  expect(ddl, isNot(contains('password')));
  expect(ddl, isNot(contains('sort_code')));
  expect(ddl, isNot(contains('account_number')));
});
\`\`\`

- [ ] **Step 5: Run database suite GREEN**

\`\`\`bash
cd local_app
flutter test test/database_test.dart
\`\`\`

Expected: PASS.

- [ ] **Step 6: Commit**

\`\`\`bash
git add local_app/lib/database.dart local_app/test/database_test.dart
git commit -m "Keep banking restore state credential free"
\`\`\`

---

### Task 7: Context, full regression, security guard and CI

**Files:**
- Modify: \`MONEY_CALENDAR_CONTEXT.md\`
- Inspect: \`local_app/android/app/src/main/AndroidManifest.xml\`
- Inspect: \`.github/workflows/local-only-build.yml\`
- Test: all \`local_app/test/**\`

**Interfaces:**
- Consumes: Tasks 1–6.
- Produces: canonical project handoff and fully verified branch.

- [ ] **Step 1: Update canonical context**

Append:

\`\`\`markdown
## Approved connected-banking semantics batch (24 Sep 2026)
- Local database schema is v3.
- Pending bank transactions are temporary and never become canonical actuals until booked.
- Booked actuals are provider-reference idempotent; only exact/date/name unique matches auto-suppress a recurring plan.
- Automatic bank reconciliation accepts only verified booked-only balance types.
- Bank-origin anchors store timestamp/sync-batch provenance so later same-day booked transactions are not discarded.
- Manual balance anchors retain existing date-only behavior.
- Connection lifecycle tracks consent expiry, re-auth requirement, retry state and sanitized error codes without credentials.
- Default disconnect converts connected accounts to manual and preserves imported history; destructive history deletion is separate and explicit.
- Operational banking tables store no tokens, secrets, account numbers, sort codes or raw provider payloads.
- Recovery restore never restores an authenticated bank session.
- Live Moneyhub networking, Supabase online identity and Render backend provisioning remain deferred; Android still requests no INTERNET permission.
\`\`\`

- [ ] **Step 2: Run full tests**

\`\`\`bash
cd local_app
flutter test
\`\`\`

Expected: all tests pass.

- [ ] **Step 3: Run static analysis**

\`\`\`bash
cd local_app
flutter analyze
\`\`\`

Expected: no errors.

- [ ] **Step 4: Verify Android network guard**

\`\`\`bash
grep -R "android.permission.INTERNET" -n android/app/src/main/AndroidManifest.xml
grep -R -E "ACCESS_NETWORK_STATE|ACCESS_WIFI_STATE" -n android/app/src/main/AndroidManifest.xml
\`\`\`

Expected: no matches.

- [ ] **Step 5: Search for credential leakage**

\`\`\`bash
grep -R -n -E "access_token|refresh_token|client_secret|sort_code|account_number" lib test android || true
\`\`\`

Expected: no production credential-storage fields. Test/document occurrences may only be negative security assertions.

- [ ] **Step 6: Build APK when local toolchain is available**

\`\`\`bash
cd local_app
flutter build apk --release
\`\`\`

Expected: build succeeds. If local Flutter/Android tooling is unavailable, do not claim local build success; GitHub Actions is authoritative.

- [ ] **Step 7: Commit context**

\`\`\`bash
git add MONEY_CALENDAR_CONTEXT.md
git commit -m "Document connected banking semantics batch"
\`\`\`

- [ ] **Step 8: Re-check remote branch head before upload**

Confirm:
- PR #6 still targets \`main\`;
- remote head is the expected parent;
- no unrelated newer commit appeared;
- update is fast-forward only; never force-push.

- [ ] **Step 9: Upload and wait for GitHub Actions**

Required green evidence before reporting completion:
- static analysis success;
- unit/widget tests success;
- Android APK release build success;
- signing cleanup success;
- artifact upload success.

Do not report completion while CI is still running.

- [ ] **Step 10: Whole-branch review**

Review the implementation against this plan, the approved spec, and all five Review Focus cases.

Any Critical/Important finding gets:
1. a failing regression test;
2. one fix pass;
3. full suite;
4. new CI run if branch changed.

- [ ] **Step 11: Final review-fix commit only if needed**

\`\`\`bash
git add <reviewed-fix-files>
git commit -m "Fix connected banking review findings"
\`\`\`

Then repeat full verification and wait for the new CI conclusion.
