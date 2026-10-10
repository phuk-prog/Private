import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';

void main() {
  late Directory dir;
  late LocalDatabase store;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('money_calendar_test_');
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}test.sqlite',
    );
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('reset financial data clears all banking operational state', () {
    final accountId = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'moneyhub',
        providerAccountRef: 'acct-reset',
        connectionRef: 'conn-reset',
      ),
    );
    store.upsertBankConnectionState(
      const BankConnectionState(
        connectionRef: 'conn-reset',
        providerKey: 'moneyhub',
        status: 'active',
      ),
    );
    final batchId = store.createBankSyncBatch(
      BankSyncBatch(
        providerKey: 'moneyhub',
        connectionRef: 'conn-reset',
        startedAt: DateTime.utc(2026, 9, 25, 8),
      ),
    );
    store.upsertBankPendingTransaction(
      BankPendingTransaction(
        accountId: accountId,
        externalReference: 'pending-reset',
        date: DateTime(2026, 9, 25),
        name: 'Pending reset',
        amountCents: -100,
        direction: 'out',
        observedAt: DateTime.utc(2026, 9, 25, 8),
        syncBatchId: batchId,
      ),
    );

    store.clearFinancialData();

    expect(store.balanceAccounts(activeOnly: false), isEmpty);
    expect(store.bankConnectionStates(), isEmpty);
    expect(store.bankPendingTransactions(), isEmpty);
    expect(
      store.db
          .select('SELECT COUNT(*) AS n FROM bank_sync_batches')
          .single['n'],
      0,
    );
  });

  test('bank transaction and reconciliation provenance round-trip', () {
    final observed = DateTime.utc(2026, 9, 24, 12, 30);
    final booked = DateTime.utc(2026, 9, 24, 12, 5);
    final effective = DateTime.utc(2026, 9, 24, 12, 0);

    store.addOneOff(
      OneOffTransaction(
        date: DateTime(2026, 9, 24),
        name: 'Bank item',
        amountCents: -1234,
        sourceType: 'bank',
        externalReference: 'bank-1',
        providerStatus: 'booked',
        observedAt: observed,
        providerBookedAt: booked,
        syncBatchId: 7,
      ),
    );
    final tx = store.oneOffs().single;
    expect(tx.providerStatus, 'booked');
    expect(tx.observedAt, observed);
    expect(tx.providerBookedAt, booked);
    expect(tx.syncBatchId, 7);

    store.recordBalanceReconciliation(
      BalanceReconciliationRecord(
        date: DateTime(2026, 9, 24),
        accountKind: 'cash',
        calculatedCents: 100000,
        reportedCents: 99000,
        correctionCents: -1000,
        effectiveAt: effective,
        observedAt: observed,
        syncBatchId: 7,
        balanceType: 'interim_booked',
        providerKey: 'test-provider',
      ),
    );
    final reconciliation = store.balanceReconciliations().single;
    expect(reconciliation.effectiveAt, effective);
    expect(reconciliation.observedAt, observed);
    expect(reconciliation.syncBatchId, 7);
    expect(reconciliation.balanceType, 'interim_booked');
    expect(reconciliation.providerKey, 'test-provider');
  });

  test(
    'bank balance check provenance round-trips on anchor and account entry',
    () {
      final accountId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'test-provider',
          providerAccountRef: 'acct-1',
          connectionRef: 'conn-1',
        ),
      );
      final date = DateTime(2026, 9, 24);
      final effective = DateTime.utc(2026, 9, 24, 9, 30);

      store.saveBalanceCheck(
        date,
        [
          BalanceAccountEntry(
            accountId: accountId,
            date: date,
            accountType: 'current',
            accountName: 'Current',
            accountKind: 'cash',
            amountCents: 85000,
            sourceType: 'bank',
            sourceSyncBatchId: 9,
          ),
        ],
        sourceType: 'bank',
        sourceSyncBatchId: 9,
        effectiveAt: effective,
      );

      final anchor = store.anchors().single;
      expect(anchor.effectiveAt, effective);
      expect(anchor.sourceSyncBatchId, 9);
      final entry = store.accountEntriesForDate(date).single;
      expect(entry.sourceType, 'bank');
      expect(entry.sourceSyncBatchId, 9);
    },
  );

  test('bank operational state persists without credentials', () {
    final accountId = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'test-provider',
        providerAccountRef: 'acct-1',
        connectionRef: 'conn-1',
      ),
    );
    final observed = DateTime.utc(2026, 9, 24, 10);

    store.upsertBankPendingTransaction(
      BankPendingTransaction(
        accountId: accountId,
        externalReference: 'pending-1',
        date: DateTime(2026, 9, 24),
        name: 'Pending card',
        amountCents: -2500,
        direction: 'out',
        observedAt: observed,
        syncBatchId: 1,
      ),
    );
    final pending = store.bankPendingTransactions(accountId: accountId).single;
    expect(pending.externalReference, 'pending-1');
    expect(pending.observedAt, observed);
    expect(pending.syncBatchId, 1);

    store.upsertBankConnectionState(
      BankConnectionState(
        connectionRef: 'conn-1',
        providerKey: 'test-provider',
        status: 'active',
        consentExpiresAt: DateTime.utc(2026, 12, 1),
        lastSuccessfulSyncAt: observed,
      ),
    );
    final connection = store.bankConnectionState('conn-1');
    expect(connection, isNotNull);
    expect(connection!.status, 'active');
    expect(store.bankConnectionStates(), hasLength(1));

    final batchId = store.createBankSyncBatch(
      BankSyncBatch(
        providerKey: 'test-provider',
        connectionRef: 'conn-1',
        startedAt: observed,
      ),
    );
    store.completeBankSyncBatch(
      batchId,
      status: 'failed',
      completedAt: observed.add(const Duration(minutes: 1)),
      retryCount: 1,
      nextRetryAt: observed.add(const Duration(minutes: 2)),
      errorCode: 'transient_network',
    );
    final batch = store.db.select(
      'SELECT * FROM bank_sync_batches WHERE id=?',
      [batchId],
    ).single;
    expect(batch['status'], 'failed');
    expect(batch['retry_count'], 1);
    expect(batch['error_code'], 'transient_network');
  });

  test('bank operational schema contains no credential columns', () {
    final rows = store.db.select(
      "SELECT sql FROM sqlite_master WHERE type='table' AND name IN "
      "('bank_connection_states','bank_sync_batches','bank_pending_transactions')",
    );
    final ddl = rows.map((r) => r['sql'].toString().toLowerCase()).join('\n');

    for (final forbidden in const <String>[
      'access_token',
      'refresh_token',
      'client_secret',
      'password',
      'sort_code',
      'account_number',
      'bank_pin',
    ]) {
      expect(ddl, isNot(contains(forbidden)));
    }
  });
}
