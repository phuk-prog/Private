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

  test('database runtime profile is explicit and conservative', () {
    expect(store.db.select('PRAGMA foreign_keys').single.values.single, 1);
    expect(
      store.db.select('PRAGMA busy_timeout').single.values.single,
      LocalDatabase.databaseBusyTimeoutMilliseconds,
    );
    expect(
      store.db
          .select('PRAGMA journal_mode')
          .single
          .values
          .single
          .toString()
          .toLowerCase(),
      LocalDatabase.databaseJournalMode,
    );
    expect(
      store.db.select('PRAGMA synchronous').single.values.single,
      LocalDatabase.databaseSynchronousLevel,
    );
  });

  test('database integrity check reports ok for a healthy database', () {
    expect(store.verifyIntegrity(), 'ok');
  });

  test('live health check rejects impossible recurring schedule semantics', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Invalid schedule',
        amountCents: -1000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final id = store.recurringPayments().single.id!;
    store.db.execute('UPDATE recurring_payments SET due_day=0 WHERE id=?', [
      id,
    ]);

    expect(store.verifyIntegrity(), contains('Financial domain'));
    expect(store.verifyIntegrity(), contains('invalid monthly due day'));
  });

  test('live health check rejects an orphaned balance account entry', () {
    store.db.execute(
      'INSERT INTO balance_account_entries('
      'account_id,anchor_date,account_type,account_name,amount_cents) '
      'VALUES(999999,?,?,?,?)',
      ['2026-09-27', 'current', 'Synthetic account', 100],
    );
    expect(store.db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(store.verifyIntegrity(), contains('orphaned balance entry'));
  });

  test(
    'live health check accepts legacy balance entries without account IDs',
    () {
      store.db.execute(
        'INSERT INTO balance_account_entries('
        'account_id,anchor_date,account_type,account_name,amount_cents) '
        'VALUES(NULL,?,?,?,?)',
        ['2026-09-27', 'current', 'Synthetic legacy account', 100],
      );
      expect(store.verifyIntegrity(), 'ok');
    },
  );

  test('0.01 never silently rekeys an existing plaintext database', () async {
    store.close();
    final path = '${dir.path}${Platform.pathSeparator}legacy-plaintext.sqlite';
    final plain = await LocalDatabase.openAtPath(path);
    plain.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 77700),
    );
    plain.close();

    final key = List.filled(64, '2').join();
    await expectLater(
      LocalDatabase.openAtPath(path, encryptionHexKey: key),
      throwsA(isA<StateError>()),
    );

    final reopened = await LocalDatabase.openAtPath(path);
    expect(reopened.anchors().single.totalCents, 77700);
    reopened.close();
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}test.sqlite',
    );
  });

  test('normal startup does not create a pre-migration database copy', () async {
    final path = store.path;
    final rollback = File(
      '${File(path).parent.path}${Platform.pathSeparator}money_calendar.pre_migration.sqlite',
    );
    expect(rollback.existsSync(), false);

    store.close();
    store = await LocalDatabase.openAtPath(path);
    expect(rollback.existsSync(), false);
  });

  test('financial snapshot is refreshed after audited writes', () {
    final before = store.financialSnapshot;
    expect(before.anchors, isEmpty);

    store.addAnchor(
      BalanceAnchor(date: DateTime(2026, 9, 23), totalCents: 123400),
    );

    final after = store.financialSnapshot;
    expect(identical(before, after), false);
    expect(after.anchors.single.totalCents, 123400);
  });

  test('audit history does not retain financial names', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Private salary description',
        amountCents: 150000,
        frequency: 'monthly',
        dueDay: 1,
      ),
    );
    final audit = store.recentAudit().first;
    expect(audit['entity_type'], 'recurring_payment');
    expect(audit['details'], '');
  });

  test(
    'persistence rejects recurring and one-off direction sign mismatches',
    () {
      expect(
        () => store.addRecurring(
          RecurringPayment(
            name: 'Invalid income',
            amountCents: -100,
            direction: 'in',
            frequency: 'monthly',
            dueDay: 1,
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(store.recurringPayments(), isEmpty);

      expect(
        () => store.addOneOff(
          OneOffTransaction(
            date: DateTime(2026, 9, 30),
            name: 'Invalid outgoing',
            amountCents: 100,
            direction: 'out',
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(store.oneOffs(), isEmpty);
    },
  );

  test('integrity check rejects persisted one-off direction sign mismatch', () {
    store.db.execute(
      "INSERT INTO one_off_transactions("
      "transaction_date,name,amount_cents,direction,category,icon_key,"
      "source_type,match_state,provider_status"
      ") VALUES(?,?,?,?,?,?,?,?,?)",
      [
        '2026-09-30',
        'Invalid persisted row',
        100,
        'out',
        'Other',
        'repeat',
        'manual',
        'not_applicable',
        'booked',
      ],
    );

    expect(store.verifyIntegrity(), isNot('ok'));
  });
}
