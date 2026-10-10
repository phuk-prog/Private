import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/models.dart';
import 'package:money_calendar/services/local_sync_protocol.dart';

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

  test('sync metadata keeps a stable uid and advances revision', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        frequency: 'monthly',
        dueDay: 28,
      ),
    );
    final recurring = store.recurringPayments().single;
    final first = store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;

    store.updateRecurring(recurring.copyWith(name: 'Salary updated'));
    final updated = store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;

    expect(updated['uid'], first['uid']);
    expect(updated['revision'] as int, greaterThan(first['revision'] as int));
    expect(updated['deleted'], 0);

    store.deleteRecurringWithFrozenHistory(
      recurring,
      const <PaymentOccurrence>[],
      DateTime(2026, 8, 31),
    );
    final deleted = store.db.select(
      "SELECT uid,revision,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${recurring.id}'],
    ).single;
    expect(deleted['uid'], first['uid']);
    expect(deleted['deleted'], 1);
  });

  test('debt conflict updates preserve row and sync identity', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      20000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final effective = DateTime(2026, 11, 1);
    store.upsertDebtPaymentChange(debtId, effective, 18000);
    final firstRow = store.db.select(
      'SELECT id FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',
      [debtId, '2026-11-01'],
    ).single;
    final firstId = firstRow['id'] as int;
    final firstMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='debt_payment_change' AND local_key=?",
      ['$firstId'],
    ).single['uid'];

    store.upsertDebtPaymentChange(debtId, effective, 17500);
    final secondRow = store.db.select(
      'SELECT id,payment_cents FROM debt_payment_changes WHERE debt_id=? AND effective_date=?',
      [debtId, '2026-11-01'],
    ).single;
    final secondMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='debt_payment_change' AND local_key=?",
      ['$firstId'],
    ).single['uid'];

    expect(secondRow['id'], firstId);
    expect(secondRow['payment_cents'], 17500);
    expect(secondMeta, firstMeta);
  });

  test('holiday conflict update preserves sync identity', () {
    final date = DateTime(2026, 12, 31);
    store.insertHoliday(date, 'First name');
    final firstMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='bank_holiday' AND local_key=?",
      ['2026-12-31'],
    ).single['uid'];

    store.insertHoliday(date, 'Updated name');
    final secondMeta = store.db.select(
      "SELECT uid FROM sync_metadata WHERE entity_type='bank_holiday' AND local_key=?",
      ['2026-12-31'],
    ).single['uid'];

    expect(
      store.db.select('SELECT name FROM bank_holidays WHERE holiday_date=?', [
        '2026-12-31',
      ]).single['name'],
      'Updated name',
    );
    expect(secondMeta, firstMeta);
  });

  test('recurring delete and undo preserve row and sync identity', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Rent',
        amountCents: -10000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final rule = store.recurringPayments().single;
    final id = rule.id!;
    final firstUid = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single['uid'];

    final through = DateTime(2026, 8, 31);
    final occurrence = PaymentOccurrence(
      recurringPaymentId: id,
      date: DateTime(2026, 8, 1),
      name: 'Rent',
      amountCents: -10000,
    );
    store.deleteRecurringWithFrozenHistory(rule, [occurrence], through);

    expect(store.recurringPayments(), isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId, id);
    final tombstone = store.db.select(
      "SELECT uid,deleted,revision FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single;
    expect(tombstone['uid'], firstUid);
    expect(tombstone['deleted'], 1);
    final occurrenceId = store.paymentOccurrences().single.id!;
    final occurrenceJournalBefore = store.db.select(
      "SELECT COUNT(*) AS n FROM sync_change_journal "
      "WHERE entity_type='payment_occurrence' AND local_key=?",
      ['$occurrenceId'],
    ).single['n'];

    store.restoreRecurring(rule.copyWith(frozenThrough: through));
    final restored = store.recurringPayments().single;
    expect(restored.id, id);
    expect(restored.frozenThrough, through);
    final restoredMeta = store.db.select(
      "SELECT uid,deleted,revision FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['$id'],
    ).single;
    expect(restoredMeta['uid'], firstUid);
    expect(restoredMeta['deleted'], 0);
    expect(
      restoredMeta['revision'],
      store.db.select(
        "SELECT MAX(entity_revision) AS revision FROM sync_change_journal "
        "WHERE entity_type='recurring_payment' AND local_key=?",
        ['$id'],
      ).single['revision'],
      reason: 'Undo must not advance sync metadata beyond the journal.',
    );
    expect(
      store.db.select(
        "SELECT COUNT(*) AS n FROM sync_change_journal "
        "WHERE entity_type='payment_occurrence' AND local_key=?",
        ['$occurrenceId'],
      ).single['n'],
      occurrenceJournalBefore,
      reason: 'Undo must not journal a no-op historical occurrence update.',
    );
  });

  test(
    'recreating a deleted balance date revives its tombstoned sync identity',
    () {
      final date = DateTime(2026, 9, 29);
      store.addAnchor(BalanceAnchor(date: date, totalCents: 100000));
      final first = store.db.select(
        'SELECT id FROM balance_anchors WHERE anchor_date=?',
        ['2026-09-29'],
      ).single;
      final id = first['id'] as int;
      final uid = store.db.select(
        "SELECT uid FROM sync_metadata "
        "WHERE entity_type='balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'];

      store.deleteBalanceCheck(date);
      expect(
        store.db.select(
          "SELECT deleted FROM sync_metadata "
          "WHERE entity_type='balance_anchor' AND local_key=?",
          ['$id'],
        ).single['deleted'],
        1,
      );

      store.addAnchor(BalanceAnchor(date: date, totalCents: 125000));

      final restored = store.db.select(
        'SELECT id,total_cents FROM balance_anchors WHERE anchor_date=?',
        ['2026-09-29'],
      ).single;
      expect(restored['id'], id);
      expect(restored['total_cents'], 125000);

      final meta = store.db.select(
        "SELECT uid,deleted,revision FROM sync_metadata "
        "WHERE entity_type='balance_anchor' AND local_key=?",
        ['$id'],
      ).single;
      expect(meta['uid'], uid);
      expect(meta['deleted'], 0);
      expect(
        meta['revision'],
        store.db.select(
          "SELECT MAX(entity_revision) AS revision FROM sync_change_journal "
          "WHERE entity_type='balance_anchor' AND local_key=?",
          ['$id'],
        ).single['revision'],
      );
      expect(
        store.db
            .select(
              "SELECT operation FROM sync_change_journal "
              "WHERE entity_type='balance_anchor' AND local_key=? ORDER BY id",
              ['$id'],
            )
            .map((row) => row['operation'])
            .toList(),
        ['insert', 'delete', 'insert'],
      );
    },
  );

  test('debt date-key rows revive their prior tombstoned sync identities', () {
    final debtId = store.insertDebt(
      'Loan',
      100000,
      10000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final changeDate = DateTime(2026, 11, 1);
    final anchorDate = DateTime(2026, 11, 15);

    store.upsertDebtPaymentChange(debtId, changeDate, 9000);
    store.upsertDebtBalanceAnchor(debtId, anchorDate, 80000, note: 'Statement');

    final changeId =
        store.db.select(
              'SELECT id FROM debt_payment_changes '
              'WHERE debt_id=? AND effective_date=?',
              [debtId, '2026-11-01'],
            ).single['id']
            as int;
    final anchorId =
        store.db.select(
              'SELECT id FROM debt_balance_anchors '
              'WHERE debt_id=? AND anchor_date=?',
              [debtId, '2026-11-15'],
            ).single['id']
            as int;

    String uid(String type, int id) =>
        store.db.select(
              'SELECT uid FROM sync_metadata WHERE entity_type=? AND local_key=?',
              [type, '$id'],
            ).single['uid']
            as String;
    final changeUid = uid('debt_payment_change', changeId);
    final anchorUid = uid('debt_balance_anchor', anchorId);

    store.deleteDebtPaymentChange(debtId, changeDate);
    store.deleteDebtBalanceAnchor(debtId, anchorDate);

    store.upsertDebtPaymentChange(debtId, changeDate, 8500);
    store.upsertDebtBalanceAnchor(
      debtId,
      anchorDate,
      75000,
      note: 'Corrected statement',
    );

    final changeRow = store.db.select(
      'SELECT id,payment_cents FROM debt_payment_changes '
      'WHERE debt_id=? AND effective_date=?',
      [debtId, '2026-11-01'],
    ).single;
    expect(changeRow['id'], changeId);
    expect(changeRow['payment_cents'], 8500);

    final anchorRow = store.db.select(
      'SELECT id,balance_cents FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId, '2026-11-15'],
    ).single;
    expect(anchorRow['id'], anchorId);
    expect(anchorRow['balance_cents'], 75000);
    expect(uid('debt_payment_change', changeId), changeUid);
    expect(uid('debt_balance_anchor', anchorId), anchorUid);

    for (final item in <(String, int)>[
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
      );
      expect(
        store.db
            .select(
              'SELECT operation FROM sync_change_journal '
              'WHERE entity_type=? AND local_key=? ORDER BY id',
              [item.$1, '${item.$2}'],
            )
            .map((row) => row['operation'])
            .toList(),
        ['insert', 'delete', 'insert'],
      );
    }
  });

  test('same-date balance anchor update preserves row and sync identity', () {
    final date = DateTime(2026, 9, 30);
    store.addAnchor(BalanceAnchor(date: date, totalCents: 100000));

    final first = store.db
        .select(
          '''SELECT a.id,m.uid,m.revision
         FROM balance_anchors a
         JOIN sync_metadata m
           ON m.entity_type='balance_anchor'
          AND m.local_key=CAST(a.id AS TEXT)
         WHERE a.anchor_date=?''',
          ['2026-09-30'],
        )
        .single;

    store.addAnchor(BalanceAnchor(date: date, totalCents: 125000));

    final second = store.db
        .select(
          '''SELECT a.id,a.total_cents,m.uid,m.revision
         FROM balance_anchors a
         JOIN sync_metadata m
           ON m.entity_type='balance_anchor'
          AND m.local_key=CAST(a.id AS TEXT)
         WHERE a.anchor_date=?''',
          ['2026-09-30'],
        )
        .single;

    expect(second['id'], first['id']);
    expect(second['uid'], first['uid']);
    expect(second['revision'] as int, greaterThan(first['revision'] as int));
    expect(second['total_cents'], 125000);
  });

  test('balance anchor upsert preserves row and sync identity', () {
    final date = DateTime(2026, 9, 26);
    store.addAnchor(
      BalanceAnchor(date: date, totalCents: 100000, note: 'First'),
    );
    final first = store.db.select(
      'SELECT id FROM balance_anchors WHERE anchor_date=?',
      ['2026-09-26'],
    ).single;
    final id = first['id'] as int;
    final uid = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='balance_anchor' AND local_key=?",
      ['$id'],
    ).single['uid'];

    store.addAnchor(
      BalanceAnchor(date: date, totalCents: 125000, note: 'Updated'),
    );

    final second = store.db.select(
      'SELECT id,total_cents,note FROM balance_anchors WHERE anchor_date=?',
      ['2026-09-26'],
    ).single;
    expect(second['id'], id);
    expect(second['total_cents'], 125000);
    expect(second['note'], 'Updated');
    expect(
      store.db.select(
        "SELECT uid,deleted FROM sync_metadata "
        "WHERE entity_type='balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'],
      uid,
    );
  });

  test('linked debt balance-check upsert preserves row and sync identity', () {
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
    final first = store.db.select(
      'SELECT id FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId, '2026-09-26'],
    ).single;
    final id = first['id'] as int;
    final uid = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='debt_balance_anchor' AND local_key=?",
      ['$id'],
    ).single['uid'];

    store.saveBalanceCheck(date, [
      BalanceAccountEntry(
        accountId: accountId,
        date: date,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -35000,
      ),
    ]);

    final second = store.db.select(
      'SELECT id,balance_cents FROM debt_balance_anchors '
      'WHERE debt_id=? AND anchor_date=?',
      [debtId, '2026-09-26'],
    ).single;
    expect(second['id'], id);
    expect(second['balance_cents'], 35000);
    expect(
      store.db.select(
        "SELECT uid FROM sync_metadata "
        "WHERE entity_type='debt_balance_anchor' AND local_key=?",
        ['$id'],
      ).single['uid'],
      uid,
    );
  });

  test('sync journal records device-aware causal versions', () async {
    final actor = '11111111111111111111111111111111';
    final path = '${dir.path}${Platform.pathSeparator}sync-causal.sqlite';
    final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
    addTearDown(causal.close);

    causal.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        frequency: 'monthly',
        dueDay: 28,
      ),
    );
    final rule = causal.recurringPayments().single;
    causal.updateRecurring(rule.copyWith(name: 'Salary updated'));

    final meta = causal.db.select(
      "SELECT uid,revision,last_actor_id,last_actor_sequence "
      "FROM sync_metadata WHERE entity_type='recurring_payment' AND local_key=?",
      ['${rule.id}'],
    ).single;
    expect(meta['last_actor_id'], actor);
    expect(meta['last_actor_sequence'], 2);
    expect(meta['revision'], 2);

    final journal = causal.db.select(
      "SELECT operation,origin_actor_id,actor_sequence,base_revision,"
      "entity_revision,entity_uid FROM sync_change_journal "
      "WHERE entity_type='recurring_payment' ORDER BY actor_sequence",
    );
    expect(journal.length, 2);
    expect(journal.map((row) => row['operation']).toList(), [
      'insert',
      'update',
    ]);
    expect(journal.map((row) => row['actor_sequence']).toList(), [1, 2]);
    expect(journal.map((row) => row['base_revision']).toList(), [0, 1]);
    expect(journal.map((row) => row['entity_revision']).toList(), [1, 2]);
    expect(journal.every((row) => row['origin_actor_id'] == actor), true);
    expect(journal.every((row) => row['entity_uid'] == meta['uid']), true);

    final version = causal.db.select(
      'SELECT actor_sequence FROM sync_entity_versions '
      'WHERE entity_uid=? AND actor_id=?',
      [meta['uid'], actor],
    ).single;
    expect(version['actor_sequence'], 2);
  });

  test('sync journal actor sequence is monotonic across entities', () async {
    final actor = '22222222222222222222222222222222';
    final path = '${dir.path}${Platform.pathSeparator}sync-sequence.sqlite';
    final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
    addTearDown(causal.close);

    causal.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        frequency: 'monthly',
        dueDay: 28,
      ),
    );
    causal.insertHoliday(DateTime(2026, 12, 25), 'Christmas');

    final seq = causal.db
        .select(
          'SELECT actor_sequence FROM sync_change_journal '
          'WHERE origin_actor_id=? ORDER BY actor_sequence',
          [actor],
        )
        .map((row) => row['actor_sequence'])
        .toList();
    expect(seq, [1, 2]);
  });

  test(
    'sync journal stores exact row payload and prior version vector',
    () async {
      final actor = '33333333333333333333333333333333';
      final path = '${dir.path}${Platform.pathSeparator}sync-payload.sqlite';
      final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
      addTearDown(causal.close);

      causal.addRecurring(
        RecurringPayment(
          name: 'Salary',
          amountCents: 250000,
          direction: 'in',
          frequency: 'monthly',
          dueDay: 28,
        ),
      );
      final rule = causal.recurringPayments().single;
      causal.updateRecurring(
        rule.copyWith(name: 'Updated salary', amountCents: 260000),
      );

      final rows = causal.db.select(
        'SELECT operation,payload_json,base_vector_json '
        'FROM sync_change_journal '
        'WHERE entity_type=? ORDER BY actor_sequence',
        ['recurring_payment'],
      );
      expect(rows.length, 2);

      final inserted =
          jsonDecode(rows[0]['payload_json'] as String) as Map<String, dynamic>;
      expect(inserted['name'], 'Salary');
      expect(inserted['amount_cents'], 250000);
      expect(jsonDecode(rows[0]['base_vector_json'] as String), isEmpty);

      final updated =
          jsonDecode(rows[1]['payload_json'] as String) as Map<String, dynamic>;
      expect(updated['name'], 'Updated salary');
      expect(updated['amount_cents'], 260000);
      expect(
        jsonDecode(rows[1]['base_vector_json'] as String),
        containsPair(actor, 1),
      );
    },
  );

  test('multi-row balance check uses one sync change group', () async {
    final actor = '44444444444444444444444444444444';
    final path = '${dir.path}${Platform.pathSeparator}sync-group.sqlite';
    final causal = await LocalDatabase.openAtPath(path, syncActorId: actor);
    addTearDown(causal.close);

    final debtId = causal.insertDebt(
      'Card',
      50000,
      5000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final cashId = causal.insertBalanceAccount(
      const FinanceAccount(
        name: 'Current',
        accountType: 'current',
        accountKind: 'cash',
      ),
    );
    final cardId = causal.insertBalanceAccount(
      FinanceAccount(
        name: 'Card',
        accountType: 'credit_card',
        accountKind: 'liability',
        linkedDebtId: debtId,
      ),
    );
    final before =
        (causal.db
                .select(
                  'SELECT COALESCE(MAX(id),0) AS id FROM sync_change_journal',
                )
                .single['id']
            as int?) ??
        0;

    final date = DateTime(2026, 9, 26);
    causal.saveBalanceCheck(date, [
      BalanceAccountEntry(
        accountId: cashId,
        date: date,
        accountType: 'current',
        accountName: 'Current',
        accountKind: 'cash',
        amountCents: 100000,
      ),
      BalanceAccountEntry(
        accountId: cardId,
        date: date,
        accountType: 'credit_card',
        accountName: 'Card',
        accountKind: 'liability',
        amountCents: -20000,
      ),
    ]);

    final rows = causal.db.select(
      'SELECT group_uid,entity_type FROM sync_change_journal '
      'WHERE id>? ORDER BY id',
      [before],
    );
    expect(rows.length, greaterThanOrEqualTo(4));
    expect(rows.map((row) => row['group_uid']).toSet().length, 1);
    expect(
      rows.map((row) => row['entity_type']).toSet(),
      containsAll(<String>{
        'balance_anchor',
        'balance_entry',
        'debt_balance_anchor',
      }),
    );
  });

  test(
    'two databases replay sync idempotently and resolve relationships by UID',
    () async {
      final aPath = '${dir.path}${Platform.pathSeparator}sync-a.sqlite';
      final bPath = '${dir.path}${Platform.pathSeparator}sync-b.sqlite';
      final a = await LocalDatabase.openAtPath(
        aPath,
        syncActorId: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );
      final b = await LocalDatabase.openAtPath(
        bPath,
        syncActorId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      );
      addTearDown(a.close);
      addTearDown(b.close);
      a.trustSyncPeer(
        peerId: b.syncActorId,
        displayName: 'B',
        identityFingerprint: 'fingerprint-b',
      );
      b.trustSyncPeer(
        peerId: a.syncActorId,
        displayName: 'A',
        identityFingerprint: 'fingerprint-a',
      );

      // Give B a different local row-id space before receiving A's debt.
      b.insertDebt(
        'Unrelated',
        1000,
        100,
        paymentStartDate: DateTime(2026, 10, 1),
      );

      final debtId = a.insertDebt(
        'Loan',
        50000,
        5000,
        paymentStartDate: DateTime(2026, 10, 1),
      );
      a.insertRepayment(debtId, DateTime(2026, 10, 1), 5000);

      final changes = a.outgoingSyncChanges();
      final debtChange = changes.singleWhere(
        (change) => change.entityType == 'debt',
      );
      final repaymentChange = changes.singleWhere(
        (change) => change.entityType == 'debt_repayment',
      );
      expect(repaymentChange.payload, contains('debt_id_uid'));
      expect(repaymentChange.payload, isNot(contains('debt_id')));

      expect(
        b.applyIncomingSyncBatch(a.syncActorId, <SyncChangeEnvelope>[
          debtChange,
        ]).disposition,
        SyncBatchDisposition.applied,
      );
      expect(
        b.applyIncomingSyncBatch(a.syncActorId, <SyncChangeEnvelope>[
          repaymentChange,
        ]).disposition,
        SyncBatchDisposition.applied,
      );
      final imported = b.debts().singleWhere((debt) => debt.name == 'Loan');
      expect(imported.id, isNot(debtId));
      expect(imported.repayments.single.amountCents, 5000);

      final duplicate = b.applyIncomingSyncBatch(
        a.syncActorId,
        <SyncChangeEnvelope>[repaymentChange],
      );
      expect(duplicate.disposition, SyncBatchDisposition.duplicate);
      expect(imported.repayments, hasLength(1));
    },
  );

  test(
    'concurrent financial edits are stored for review instead of overwritten',
    () async {
      final a = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}conflict-a.sqlite',
        syncActorId: 'cccccccccccccccccccccccccccccccc',
      );
      final b = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}conflict-b.sqlite',
        syncActorId: 'dddddddddddddddddddddddddddddddd',
      );
      addTearDown(a.close);
      addTearDown(b.close);
      a.trustSyncPeer(
        peerId: b.syncActorId,
        displayName: 'B',
        identityFingerprint: 'fp-b',
      );
      b.trustSyncPeer(
        peerId: a.syncActorId,
        displayName: 'A',
        identityFingerprint: 'fp-a',
      );

      a.addRecurring(
        RecurringPayment(
          name: 'Salary',
          amountCents: 100000,
          direction: 'in',
          frequency: 'monthly',
          dueDay: 28,
        ),
      );
      final seed = a.outgoingSyncChanges().single;
      expect(
        b.applyIncomingSyncBatch(a.syncActorId, <SyncChangeEnvelope>[
          seed,
        ]).disposition,
        SyncBatchDisposition.applied,
      );

      var aRule = a.recurringPayments().single;
      var bRule = b.recurringPayments().single;
      a.updateRecurring(aRule.copyWith(name: 'Salary A'));
      b.updateRecurring(bRule.copyWith(name: 'Salary B'));
      final aEdit = a
          .outgoingSyncChanges()
          .where((change) => change.actorSequence == 2)
          .single;

      final result = b.applyIncomingSyncBatch(
        a.syncActorId,
        <SyncChangeEnvelope>[aEdit],
      );
      expect(result.disposition, SyncBatchDisposition.conflict);
      expect(b.recurringPayments().single.name, 'Salary B');
      expect(b.unresolvedSyncConflicts(), hasLength(1));

      b.resolveSyncConflictKeepingLocal(b.unresolvedSyncConflicts().single.id);
      expect(b.unresolvedSyncConflicts(), isEmpty);
      final repeated = b.applyIncomingSyncBatch(
        a.syncActorId,
        <SyncChangeEnvelope>[aEdit],
      );
      expect(repeated.disposition, SyncBatchDisposition.duplicate);
    },
  );

  test(
    'tombstones purge only after every trusted peer acknowledges deletion',
    () async {
      final actor = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
      final peerOne = '11111111111111111111111111111111';
      final peerTwo = '22222222222222222222222222222222';
      final db = await LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}ack.sqlite',
        syncActorId: actor,
      );
      addTearDown(db.close);
      db.trustSyncPeer(
        peerId: peerOne,
        displayName: 'One',
        identityFingerprint: 'fp1',
      );
      db.trustSyncPeer(
        peerId: peerTwo,
        displayName: 'Two',
        identityFingerprint: 'fp2',
      );
      db.addRecurring(
        RecurringPayment(
          name: 'Bill',
          amountCents: -1000,
          direction: 'out',
          frequency: 'monthly',
          dueDay: 1,
        ),
      );
      final rule = db.recurringPayments().single;
      db.deleteRecurringWithFrozenHistory(
        rule,
        const <PaymentOccurrence>[],
        DateTime(2026, 9, 30),
      );
      final deletion = db
          .outgoingSyncChanges()
          .where((change) => change.operation == 'delete')
          .single;
      expect(db.purgeAcknowledgedSyncTombstones(), 0);
      db.recordPeerAcknowledgement(peerOne, actor, deletion.actorSequence);
      expect(db.purgeAcknowledgedSyncTombstones(), 0);
      db.recordPeerAcknowledgement(peerTwo, actor, deletion.actorSequence);
      expect(db.purgeAcknowledgedSyncTombstones(), 1);
    },
  );
}
