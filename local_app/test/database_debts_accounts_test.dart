import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:sqlite3/sqlite3.dart';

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

  for (final existingAnchor in [false, true]) {
    test(
      'linked debt correction rolls back all writes (existing=$existingAnchor)',
      () {
        final debtId = store.insertDebt(
          'Card',
          50000,
          5000,
          paymentStartDate: DateTime(2026, 10, 1),
        );
        final accountId = store.insertBalanceAccount(
          FinanceAccount(
            name: 'Card',
            accountType: 'credit_card',
            accountKind: 'liability',
            linkedDebtId: debtId,
          ),
        );
        final date = DateTime(2026, 9, 26);
        store.saveBalanceCheck(date, [
          BalanceAccountEntry(
            accountId: accountId,
            date: date,
            accountType: 'credit_card',
            accountName: 'Card',
            accountKind: 'liability',
            amountCents: -40000,
          ),
        ]);
        if (!existingAnchor) store.deleteDebtBalanceAnchor(debtId, date);
        const tables = [
          'debt_balance_anchors',
          'balance_account_entries',
          'sync_metadata',
          'sync_entity_versions',
          'sync_change_journal',
          'sync_write_context',
        ];
        Map<String, String> snapshot() => {
          for (final table in tables)
            table: jsonEncode(
              store.db
                  .select('SELECT * FROM $table ORDER BY rowid')
                  .map((row) => Map<String, Object?>.from(row))
                  .toList(),
            ),
        };
        final before = snapshot();
        store.db.execute('''CREATE TEMP TRIGGER fail_linked_correction
        BEFORE UPDATE ON balance_account_entries
        BEGIN SELECT RAISE(ABORT,'injected linked write failure'); END''');

        expect(
          () => store.upsertDebtBalanceAnchor(
            debtId,
            date,
            30000,
            note: 'Correction',
          ),
          throwsA(isA<SqliteException>()),
        );
        expect(snapshot(), before);

        store.db.execute('DROP TRIGGER fail_linked_correction');
        final lastChange = store.db
            .select('SELECT COALESCE(MAX(id),0) AS id FROM sync_change_journal')
            .single['id'];
        final identityBefore = store.db
            .select(
              "SELECT local_key,uid FROM sync_metadata "
              "WHERE entity_type='debt_balance_anchor' AND deleted=0",
            )
            .map((row) => Map<String, Object?>.from(row))
            .toList();
        store.upsertDebtBalanceAnchor(debtId, date, 30000, note: 'Correction');
        expect(
          store.db
              .select('SELECT balance_cents FROM debt_balance_anchors')
              .single['balance_cents'],
          30000,
        );
        expect(
          store.db
              .select('SELECT amount_cents FROM balance_account_entries')
              .single['amount_cents'],
          -30000,
        );
        expect(store.db.select('SELECT * FROM sync_write_context'), isEmpty);
        final changes = store.db.select(
          'SELECT group_uid,entity_type FROM sync_change_journal WHERE id>?',
          [lastChange],
        );
        expect(changes.map((row) => row['entity_type']).toSet(), {
          'debt_balance_anchor',
          'balance_entry',
        });
        expect(changes.map((row) => row['group_uid']).toSet().length, 1);
        if (existingAnchor) {
          expect(
            store.db
                .select(
                  "SELECT local_key,uid FROM sync_metadata "
                  "WHERE entity_type='debt_balance_anchor' AND deleted=0",
                )
                .map((row) => Map<String, Object?>.from(row))
                .toList(),
            identityBefore,
          );
        }
      },
    );
  }

  test('balance check stores one combined anchor and account rows', () {
    final d = DateTime(2026, 9, 21);
    store.saveBalanceCheck(d, [
      BalanceAccountEntry(
        date: d,
        accountType: 'current',
        accountName: 'Current account',
        amountCents: 120000,
      ),
      BalanceAccountEntry(
        date: d,
        accountType: 'credit_card',
        accountName: 'Credit card',
        amountCents: -20000,
      ),
    ]);
    expect(store.anchors().single.totalCents, 120000);
    expect(store.accountEntriesForDate(d).length, 2);
    expect(store.hasAnchorOn(d), true);
  });

  test('recorded repayments allow multiple payments on the same date', () {
    final id = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final first = store.insertRepayment(id, DateTime(2026, 10, 1), 15000);
    final second = store.insertRepayment(id, DateTime(2026, 10, 1), 25000);
    var debt = store.debts().single;
    expect(debt.repayments.length, 2);
    expect(
      debt.repayments.map((p) => p.amountCents),
      containsAll(<int>[15000, 25000]),
    );

    store.deleteRepaymentById(first);
    debt = store.debts().single;
    expect(debt.repayments.length, 1);
    expect(debt.repayments.single.id, second);
    expect(debt.repayments.single.amountCents, 25000);
  });

  test('debt future changes and balance corrections persist', () {
    final id = store.insertDebt(
      'Card',
      150000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    store.insertRepayment(id, DateTime(2026, 9, 20), 30000, status: 'recorded');
    store.upsertDebtPaymentChange(id, DateTime(2026, 11, 1), 25000);
    store.upsertDebtBalanceAnchor(
      id,
      DateTime(2026, 9, 21),
      118000,
      note: 'Statement balance',
    );

    final debt = store.debts().single;
    expect(debt.repayments.single.status, 'recorded');
    expect(debt.paymentChanges.single.paymentCents, 25000);
    expect(debt.balanceAnchors.single.balanceCents, 118000);
    expect(debt.balanceAnchors.single.note, 'Statement balance');
  });

  test(
    'deleting debt removes recorded payments changes and balance corrections',
    () {
      final id = store.insertDebt(
        'Card',
        150000,
        20000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      store.insertRepayment(id, DateTime(2026, 9, 20), 30000, status: 'extra');
      store.upsertDebtPaymentChange(id, DateTime(2026, 11, 1), 25000);
      store.upsertDebtBalanceAnchor(id, DateTime(2026, 9, 21), 118000);
      store.deleteDebt(id);
      expect(store.debts(), isEmpty);
    },
  );

  test(
    'persistent balance accounts separate cash liabilities and net position',
    () {
      final currentId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      final cardId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Card',
          accountType: 'credit_card',
          accountKind: 'liability',
        ),
      );
      final d = DateTime(2026, 9, 22);
      store.saveBalanceCheck(d, [
        BalanceAccountEntry(
          accountId: currentId,
          date: d,
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 150000,
        ),
        BalanceAccountEntry(
          accountId: cardId,
          date: d,
          accountType: 'credit_card',
          accountName: 'Card',
          accountKind: 'liability',
          amountCents: -40000,
        ),
      ]);

      expect(store.anchors().single.totalCents, 150000);
      expect(store.availableCashForDate(d), 150000);
      expect(store.liabilitiesForDate(d), 40000);
      expect(store.netPositionForDate(d), 110000);
      expect(store.balanceAccounts().length, 2);
    },
  );

  test(
    'linked liability balance check updates debt without reducing calendar cash twice',
    () {
      final debtId = store.insertDebt(
        'Card debt',
        90000,
        10000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      final currentId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      final cardId = store.insertBalanceAccount(
        FinanceAccount(
          name: 'Credit card',
          accountType: 'credit_card',
          accountKind: 'liability',
          linkedDebtId: debtId,
        ),
      );
      final d = DateTime(2026, 9, 22);
      store.saveBalanceCheck(d, [
        BalanceAccountEntry(
          accountId: currentId,
          date: d,
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 200000,
        ),
        BalanceAccountEntry(
          accountId: cardId,
          date: d,
          accountType: 'credit_card',
          accountName: 'Credit card',
          accountKind: 'liability',
          amountCents: -75000,
        ),
      ]);

      final debt = store.debts().single;
      expect(debt.balanceAnchors.single.balanceCents, 75000);
      expect(store.anchors().single.totalCents, 200000);
      expect(store.netPositionForDate(d), 125000);
    },
  );

  test(
    'debt balance correction updates linked liability entry but not cash anchor',
    () {
      final debtId = store.insertDebt(
        'Loan',
        120000,
        10000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      final cashId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Current',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      final loanId = store.insertBalanceAccount(
        FinanceAccount(
          name: 'Loan balance',
          accountType: 'loan',
          accountKind: 'liability',
          linkedDebtId: debtId,
        ),
      );
      final d = DateTime(2026, 9, 22);
      store.saveBalanceCheck(d, [
        BalanceAccountEntry(
          accountId: cashId,
          date: d,
          accountType: 'current',
          accountName: 'Current',
          accountKind: 'cash',
          amountCents: 180000,
        ),
        BalanceAccountEntry(
          accountId: loanId,
          date: d,
          accountType: 'loan',
          accountName: 'Loan balance',
          accountKind: 'liability',
          amountCents: -120000,
        ),
      ]);
      store.upsertDebtBalanceAnchor(
        debtId,
        d,
        100000,
        note: 'Manual current balance',
      );

      expect(store.anchors().single.totalCents, 180000);
      expect(store.liabilitiesForDate(d), 100000);
      expect(store.netPositionForDate(d), 80000);
    },
  );

  test('archiving an account preserves historical balance entries', () {
    final id = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Savings',
        accountType: 'savings',
        accountKind: 'cash',
      ),
    );
    final d = DateTime(2026, 9, 22);
    store.saveBalanceCheck(d, [
      BalanceAccountEntry(
        accountId: id,
        date: d,
        accountType: 'savings',
        accountName: 'Savings',
        accountKind: 'cash',
        amountCents: 50000,
      ),
    ]);
    store.archiveBalanceAccount(id);

    expect(store.balanceAccounts(), isEmpty);
    expect(store.balanceAccounts(activeOnly: false).single.active, false);
    expect(store.accountEntriesForDate(d).single.amountCents, 50000);
  });

  test('deleting a linked debt keeps account and removes only the link', () {
    final debtId = store.insertDebt(
      'Card',
      80000,
      10000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    store.insertBalanceAccount(
      FinanceAccount(
        name: 'Card',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    store.deleteDebt(debtId);

    final account = store.balanceAccounts().single;
    expect(account.linkedDebtId, isNull);
    expect(store.debts(), isEmpty);
  });

  test('balance correction replace and delete preserve saved accounts', () {
    final debtId = store.insertDebt(
      'Card debt',
      90000,
      10000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final cashId = store.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
      ),
    );
    final cardId = store.insertBalanceAccount(
      FinanceAccount(
        name: 'Card',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    final oldDate = DateTime(2026, 9, 20);
    final newDate = DateTime(2026, 9, 22);
    store.saveBalanceCheck(oldDate, [
      BalanceAccountEntry(
        accountId: cashId,
        date: oldDate,
        accountType: 'current',
        accountName: 'Current',
        accountKind: 'cash',
        amountCents: 150000,
      ),
      BalanceAccountEntry(
        accountId: cardId,
        date: oldDate,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -70000,
      ),
    ]);

    store.replaceBalanceCheck(oldDate, newDate, [
      BalanceAccountEntry(
        accountId: cashId,
        date: newDate,
        accountType: 'current',
        accountName: 'Current',
        accountKind: 'cash',
        amountCents: 165000,
      ),
      BalanceAccountEntry(
        accountId: cardId,
        date: newDate,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -65000,
      ),
    ]);

    expect(store.hasAnchorOn(oldDate), false);
    expect(store.accountEntriesForDate(oldDate), isEmpty);
    expect(store.hasAnchorOn(newDate), true);
    expect(store.anchors().single.totalCents, 165000);
    expect(store.liabilitiesForDate(newDate), 65000);
    expect(store.debts().single.balanceAnchors.single.date, newDate);
    expect(store.debts().single.balanceAnchors.single.balanceCents, 65000);

    store.deleteBalanceCheck(newDate);
    expect(store.anchors(), isEmpty);
    expect(store.accountEntriesForDate(newDate), isEmpty);
    expect(store.debts().single.balanceAnchors, isEmpty);
    expect(store.balanceAccounts().length, 2);
  });

  test('debt opening balance is immutable once financial history exists', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    store.insertRepayment(debtId, DateTime(2026, 10, 1), 10000);
    final before = store.debts().single;

    store.updateDebt(
      Debt(
        id: debtId,
        name: 'Loan renamed',
        originalBalanceCents: 55555,
        defaultPaymentCents: 17500,
        paymentFrequency: before.paymentFrequency,
        paymentStartDate: before.paymentStartDate,
        repayments: before.repayments,
        paymentChanges: before.paymentChanges,
        balanceAnchors: before.balanceAnchors,
      ),
    );

    final after = store.debts().single;
    expect(after.name, 'Loan renamed');
    expect(after.defaultPaymentCents, 17500);
    expect(after.originalBalanceCents, 100000);
  });

  test(
    'debt opening balance can change before any financial history exists',
    () {
      final debtId = store.insertDebt(
        'Loan',
        100000,
        20000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      final before = store.debts().single;

      store.updateDebt(
        Debt(
          id: debtId,
          name: before.name,
          originalBalanceCents: 120000,
          defaultPaymentCents: before.defaultPaymentCents,
          paymentFrequency: before.paymentFrequency,
          paymentStartDate: before.paymentStartDate,
        ),
      );

      expect(store.debts().single.originalBalanceCents, 120000);
    },
  );

  test('debt delete undo restores exact identities and linked accounts', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final accountId = store.insertBalanceAccount(
      FinanceAccount(
        name: 'Loan account',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    final repaymentId = store.insertRepayment(
      debtId,
      DateTime(2026, 10, 1),
      10000,
    );
    store.upsertDebtPaymentChange(debtId, DateTime(2026, 11, 1), 17500);
    store.upsertDebtBalanceAnchor(
      debtId,
      DateTime(2026, 11, 15),
      85000,
      note: 'Statement',
    );

    final changeId =
        store.db.select('SELECT id FROM debt_payment_changes WHERE debt_id=?', [
              debtId,
            ]).single['id']
            as int;
    final anchorId =
        store.db.select('SELECT id FROM debt_balance_anchors WHERE debt_id=?', [
              debtId,
            ]).single['id']
            as int;

    String uid(String type, int id) =>
        store.db.select(
              'SELECT uid FROM sync_metadata WHERE entity_type=? AND local_key=?',
              [type, '$id'],
            ).single['uid']
            as String;

    final debtUid = uid('debt', debtId);
    final repaymentUid = uid('debt_repayment', repaymentId);
    final changeUid = uid('debt_payment_change', changeId);
    final anchorUid = uid('debt_balance_anchor', anchorId);

    final undo = store.deleteDebtForUndo(debtId);

    expect(store.debts(), isEmpty);
    expect(
      store.balanceAccounts(activeOnly: false).single.linkedDebtId,
      isNull,
    );

    store.restoreDeletedDebt(undo);

    final restored = store.debts().single;
    expect(restored.id, debtId);
    expect(restored.repayments.single.id, repaymentId);
    expect(restored.paymentChanges.single.id, changeId);
    expect(restored.balanceAnchors.single.id, anchorId);
    expect(
      store
          .balanceAccounts(activeOnly: false)
          .firstWhere((a) => a.id == accountId)
          .linkedDebtId,
      debtId,
    );

    expect(uid('debt', debtId), debtUid);
    expect(uid('debt_repayment', repaymentId), repaymentUid);
    expect(uid('debt_payment_change', changeId), changeUid);
    expect(uid('debt_balance_anchor', anchorId), anchorUid);

    for (final item in <(String, int)>[
      ('debt', debtId),
      ('debt_repayment', repaymentId),
      ('debt_payment_change', changeId),
      ('debt_balance_anchor', anchorId),
    ]) {
      final meta = store.db.select(
        'SELECT deleted,revision FROM sync_metadata '
        'WHERE entity_type=? AND local_key=?',
        [item.$1, '${item.$2}'],
      ).single;
      expect(meta['deleted'], 0);
      expect(
        meta['revision'],
        store.db.select(
          'SELECT MAX(entity_revision) AS revision FROM sync_change_journal '
          'WHERE entity_type=? AND local_key=?',
          [item.$1, '${item.$2}'],
        ).single['revision'],
        reason: 'Restored ${item.$1} metadata must match its journal.',
      );
    }
  });
}
