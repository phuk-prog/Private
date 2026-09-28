import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/services/banking_lifecycle.dart';

void main() {
  late Directory dir;
  late LocalDatabase store;
  late BankingLifecycleService lifecycle;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync(
      'money_calendar_banking_lifecycle_',
    );
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}banking-lifecycle.sqlite',
    );
    lifecycle = BankingLifecycleService(store);
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('consent expiring in seven days is marked expiring soon', () {
    final now = DateTime.utc(2026, 9, 25, 8);
    store.upsertBankConnectionState(
      BankConnectionState(
        connectionRef: 'conn-1',
        providerKey: 'moneyhub',
        consentExpiresAt: now.add(const Duration(days: 7)),
      ),
    );

    lifecycle.refreshConsentState('conn-1', now: now);

    expect(store.bankConnectionState('conn-1')!.status, 'expiring_soon');
  });

  test('expired consent is marked expired and has no retry', () {
    final now = DateTime.utc(2026, 9, 25, 8);
    store.upsertBankConnectionState(
      BankConnectionState(
        connectionRef: 'conn-1',
        providerKey: 'moneyhub',
        consentExpiresAt: now,
        nextRetryAt: now.add(const Duration(minutes: 5)),
      ),
    );

    lifecycle.refreshConsentState('conn-1', now: now);

    final state = store.bankConnectionState('conn-1')!;
    expect(state.status, 'expired');
    expect(state.nextRetryAt, isNull);
  });

  test('authentication failure requires reauth and stops retries', () {
    final now = DateTime.utc(2026, 9, 25, 8);
    store.upsertBankConnectionState(
      const BankConnectionState(
        connectionRef: 'conn-1',
        providerKey: 'moneyhub',
      ),
    );

    lifecycle.recordSyncFailure(
      'conn-1',
      failureClass: 'auth',
      sanitizedCode: 'consent_revoked',
      now: now,
    );

    final state = store.bankConnectionState('conn-1')!;
    expect(state.status, 'reauth_required');
    expect(state.nextRetryAt, isNull);
    expect(state.failureCount, 1);
    expect(state.lastErrorCode, 'consent_revoked');
  });

  test(
    'configuration failure stops retries without pretending consent expired',
    () {
      final now = DateTime.utc(2026, 9, 25, 8);
      store.upsertBankConnectionState(
        const BankConnectionState(
          connectionRef: 'conn-1',
          providerKey: 'moneyhub',
        ),
      );

      lifecycle.recordSyncFailure(
        'conn-1',
        failureClass: 'configuration',
        sanitizedCode: 'invalid_client_configuration',
        now: now,
      );

      final state = store.bankConnectionState('conn-1')!;
      expect(state.status, 'error');
      expect(state.nextRetryAt, isNull);
    },
  );

  test('transient retry schedule is bounded', () {
    expect(BankRetryPolicy.nextDelay(1), const Duration(minutes: 1));
    expect(BankRetryPolicy.nextDelay(2), const Duration(minutes: 5));
    expect(BankRetryPolicy.nextDelay(3), const Duration(minutes: 15));
    expect(BankRetryPolicy.nextDelay(4), const Duration(hours: 1));
    expect(BankRetryPolicy.nextDelay(5), const Duration(hours: 6));
    expect(BankRetryPolicy.nextDelay(20), const Duration(hours: 6));
  });

  test('bank connection status copy never implies access after disconnect', () {
    expect(bankConnectionStatusLabel('active'), 'Connected');
    expect(bankConnectionStatusLabel('expiring_soon'), 'Renewal needed soon');
    expect(bankConnectionStatusLabel('reauth_required'), 'Reconnect required');
    expect(bankConnectionStatusLabel('expired'), 'Consent expired');
    expect(bankConnectionStatusLabel('disconnected'), 'Disconnected');
    expect(bankConnectionStatusLabel('error'), 'Sync unavailable');
    expect(bankConnectionStatusLabel('unexpected'), 'Status unavailable');
  });

  test('unsafe error detail is not persisted as an error code', () {
    store.upsertBankConnectionState(
      const BankConnectionState(
        connectionRef: 'conn-1',
        providerKey: 'moneyhub',
      ),
    );

    lifecycle.recordSyncFailure(
      'conn-1',
      failureClass: 'transient',
      sanitizedCode: 'HTTP 500 for user@example.com',
      now: DateTime.utc(2026, 9, 25, 8),
    );

    expect(
      store.bankConnectionState('conn-1')!.lastErrorCode,
      'unspecified_error',
    );
  });

  test(
    'default disconnect preserves history and converts selected account to manual',
    () {
      final connectedId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Connected current',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'moneyhub',
          providerAccountRef: 'acct-connected',
          connectionRef: 'conn-1',
        ),
      );
      final manualId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Manual savings',
          accountType: 'savings',
          accountKind: 'cash',
        ),
      );
      store.upsertBankConnectionState(
        const BankConnectionState(
          connectionRef: 'conn-1',
          providerKey: 'moneyhub',
        ),
      );
      store.upsertBankPendingTransaction(
        BankPendingTransaction(
          accountId: connectedId,
          externalReference: 'pending-1',
          date: DateTime(2026, 9, 25),
          name: 'Pending',
          amountCents: -100,
          direction: 'out',
          observedAt: DateTime.utc(2026, 9, 25, 8),
        ),
      );
      store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 20),
          name: 'Imported',
          amountCents: -1000,
          sourceType: 'bank',
          accountId: connectedId,
          externalReference: 'tx-1',
        ),
      );
      store.recordBalanceReconciliation(
        BalanceReconciliationRecord(
          date: DateTime(2026, 9, 20),
          accountId: connectedId,
          accountKind: 'cash',
          calculatedCents: 100000,
          reportedCents: 99000,
          correctionCents: -1000,
          syncBatchId: 1,
          balanceType: 'interim_booked',
        ),
      );

      lifecycle.disconnect('conn-1');

      final accounts = store.balanceAccounts(activeOnly: false);
      final connected = accounts.firstWhere((a) => a.id == connectedId);
      final manual = accounts.firstWhere((a) => a.id == manualId);
      expect(connected.sourceType, 'manual');
      expect(connected.providerKey, isNull);
      expect(connected.providerAccountRef, isNull);
      expect(connected.connectionRef, isNull);
      expect(manual.sourceType, 'manual');
      expect(store.oneOffs().single.externalReference, 'tx-1');
      expect(store.balanceReconciliations(), hasLength(1));
      expect(store.bankPendingTransactions(), isEmpty);
      final state = store.bankConnectionState('conn-1')!;
      expect(state.status, 'disconnected');
      expect(state.nextRetryAt, isNull);
    },
  );

  test(
    'destructive disconnect deletes only selected connection bank history',
    () {
      final accountA = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'A',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'moneyhub',
          providerAccountRef: 'acct-a',
          connectionRef: 'conn-a',
        ),
      );
      final accountA2 = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'A savings',
          accountType: 'savings',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'moneyhub',
          providerAccountRef: 'acct-a-2',
          connectionRef: 'conn-a',
        ),
      );
      final accountB = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'B',
          accountType: 'current',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'moneyhub',
          providerAccountRef: 'acct-b',
          connectionRef: 'conn-b',
        ),
      );
      store.upsertBankConnectionState(
        const BankConnectionState(
          connectionRef: 'conn-a',
          providerKey: 'moneyhub',
        ),
      );
      store.upsertBankConnectionState(
        const BankConnectionState(
          connectionRef: 'conn-b',
          providerKey: 'moneyhub',
        ),
      );

      store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 1),
          name: 'A item',
          amountCents: -100,
          sourceType: 'bank',
          accountId: accountA,
          externalReference: 'a-1',
        ),
      );
      store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 1),
          name: 'A savings item',
          amountCents: -150,
          sourceType: 'bank',
          accountId: accountA2,
          externalReference: 'a-2',
        ),
      );
      store.addOneOff(
        OneOffTransaction(
          date: DateTime(2026, 9, 1),
          name: 'B item',
          amountCents: -200,
          sourceType: 'bank',
          accountId: accountB,
          externalReference: 'b-1',
        ),
      );
      store.recordBalanceReconciliation(
        BalanceReconciliationRecord(
          date: DateTime(2026, 9, 1),
          accountId: accountA,
          accountKind: 'cash',
          calculatedCents: 1000,
          reportedCents: 900,
          correctionCents: -100,
          syncBatchId: 11,
          balanceType: 'interim_booked',
        ),
      );
      store.recordBalanceReconciliation(
        BalanceReconciliationRecord(
          date: DateTime(2026, 9, 1),
          accountId: accountA2,
          accountKind: 'cash',
          calculatedCents: 1500,
          reportedCents: 1350,
          correctionCents: -150,
          syncBatchId: 11,
          balanceType: 'interim_booked',
        ),
      );
      store.recordBalanceReconciliation(
        BalanceReconciliationRecord(
          date: DateTime(2026, 9, 1),
          accountId: accountB,
          accountKind: 'cash',
          calculatedCents: 2000,
          reportedCents: 1800,
          correctionCents: -200,
          syncBatchId: 12,
          balanceType: 'interim_booked',
        ),
      );

      lifecycle.disconnect('conn-a', deleteImportedHistory: true);

      expect(store.oneOffs(), hasLength(1));
      expect(store.oneOffs().single.externalReference, 'b-1');
      expect(store.balanceReconciliations(), hasLength(1));
      expect(store.balanceReconciliations().single.accountId, accountB);
      final accounts = store.balanceAccounts(activeOnly: false);
      expect(accounts.firstWhere((a) => a.id == accountA).sourceType, 'manual');
      expect(
        accounts.firstWhere((a) => a.id == accountA2).sourceType,
        'manual',
      );
      expect(
        accounts.firstWhere((a) => a.id == accountB).sourceType,
        'connected',
      );
      expect(store.bankConnectionState('conn-a')!.status, 'disconnected');
      expect(store.bankConnectionState('conn-b')!.status, 'active');
    },
  );
}
