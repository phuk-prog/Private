import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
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

  test('recurring payment metadata and frozen history persist', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Salary',
        amountCents: 250000,
        direction: 'in',
        category: 'Income',
        iconKey: 'salary',
        frequency: 'monthly',
        dueDay: 28,
        workingDayRule: 'previous_working_day',
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final saved = store.recurringPayments().single;
    expect(saved.direction, 'in');
    expect(saved.category, 'Income');
    expect(saved.iconKey, 'salary');

    final through = DateTime(2026, 8, 31);
    store.freezeRecurringHistory(saved, [
      PaymentOccurrence(
        recurringPaymentId: saved.id,
        date: DateTime(2026, 8, 28),
        name: 'Salary',
        amountCents: 250000,
        direction: 'in',
        category: 'Income',
        iconKey: 'salary',
      ),
    ], through);

    final frozen = store.recurringPayments().single;
    expect(frozen.frozenThrough, through);
    expect(store.paymentOccurrences().single.category, 'Income');
  });

  test('deleting recurring rule preserves frozen historical occurrences', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Rent',
        amountCents: -90000,
        direction: 'out',
        category: 'Housing',
        iconKey: 'home',
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final saved = store.recurringPayments().single;
    store.freezeRecurringHistory(saved, [
      PaymentOccurrence(
        recurringPaymentId: saved.id,
        date: DateTime(2026, 8, 3),
        name: 'Rent',
        amountCents: -90000,
        direction: 'out',
        category: 'Housing',
        iconKey: 'home',
      ),
    ], DateTime(2026, 8, 31));
    store.deleteRecurringWithFrozenHistory(
      saved,
      const <PaymentOccurrence>[],
      DateTime(2026, 8, 31),
    );
    expect(store.recurringPayments(), isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId, saved.id);
  });

  test('recurring delete undo restores exact identity and history links', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Rent',
        amountCents: -90000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final saved = store.recurringPayments().single;
    final metaBefore = store.db.select(
      "SELECT uid FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${saved.id}'],
    ).single['uid'];
    final through = DateTime(2026, 8, 31);
    final snapshots = <PaymentOccurrence>[
      PaymentOccurrence(
        recurringPaymentId: saved.id,
        date: DateTime(2026, 8, 3),
        name: saved.name,
        amountCents: saved.amountCents,
        direction: saved.direction,
        category: saved.category,
        iconKey: saved.iconKey,
      ),
    ];

    final occurrenceIds = store.deleteRecurringWithFrozenHistory(
      saved,
      snapshots,
      through,
    );
    expect(store.recurringPayments(), isEmpty);
    expect(store.paymentOccurrences().single.recurringPaymentId, saved.id);

    store.restoreDeletedRecurring(
      saved.copyWith(frozenThrough: through),
      occurrenceIds: occurrenceIds,
    );
    final restored = store.recurringPayments().single;
    expect(restored.id, saved.id);
    expect(restored.startDate, saved.startDate);
    expect(store.paymentOccurrences().single.recurringPaymentId, saved.id);

    final metaAfter = store.db.select(
      "SELECT uid,deleted FROM sync_metadata "
      "WHERE entity_type='recurring_payment' AND local_key=?",
      ['${saved.id}'],
    ).single;
    expect(metaAfter['uid'], metaBefore);
    expect(metaAfter['deleted'], 0);
  });

  test('one-off transactions support metadata edit and delete', () {
    final date = DateTime(2026, 9, 18);
    store.addOneOff(
      OneOffTransaction(
        date: date,
        name: 'Car repair',
        amountCents: -21500,
        direction: 'out',
        category: 'Transport',
        iconKey: 'car',
      ),
    );
    var tx = store.oneOffs().single;
    expect(tx.direction, 'out');
    expect(tx.category, 'Transport');
    expect(tx.iconKey, 'car');

    store.updateOneOff(tx.copyWith(name: 'Car service', amountCents: -22000));
    tx = store.oneOffs().single;
    expect(tx.name, 'Car service');
    expect(tx.amountCents, -22000);

    store.deleteOneOff(tx.id!);
    expect(store.oneOffs(), isEmpty);
  });

  test('recurring edit freezes history and updates rule atomically', () {
    store.addRecurring(
      RecurringPayment(
        name: 'Old rent',
        amountCents: -10000,
        frequency: 'monthly',
        dueDay: 1,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final oldRule = store.recurringPayments().single;
    final through = DateTime(2026, 8, 31);
    final occurrence = PaymentOccurrence(
      recurringPaymentId: oldRule.id,
      date: DateTime(2026, 8, 1),
      name: 'Old rent',
      amountCents: -10000,
    );

    store.updateRecurringWithFrozenHistory(
      oldRule,
      oldRule.copyWith(name: 'New rent'),
      [occurrence],
      through,
    );

    final updated = store.recurringPayments().single;
    expect(updated.id, oldRule.id);
    expect(updated.name, 'New rent');
    expect(updated.frozenThrough, through);
    expect(store.paymentOccurrences().single.name, 'Old rent');
  });

  test(
    'matched booked transaction still suppresses frozen history after recurring edit',
    () {
      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -10000,
          frequency: 'monthly',
          dueDay: 1,
          startDate: DateTime(2026, 1, 1),
        ),
      );
      final original = store.recurringPayments().single;
      final date = DateTime(2026, 8, 1);
      store.addOneOff(
        OneOffTransaction(
          date: date,
          name: 'Booked rent',
          amountCents: -10000,
          sourceType: 'bank',
          matchState: 'matched',
          matchedRecurringPaymentId: original.id,
          matchedScheduledDate: date,
        ),
      );

      store.updateRecurringWithFrozenHistory(
        original,
        original.copyWith(name: 'Rent updated'),
        [
          PaymentOccurrence(
            recurringPaymentId: original.id,
            date: date,
            name: original.name,
            amountCents: original.amountCents,
            direction: original.direction,
            category: original.category,
            iconKey: original.iconKey,
          ),
        ],
        DateTime(2026, 8, 31),
      );

      final events = generateEvents(
        recurring: store.recurringPayments(),
        oneOffs: store.oneOffs(),
        debts: store.debts(),
        paymentOccurrences: store.paymentOccurrences(),
        holidays: <DateTime>{},
        start: date,
        end: date,
        debtAsOf: date,
      );
      expect(
        events.where((event) => event.kind == 'actual_recurring'),
        isEmpty,
      );
      expect(events.where((event) => event.kind == 'one_off').length, 1);
    },
  );

  test(
    'matched booked transaction still suppresses frozen history after recurring delete',
    () {
      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -10000,
          frequency: 'monthly',
          dueDay: 1,
          startDate: DateTime(2026, 1, 1),
        ),
      );
      final original = store.recurringPayments().single;
      final date = DateTime(2026, 8, 1);
      store.addOneOff(
        OneOffTransaction(
          date: date,
          name: 'Booked rent',
          amountCents: -10000,
          sourceType: 'bank',
          matchState: 'matched',
          matchedRecurringPaymentId: original.id,
          matchedScheduledDate: date,
        ),
      );

      store.deleteRecurringWithFrozenHistory(original, [
        PaymentOccurrence(
          recurringPaymentId: original.id,
          date: date,
          name: original.name,
          amountCents: original.amountCents,
          direction: original.direction,
          category: original.category,
          iconKey: original.iconKey,
        ),
      ], DateTime(2026, 8, 31));

      final events = generateEvents(
        recurring: store.recurringPayments(),
        oneOffs: store.oneOffs(),
        debts: store.debts(),
        paymentOccurrences: store.paymentOccurrences(),
        holidays: <DateTime>{},
        start: date,
        end: date,
        debtAsOf: date,
      );
      expect(
        events.where((event) => event.kind == 'actual_recurring'),
        isEmpty,
      );
      expect(events.where((event) => event.kind == 'one_off').length, 1);
    },
  );
}
