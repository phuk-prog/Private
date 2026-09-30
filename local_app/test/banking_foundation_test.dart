import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/services/banking_foundation.dart';

void main() {
  late Directory dir;
  late LocalDatabase store;
  late BankingFoundationService banking;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('money_calendar_banking_');
    store = await LocalDatabase.openAtPath(
      dir.path + Platform.pathSeparator + 'banking.sqlite',
    );
    banking = BankingFoundationService(store);
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  int addConnectedCash() {
    return store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'test-provider',
        providerAccountRef: 'current-1',
        connectionRef: 'secure-ref-1',
      ),
    );
  }

  test(
    'exact posted bank transaction auto-matches and prevents double counting',
    () {
      final accountId = addConnectedCash();
      store.addRecurring(
        RecurringPayment(
          name: 'Netflix',
          amountCents: -1299,
          direction: 'out',
          frequency: 'monthly',
          dueDay: 24,
          startDate: DateTime(2026, 1, 1),
        ),
      );

      final result = banking.importPostedTransaction(
        BankTransactionInput(
          accountId: accountId,
          externalReference: 'tx-1',
          date: DateTime(2026, 9, 24),
          name: 'NETFLIX.COM',
          amountCents: 1299,
          direction: 'out',
        ),
      );

      expect(result.duplicate, false);
      expect(result.match.state, 'matched');
      expect(store.oneOffs().single.matchState, 'matched');

      final events = generateEvents(
        recurring: store.recurringPayments(),
        oneOffs: store.oneOffs(),
        debts: const [],
        holidays: const {},
        start: DateTime(2026, 9, 24),
        end: DateTime(2026, 9, 24),
        debtAsOf: DateTime(2026, 9, 24),
      );
      expect(events.length, 1);
      expect(events.single.kind, 'one_off');
      expect(events.single.amountCents, -1299);
    },
  );

  test('uncertain bank transaction is held for review', () {
    final accountId = addConnectedCash();
    store.addRecurring(
      RecurringPayment(
        name: 'Energy',
        amountCents: -10000,
        direction: 'out',
        frequency: 'monthly',
        dueDay: 24,
        startDate: DateTime(2026, 1, 1),
      ),
    );

    final result = banking.importPostedTransaction(
      BankTransactionInput(
        accountId: accountId,
        externalReference: 'tx-review',
        date: DateTime(2026, 9, 26),
        name: 'ENERGY CO',
        amountCents: 10300,
        direction: 'out',
      ),
    );

    expect(result.match.state, 'review');
    expect(store.oneOffs().single.matchState, 'review');
  });

  test(
    'pending transaction stays temporary and never suppresses recurring',
    () {
      final accountId = addConnectedCash();
      store.addRecurring(
        RecurringPayment(
          name: 'Netflix',
          amountCents: -1299,
          direction: 'out',
          frequency: 'monthly',
          dueDay: 24,
          startDate: DateTime(2026, 1, 1),
        ),
      );

      final result = banking.ingestTransaction(
        BankTransactionInput(
          accountId: accountId,
          externalReference: 'pending-1',
          date: DateTime(2026, 9, 24),
          name: 'NETFLIX.COM',
          amountCents: 1299,
          direction: 'out',
          providerStatus: 'pending',
          observedAt: DateTime.utc(2026, 9, 24, 10),
          syncBatchId: 1,
        ),
      );

      expect(result.status, 'pending');
      expect(result.transactionId, isNull);
      expect(store.oneOffs(), isEmpty);
      expect(
        store.bankPendingTransactions().single.externalReference,
        'pending-1',
      );

      final events = generateEvents(
        recurring: store.recurringPayments(),
        oneOffs: store.oneOffs(),
        debts: const [],
        holidays: const {},
        start: DateTime(2026, 9, 24),
        end: DateTime(2026, 9, 24),
        debtAsOf: DateTime(2026, 9, 24),
      );
      expect(events.single.kind, 'recurring');
    },
  );

  test(
    'pending becoming booked creates one actual and clears pending state',
    () {
      final accountId = addConnectedCash();

      banking.ingestTransaction(
        BankTransactionInput(
          accountId: accountId,
          externalReference: 'transition-1',
          date: DateTime(2026, 9, 24),
          name: 'Coffee pending',
          amountCents: 450,
          direction: 'out',
          providerStatus: 'pending',
          observedAt: DateTime.utc(2026, 9, 24, 10),
          syncBatchId: 1,
        ),
      );

      final booked = banking.ingestTransaction(
        BankTransactionInput(
          accountId: accountId,
          externalReference: 'transition-1',
          date: DateTime(2026, 9, 24),
          name: 'COFFEE SHOP',
          amountCents: 450,
          direction: 'out',
          providerStatus: 'booked',
          observedAt: DateTime.utc(2026, 9, 24, 12),
          providerBookedAt: DateTime.utc(2026, 9, 24, 11, 55),
          syncBatchId: 2,
        ),
      );

      expect(booked.status, 'booked');
      expect(booked.transactionId, isNotNull);
      expect(store.bankPendingTransactions(), isEmpty);
      expect(store.oneOffs(), hasLength(1));
      expect(store.oneOffs().single.externalReference, 'transition-1');
      expect(store.oneOffs().single.syncBatchId, 2);

      final duplicate = banking.ingestTransaction(
        BankTransactionInput(
          accountId: accountId,
          externalReference: 'transition-1',
          date: DateTime(2026, 9, 24),
          name: 'COFFEE SHOP',
          amountCents: 450,
          direction: 'out',
          providerStatus: 'booked',
          observedAt: DateTime.utc(2026, 9, 24, 12, 5),
          syncBatchId: 2,
        ),
      );
      expect(duplicate.duplicate, true);
      expect(store.oneOffs(), hasLength(1));
    },
  );

  test('rejected pending transaction disappears without becoming actual', () {
    final accountId = addConnectedCash();

    banking.ingestTransaction(
      BankTransactionInput(
        accountId: accountId,
        externalReference: 'rejected-1',
        date: DateTime(2026, 9, 24),
        name: 'Card authorisation',
        amountCents: 2000,
        direction: 'out',
        providerStatus: 'pending',
      ),
    );
    expect(store.bankPendingTransactions(), hasLength(1));

    final rejected = banking.ingestTransaction(
      BankTransactionInput(
        accountId: accountId,
        externalReference: 'rejected-1',
        date: DateTime(2026, 9, 24),
        name: 'Card authorisation',
        amountCents: 2000,
        direction: 'out',
        providerStatus: 'rejected',
      ),
    );

    expect(rejected.status, 'rejected');
    expect(store.bankPendingTransactions(), isEmpty);
    expect(store.oneOffs(), isEmpty);
  });

  test('exact amount and date with unrelated name requires review', () {
    final accountId = addConnectedCash();
    store.addRecurring(
      RecurringPayment(
        name: 'Netflix',
        amountCents: -1299,
        direction: 'out',
        frequency: 'monthly',
        dueDay: 24,
        startDate: DateTime(2026, 1, 1),
      ),
    );

    final result = banking.importPostedTransaction(
      BankTransactionInput(
        accountId: accountId,
        externalReference: 'unrelated-1',
        date: DateTime(2026, 9, 24),
        name: 'RANDOM MERCHANT',
        amountCents: 1299,
        direction: 'out',
      ),
    );

    expect(result.match.state, 'review');
  });

  test('stale pending cleanup never removes booked history', () {
    final accountId = addConnectedCash();
    store.upsertBankPendingTransaction(
      BankPendingTransaction(
        accountId: accountId,
        externalReference: 'old-pending',
        date: DateTime(2026, 9, 1),
        name: 'Old pending',
        amountCents: -1000,
        direction: 'out',
        observedAt: DateTime.utc(2026, 9, 1),
      ),
    );
    store.addOneOff(
      OneOffTransaction(
        date: DateTime(2026, 9, 1),
        name: 'Booked',
        amountCents: -2000,
        sourceType: 'bank',
        accountId: accountId,
        externalReference: 'booked-stays',
      ),
    );

    final removed = store.deleteStaleBankPendingTransactions(
      DateTime.utc(2026, 9, 8),
    );

    expect(removed, 1);
    expect(store.bankPendingTransactions(), isEmpty);
    expect(store.oneOffs().single.externalReference, 'booked-stays');
  });

  test('provider transaction reference prevents duplicate import', () {
    final accountId = addConnectedCash();
    final input = BankTransactionInput(
      accountId: accountId,
      externalReference: 'same-bank-id',
      date: DateTime(2026, 9, 24),
      name: 'Coffee',
      amountCents: 450,
      direction: 'out',
    );

    final first = banking.importPostedTransaction(input);
    final second = banking.importPostedTransaction(input);

    expect(first.duplicate, false);
    expect(second.duplicate, true);
    expect(second.transactionId, first.transactionId);
    expect(store.oneOffs().length, 1);
  });

  test('cash correction rejects incomplete connected cash snapshot', () {
    final first = addConnectedCash();
    final second = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Savings',
        accountType: 'savings',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'test-provider',
        providerAccountRef: 'acct-savings',
        connectionRef: 'secure-ref',
      ),
    );

    expect(
      () => banking.reconcileCashSnapshot(
        date: DateTime(2026, 9, 24),
        calculatedAvailableCashCents: 100000,
        balances: [
          BankBalanceSnapshotEntry(
            entry: BalanceAccountEntry(
              accountId: first,
              date: DateTime(2026, 9, 24),
              accountType: 'current',
              accountName: 'Current',
              accountKind: 'cash',
              amountCents: 60000,
            ),
            balanceType: 'InterimBooked',
          ),
        ],
        syncBatchId: 20,
      ),
      throwsA(isA<FormatException>()),
    );

    final complete = banking.reconcileCashSnapshot(
      date: DateTime(2026, 9, 24),
      calculatedAvailableCashCents: 100000,
      balances: [
        BankBalanceSnapshotEntry(
          entry: BalanceAccountEntry(
            accountId: first,
            date: DateTime(2026, 9, 24),
            accountType: 'current',
            accountName: 'Current',
            accountKind: 'cash',
            amountCents: 60000,
          ),
          balanceType: 'InterimBooked',
        ),
        BankBalanceSnapshotEntry(
          entry: BalanceAccountEntry(
            accountId: second,
            date: DateTime(2026, 9, 24),
            accountType: 'savings',
            accountName: 'Savings',
            accountKind: 'cash',
            amountCents: 40000,
          ),
          balanceType: 'InterimBooked',
        ),
      ],
      syncBatchId: 21,
    );
    expect(complete.reportedCents, 100000);
  });

  test('cash correction rejects mixed manual and connected cash scope', () {
    final connected = addConnectedCash();
    store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Cash wallet',
        accountType: 'cash',
        accountKind: 'cash',
        sourceType: 'manual',
      ),
    );

    expect(
      () => banking.reconcileCashSnapshot(
        date: DateTime(2026, 9, 24),
        calculatedAvailableCashCents: 100000,
        balances: [
          BankBalanceSnapshotEntry(
            entry: BalanceAccountEntry(
              accountId: connected,
              date: DateTime(2026, 9, 24),
              accountType: 'current',
              accountName: 'Current',
              accountKind: 'cash',
              amountCents: 100000,
            ),
            balanceType: 'InterimBooked',
          ),
        ],
        syncBatchId: 22,
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'cash correction uses trusted booked balance and app-wide threshold',
    () {
      final accountId = addConnectedCash();
      store.setBankBalanceCorrectionThresholdCents(500);
      final date = DateTime(2026, 9, 24);

      final below = banking.reconcileCashSnapshot(
        date: date,
        calculatedAvailableCashCents: 100000,
        balances: [
          BankBalanceSnapshotEntry(
            entry: BalanceAccountEntry(
              accountId: accountId,
              date: date,
              accountType: 'current',
              accountName: 'Current',
              accountKind: 'cash',
              amountCents: 100400,
            ),
            balanceType: 'InterimBooked',
          ),
        ],
        syncBatchId: 4,
        observedAt: DateTime.utc(2026, 9, 24, 9),
      );
      expect(below.applied, false);
      expect(below.trustedBalanceType, true);
      expect(store.anchors(), isEmpty);

      final effective = DateTime.utc(2026, 9, 24, 10, 30);
      final observed = DateTime.utc(2026, 9, 24, 10, 35);
      final applied = banking.reconcileCashSnapshot(
        date: date,
        calculatedAvailableCashCents: 100000,
        balances: [
          BankBalanceSnapshotEntry(
            entry: BalanceAccountEntry(
              accountId: accountId,
              date: date,
              accountType: 'current',
              accountName: 'Current',
              accountKind: 'cash',
              amountCents: 100600,
            ),
            balanceType: 'InterimBooked',
          ),
        ],
        syncBatchId: 5,
        effectiveAt: effective,
        observedAt: observed,
      );
      expect(applied.applied, true);
      expect(applied.trustedBalanceType, true);
      expect(applied.correctionCents, 600);
      final anchor = store.anchors().single;
      expect(anchor.totalCents, 100600);
      expect(anchor.sourceType, 'bank');
      expect(anchor.correctionCents, 600);
      expect(anchor.sourceSyncBatchId, 5);
      expect(anchor.effectiveAt, effective);
      final record = store.balanceReconciliations().single;
      expect(record.correctionCents, 600);
      expect(record.balanceType, 'interim_booked');
      expect(record.syncBatchId, 5);
      expect(record.effectiveAt, effective);
      expect(record.observedAt, observed);
    },
  );

  test(
    'cash correction fails closed on incomplete connected cash snapshot',
    () {
      final currentId = addConnectedCash();
      store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Savings',
          accountType: 'savings',
          accountKind: 'cash',
          sourceType: 'connected',
          providerKey: 'test-provider',
          providerAccountRef: 'savings-1',
          connectionRef: 'secure-ref-1',
        ),
      );
      final date = DateTime(2026, 9, 24);

      expect(
        () => banking.reconcileCashSnapshot(
          date: date,
          calculatedAvailableCashCents: 100000,
          balances: [
            BankBalanceSnapshotEntry(
              entry: BalanceAccountEntry(
                accountId: currentId,
                date: date,
                accountType: 'current',
                accountName: 'Current',
                accountKind: 'cash',
                amountCents: 100600,
              ),
              balanceType: 'InterimBooked',
            ),
          ],
          syncBatchId: 8,
          effectiveAt: DateTime.utc(2026, 9, 24, 10, 30),
          observedAt: DateTime.utc(2026, 9, 24, 10, 35),
        ),
        throwsA(isA<FormatException>()),
      );

      expect(store.anchors(), isEmpty);
      expect(store.balanceReconciliations(), isEmpty);
    },
  );

  test('available balance is informational and never auto-corrects', () {
    final accountId = addConnectedCash();
    final date = DateTime(2026, 9, 24);

    final result = banking.reconcileCashSnapshot(
      date: date,
      calculatedAvailableCashCents: 100000,
      balances: [
        BankBalanceSnapshotEntry(
          entry: BalanceAccountEntry(
            accountId: accountId,
            date: date,
            accountType: 'current',
            accountName: 'Current',
            accountKind: 'cash',
            amountCents: 95000,
          ),
          balanceType: 'Available',
        ),
      ],
      syncBatchId: 6,
      observedAt: DateTime.utc(2026, 9, 24, 11),
    );

    expect(result.applied, false);
    expect(result.trustedBalanceType, false);
    expect(store.anchors(), isEmpty);
    final record = store.balanceReconciliations().single;
    expect(record.applied, false);
    expect(record.balanceType, 'available');
    expect(record.syncBatchId, 6);
  });

  test('booked-only balance type normalization is conservative', () {
    expect(isTrustedBookedBalanceType('InterimBooked'), true);
    expect(isTrustedBookedBalanceType('interim booked'), true);
    expect(isTrustedBookedBalanceType('ClosingBooked'), true);
    expect(isTrustedBookedBalanceType('Available'), false);
    expect(isTrustedBookedBalanceType('Expected'), false);
    expect(isTrustedBookedBalanceType('OpeningBooked'), false);
    expect(isTrustedBookedBalanceType('unknown-new-type'), false);
  });

  test(
    'liability correction updates linked debt without changing calendar cash',
    () {
      final debtId = store.insertDebt(
        'Card',
        80000,
        10000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      final accountId = store.insertBalanceAccount(
        FinanceAccount(
          name: 'Card',
          accountType: 'credit_card',
          accountKind: 'liability',
          linkedDebtId: debtId,
          sourceType: 'connected',
          providerKey: 'test-provider',
          providerAccountRef: 'card-1',
          connectionRef: 'secure-ref-card',
        ),
      );
      store.setBankBalanceCorrectionThresholdCents(100);

      final result = banking.reconcileLiability(
        accountId: accountId,
        date: DateTime(2026, 9, 24),
        calculatedOwedCents: 80000,
        reportedOwedCents: 82500,
        balanceType: 'ClosingBooked',
        syncBatchId: 7,
        effectiveAt: DateTime.utc(2026, 9, 24, 18),
        observedAt: DateTime.utc(2026, 9, 24, 18, 5),
      );

      expect(result.applied, true);
      expect(result.updatedLinkedDebt, true);
      expect(store.anchors(), isEmpty);
      expect(store.debts().single.balanceAnchors.single.balanceCents, 82500);
      final record = store.balanceReconciliations().single;
      expect(record.accountKind, 'liability');
      expect(record.correctionCents, 2500);
      expect(record.balanceType, 'closing_booked');
      expect(record.syncBatchId, 7);
    },
  );

  test('cash correction rejects a partial connected-account snapshot', () {
    final first = addConnectedCash();
    store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Savings',
        accountType: 'savings',
        accountKind: 'cash',
        sourceType: 'connected',
        providerKey: 'test-provider',
        providerAccountRef: 'savings-1',
        connectionRef: 'secure-ref-1',
      ),
    );
    final date = DateTime(2026, 9, 24);

    expect(
      () => banking.reconcileCashSnapshot(
        date: date,
        calculatedAvailableCashCents: 100000,
        balances: [
          BankBalanceSnapshotEntry(
            entry: BalanceAccountEntry(
              accountId: first,
              date: date,
              accountType: 'current',
              accountName: 'Current',
              accountKind: 'cash',
              amountCents: 100000,
            ),
            balanceType: 'ClosingBooked',
          ),
        ],
        syncBatchId: 8,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(store.anchors(), isEmpty);
  });

  test('manual active cash account blocks whole-cash auto correction', () {
    final connected = addConnectedCash();
    store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Cash wallet',
        accountType: 'cash',
        accountKind: 'cash',
        sourceType: 'manual',
      ),
    );
    final date = DateTime(2026, 9, 24);

    expect(
      () => banking.reconcileCashSnapshot(
        date: date,
        calculatedAvailableCashCents: 100000,
        balances: [
          BankBalanceSnapshotEntry(
            entry: BalanceAccountEntry(
              accountId: connected,
              date: date,
              accountType: 'current',
              accountName: 'Current',
              accountKind: 'cash',
              amountCents: 100000,
            ),
            balanceType: 'ClosingBooked',
          ),
        ],
        syncBatchId: 9,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(store.anchors(), isEmpty);
  });

  test('bank adapter rejects unsupported transaction direction', () {
    final accountId = addConnectedCash();

    expect(
      () => banking.ingestTransaction(
        BankTransactionInput(
          accountId: accountId,
          externalReference: 'invalid-direction',
          date: DateTime(2026, 9, 30),
          name: 'Invalid direction',
          amountCents: 1000,
          direction: 'sideways',
        ),
      ),
      throwsA(isA<FormatException>()),
    );
    expect(store.oneOffs(), isEmpty);
    expect(store.bankPendingTransactions(), isEmpty);
  });

}
