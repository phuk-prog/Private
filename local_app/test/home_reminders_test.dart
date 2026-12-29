import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/finance/account_outlook.dart';
import 'package:money_calendar/finance/bill_list.dart';
import 'package:money_calendar/finance/payment_icons.dart';
import 'package:money_calendar/finance/duplicate_finder.dart';
import 'package:money_calendar/finance/reminders.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/models.dart';
import 'package:sqlite3/sqlite3.dart';

final now = DateTime(2027, 1, 6, 8);
final today = DateTime(2027, 1, 6);

RecurringPayment rule(
  int id,
  String name,
  int cents,
  int dueDay, {
  int? account,
  String category = 'Other',
  DateTime? end,
}) => RecurringPayment(
  id: id,
  name: name,
  amountCents: cents,
  direction: cents < 0 ? 'out' : 'in',
  category: category,
  frequency: 'monthly',
  dueDay: dueDay,
  startDate: DateTime(2026, 1, 1),
  endDate: end,
  accountId: account,
);

Debt loan(int id, String name, {List<DebtRepayment> paid = const []}) => Debt(
  id: id,
  name: name,
  originalBalanceCents: 100000,
  defaultPaymentCents: 10000,
  paymentStartDate: DateTime(2027, 1, 4),
  repayments: paid,
);

FinanceInputs inputs({
  List<RecurringPayment> recurring = const [],
  List<OneOffTransaction> oneOffs = const [],
  List<Debt> debts = const [],
  int balance = 100000,
}) => FinanceInputs(
  anchors: [BalanceAnchor(date: today, totalCents: balance)],
  recurring: recurring,
  oneOffs: oneOffs,
  debts: debts,
  occurrences: const [],
);

ForecastProjection month(FinanceInputs i) => i.forecast(
  start: today,
  end: DateTime(2027, 2, 5),
  thresholdCents: 0,
  holidays: const {},
);

String money(int cents) => '£${(cents / 100).toStringAsFixed(0)}';

void main() {
  group('duplicates', () {
    List<DuplicatePair> find({
      List<RecurringPayment> recurring = const [],
      List<Debt> debts = const [],
      List<OneOffTransaction> oneOffs = const [],
      Set<String> dismissed = const {},
    }) => findDuplicates(
      recurring: recurring,
      debts: debts,
      oneOffs: oneOffs,
      today: today,
      dismissed: dismissed,
    );

    test('finds the same payment in each combination', () {
      expect(
        find(
          recurring: [
            rule(1, 'Car loan', -10000, 10),
            rule(2, 'car loan payment', -10000, 12),
          ],
        ),
        hasLength(1),
      );
      expect(
        find(
          recurring: [rule(1, 'Loan', -10000, 10)],
          debts: [loan(1, 'Car loan')],
        ),
        hasLength(1),
      );
      final gas = OneOffTransaction(
        id: 1,
        date: DateTime(2027, 1, 11),
        name: 'Gas',
        amountCents: -5000,
      );
      expect(
        find(recurring: [rule(1, 'Gas bill', -5000, 10)], oneOffs: [gas]),
        hasLength(1),
      );
      expect(find(oneOffs: [gas, gas.copyWith(id: 2)]), hasLength(1));
    });

    test('leaves genuinely different payments alone', () {
      expect(
        find(
          recurring: [
            rule(1, 'Phone', -2000, 10, account: 1),
            rule(2, 'Phone', -2000, 10, account: 2),
          ],
        ),
        isEmpty,
        reason: 'two people can each have a phone bill',
      );
      expect(
        find(
          recurring: [
            rule(1, 'Car insurance', -4500, 10),
            rule(2, 'Car tax', -1500, 10),
            rule(3, 'Refund', 4500, 10),
          ],
        ),
        isEmpty,
      );
      expect(
        find(
          recurring: [
            rule(1, 'Energy', -9000, 10, end: DateTime(2026, 12, 1)),
            rule(2, 'Energy', -9000, 10),
          ],
        ),
        isEmpty,
        reason: 'the old one has ended',
      );
    });

    test('a kept pair stays hidden whichever way round it is found', () {
      final a = rule(1, 'Gym', -2000, 5), b = rule(2, 'Gym', -2000, 9);
      final key = find(recurring: [a, b]).single.key;
      expect(find(recurring: [b, a], dismissed: {key}), isEmpty);
    });
  });

  group('bills', () {
    List<BillItem> bills(FinanceInputs i, {List<BillTick> ticks = const []}) =>
        buildBills(
          inputs: i,
          ticks: ticks,
          today: today,
          from: DateTime(2027, 1, 1),
          to: DateTime(2027, 1, 20),
          holidays: const {},
        );

    test('lists money going out and shows what is paid', () {
      final i = inputs(
        recurring: [rule(1, 'Rent', -50000, 15), rule(2, 'Wages', 200000, 15)],
        debts: [
          loan(
            1,
            'Loan',
            paid: [
              DebtRepayment(
                id: 1,
                date: DateTime(2027, 1, 4),
                amountCents: 10000,
              ),
            ],
          ),
          loan(2, 'Card'),
        ],
      );
      final list = bills(
        i,
        ticks: [
          BillTick(
            kind: 'recurring',
            sourceId: 1,
            dueDate: DateTime(2027, 1, 15),
            paidOn: DateTime(2027, 1, 15),
          ),
        ],
      );
      expect(
        {for (final b in list) b.name: b.paid},
        {'Rent': true, 'Loan': true, 'Card': false},
      );
    });

    RecurringPayment moved(RecurringPayment r, DateTime from, DateTime to) =>
        r.copyWith(movedDates: {from: to});

    test('one payment can go early without changing the others', () {
      final due = DateTime(2027, 1, 15);
      final rent = moved(
        rule(1, 'Rent', -50000, 15),
        due,
        DateTime(2027, 1, 8),
      );
      final i = inputs(recurring: [rent]);
      final forecast = month(i);
      expect(forecast.closingBalanceCents, 50000);
      expect(
        forecast.days
            .firstWhere((d) => d.date == DateTime(2027, 1, 8))
            .closingBalanceCents,
        50000,
      );
      expect(
        [
          for (final e in recurringOccurrences(
            rent,
            DateTime(2026, 12, 1),
            DateTime(2027, 2, 28),
            const {},
          ))
            e.date,
        ],
        [DateTime(2026, 12, 15), DateTime(2027, 1, 8), DateTime(2027, 2, 15)],
      );
      final item = bills(i).single;
      expect(item.date, DateTime(2027, 1, 8));
      expect(item.dueDate, due);

      // Went before the last balance check, so it is already out of it.
      final gone = moved(rent, due, DateTime(2027, 1, 4));
      expect(month(inputs(recurring: [gone])).closingBalanceCents, 100000);
      // The usual day was changed since, so the old move no longer applies.
      expect(
        [
          for (final e in recurringOccurrences(
            rent.copyWith(dueDay: 20),
            DateTime(2027, 1, 1),
            DateTime(2027, 1, 31),
            const {},
          ))
            e.date,
        ],
        [DateTime(2027, 1, 20)],
      );
    });

    test('a moved payment is never lost or repeated by saved history', () {
      final rent = rule(1, 'Rent', -50000, 15);
      final due = DateTime(2027, 1, 15);
      List<DateTime> dates(RecurringPayment r) => [
        for (final e in recurringOccurrences(
          r,
          DateTime(2027, 1, 1),
          DateTime(2027, 1, 31),
          const {},
        ))
          e.date,
      ];
      final early = moved(rent, due, DateTime(2027, 1, 8));
      expect(
        dates(early.copyWith(frozenThrough: DateTime(2027, 1, 10))),
        isEmpty,
      );
      final late = moved(rent, due, DateTime(2027, 1, 25));
      expect(dates(late.copyWith(frozenThrough: DateTime(2027, 1, 20))), [
        DateTime(2027, 1, 25),
      ]);
    });

    test('one debt payment can be moved and still counts once', () {
      Debt moving(DateTime to, {List<DebtRepayment> paid = const []}) => Debt(
        id: 1,
        name: 'Loan',
        originalBalanceCents: 30000,
        defaultPaymentCents: 10000,
        paymentStartDate: DateTime(2027, 1, 20),
        repayments: paid,
        movedDates: {DateTime(2027, 1, 20): to},
      );
      List<DateTime> dates(Debt d) => [
        for (final p in plannedDebtPayments(d, today)) p.date,
      ];
      expect(dates(moving(DateTime(2027, 1, 9))), [
        DateTime(2027, 1, 9),
        DateTime(2027, 2, 20),
        DateTime(2027, 3, 20),
      ]);
      expect(dates(moving(DateTime(2027, 2, 25))), [
        DateTime(2027, 2, 20),
        DateTime(2027, 2, 25),
        DateTime(2027, 3, 20),
      ]);
      final paid = moving(
        today,
        paid: [DebtRepayment(id: 1, date: today, amountCents: 10000)],
      );
      expect(dates(paid), [DateTime(2027, 2, 20), DateTime(2027, 3, 20)]);
    });

    FinanceInputs ticksApplied(
      FinanceInputs i, {
      List<BillTick> ticks = const [],
      Map<String, DateTime> manual = const {},
    }) => applyTicks(
      i,
      ticks: ticks,
      manual: manual,
      today: today,
      holidays: const {},
    );

    test('payments tick themselves, but manual ones wait', () {
      final i = inputs(
        recurring: [rule(1, 'Rent', -50000, 4), rule(2, 'Cleaner', -3000, 5)],
        debts: [loan(1, 'Loan')],
      );
      final manual = {
        'recurring|2': DateTime(2027, 1, 1),
        'debt|1': DateTime(2027, 1, 1),
      };
      List<BillItem> list(Map<String, DateTime> manual) => buildBills(
        inputs: i,
        ticks: const [],
        today: today,
        from: DateTime(2027, 1, 1),
        to: DateTime(2027, 1, 20),
        holidays: const {},
        manual: manual,
      );
      expect(
        {for (final b in list(const {})) b.name: b.done},
        // A debt is done once its payment is recorded.
        {'Rent': true, 'Cleaner': true, 'Loan': false},
      );
      expect(
        {for (final b in list(manual)) b.name: b.done},
        {'Rent': true, 'Cleaner': false, 'Loan': false},
      );
      // Money that has not gone yet is still counted as going. The balance was
      // checked today, so automatic payments are already out of it.
      int? tomorrow(FinanceInputs x) => month(x).days[1].closingBalanceCents;
      expect(tomorrow(ticksApplied(i)), 100000);
      expect(tomorrow(ticksApplied(i, manual: manual)), 100000 - 3000 - 10000);
      // A date before the payment became manual was already dealt with.
      expect(tomorrow(ticksApplied(i, manual: {'recurring|2': today})), 100000);
    });

    test('a one-off paid early counts on the day it was paid', () {
      final i = inputs(
        oneOffs: [
          OneOffTransaction(
            id: 4,
            date: DateTime(2027, 1, 15),
            name: 'Tyres',
            amountCents: -20000,
          ),
        ],
      );
      final checked = ticksApplied(
        i,
        ticks: [
          BillTick(
            kind: 'one_off',
            sourceId: 4,
            dueDate: DateTime(2027, 1, 15),
            paidOn: today,
          ),
        ],
      );
      expect(month(i).closingBalanceCents, 80000);
      expect(month(checked).closingBalanceCents, 100000);
    });

    test('the list and the forecast agree on every amount', () {
      final i = inputs(
        recurring: [
          rule(1, 'Rent', -60000, 15),
          rule(2, 'Wages', 200000, 22),
          moved(
            rule(3, 'Gym', -2000, 10),
            DateTime(2027, 1, 10),
            DateTime(2027, 1, 12),
          ),
        ],
        debts: [loan(1, 'Loan')],
        oneOffs: [
          OneOffTransaction(
            id: 1,
            date: DateTime(2027, 1, 20),
            name: 'Refund',
            amountCents: 4000,
          ),
        ],
      );
      final forecast = month(i);
      final list = buildBills(
        inputs: i,
        ticks: const [],
        today: today,
        from: addCalendarDays(today, 1),
        to: DateTime(2027, 2, 5),
        holidays: const {},
        income: true,
      );
      expect(
        list.fold<int>(0, (sum, b) => sum + b.amountCents),
        forecast.closingBalanceCents! - 100000,
      );
    });

    SafeToSpend safe(
      FinanceInputs i, {
      int keepBack = 0,
      FinanceInputs? saved,
    }) {
      ForecastProjection three(FinanceInputs x) => x.forecast(
        start: today,
        end: DateTime(2027, 4, 5),
        thresholdCents: 0,
        holidays: const {},
      );
      return safeToSpend(
        three(i),
        keepBack: keepBack,
        savings: saved == null ? null : three(saved),
      )!;
    }

    test('a high bill after payday lowers what is safe before it', () {
      // £600 spare now, £800 after payday, then a £400 bill.
      final result = safe(
        inputs(
          balance: 60000,
          recurring: [
            rule(1, 'Wages', 20000, 22, end: DateTime(2027, 1, 31)),
            rule(2, 'Bill', -40000, 28, end: DateTime(2027, 1, 31)),
          ],
        ),
      );
      expect(result.payday, DateTime(2027, 1, 22));
      expect(result.beforeCents, 60000);
      expect(result.cents, 40000);
      expect(result.heldForLater, 20000);
      expect(result.lowestDate, DateTime(2027, 1, 28));
    });

    test('bills after payday that wages cover hold nothing back', () {
      final result = safe(
        inputs(
          recurring: [
            rule(1, 'Rent', -60000, 15),
            rule(2, 'Interest', 100, 8),
            rule(3, 'Wages', 200000, 22),
            rule(4, 'Big bill', -100000, 28),
          ],
        ),
        keepBack: 10000,
      );
      expect(result.payday, DateTime(2027, 1, 22), reason: 'not the interest');
      expect(result.cents, 100000 + 100 - 60000 - 10000);
      expect(result.heldForLater, 0);
    });

    test('a shortfall shows how much is missing', () {
      final result = safe(
        inputs(balance: 10000, recurring: [rule(1, 'Rent', -60000, 15)]),
      );
      expect(result.cents, 0);
      expect(result.lowestCents, lessThan(0));
    });

    test('savings are not spending money', () {
      final result = safe(
        inputs(balance: 100000),
        saved: inputs(balance: 70000),
      );
      expect(result.cents, 30000);
      expect(result.savingsCents, 70000);
    });

    test('names suggest a category', () {
      expect(guessCategory('Rent', moneyIn: false).$1, 'Housing');
      expect(guessCategory('Car insurance', moneyIn: false).$1, 'Insurance');
      expect(guessCategory('Car loan', moneyIn: false).$1, 'Debt');
      expect(guessCategory("Sainsbury's", moneyIn: false).$1, 'Food');
      expect(guessCategory('Current', moneyIn: false).$1, 'Other');
      expect(guessCategory('Bonus', moneyIn: true).$1, 'Income');
    });
  });

  group('reminders', () {
    BillItem bill(String name, int cents, int d, {bool paid = false}) =>
        BillItem(
          kind: 'recurring',
          sourceId: 1,
          date: DateTime(2027, 1, d),
          name: name,
          amountCents: cents,
          category: 'Other',
          iconKey: 'repeat',
          paid: paid,
        );

    List<PlannedReminder> plan(ReminderOptions options, List<BillItem> bills) =>
        planReminders(
          options: options,
          bills: bills,
          income: const [],
          outlooks: const [],
          now: now,
          money: money,
          dateText: (d) => '${d.day}/${d.month}',
        );

    test('groups a day, skips paid bills and never plans the past', () {
      final list = plan(const ReminderOptions(bills: true), [
        bill('Old', -100, 6),
        bill('Rent', -85000, 10),
        bill('Phone', -2000, 10),
        bill('Paid one', -500, 12, paid: true),
      ]);
      expect(list.first.at, DateTime(2027, 1, 9, 9));
      expect(list.first.title, '2 bills due tomorrow, £870');
      expect(list.first.body, 'Rent £850, Phone £20');
      // The last one nudges the user to open the app before reminders run out.
      expect(list, hasLength(2));
      expect(list.last.title, 'Open BudgetMate');
      expect(list.first.toMap()['at'], '2027-01-09T09:00');
    });

    test('hidden details never reach the notification text', () {
      final list = plan(
        const ReminderOptions(bills: true, showDetails: false),
        [bill('Secret clinic', -5000, 10)],
      );
      expect(list.first.title, '1 bill due tomorrow');
      expect(list.first.body, isEmpty);
    });

    test('calendar entries hold only a name, on the right day', () {
      final entry = calendarEntries([
        MoneyEvent(DateTime(2027, 6, 1), 'Rent', -85000, 'recurring'),
        MoneyEvent(DateTime(2027, 6, 2), 'Check', 0, 'balance_anchor'),
      ]).single;
      expect(entry.toMap(), {
        'day': DateTime.utc(2027, 6, 1).millisecondsSinceEpoch,
        'title': 'Out: Rent',
        'moneyIn': false,
      });
    });
  });

  group('stored data', () {
    late Directory directory;
    late String path;
    setUp(() {
      directory = Directory.systemTemp.createTempSync('money_home_');
      path = '${directory.path}${Platform.pathSeparator}home.sqlite';
    });
    tearDown(() => directory.deleteSync(recursive: true));

    test('a version 10 database upgrades with everything intact', () async {
      var store = await LocalDatabase.openAtPath(path);
      store.addRecurring(rule(1, 'Rent', -85000, 1));
      store.close();
      final raw = sqlite3.open(path);
      raw
        ..execute('DROP TABLE bill_ticks')
        ..execute('DROP TABLE app_options')
        ..execute('DROP TABLE moved_payments')
        ..execute('PRAGMA user_version = 10')
        ..close();
      store = await LocalDatabase.openAtPath(path);
      addTearDown(store.close);
      expect(store.schemaVersion, currentDatabaseSchemaVersion);
      expect(store.verifyIntegrity(), 'ok');
      expect(store.recurringPayments().single.amountCents, -85000);
      store.setOption('reminders.bills', '1');
      expect(store.option('reminders.bills'), '1');
    });

    test(
      'a moved payment is stored, put back and survives 0.10 data',
      () async {
        var store = await LocalDatabase.openAtPath(path);
        store
          ..addRecurring(rule(1, 'Rent', -85000, 1))
          ..close();
        final raw = sqlite3.open(path);
        raw
          ..execute('DROP TABLE moved_payments')
          ..execute('PRAGMA user_version = 11')
          ..close();
        store = await LocalDatabase.openAtPath(path);
        addTearDown(store.close);
        expect(store.schemaVersion, currentDatabaseSchemaVersion);
        final id = store.recurringPayments().single.id!;
        final due = DateTime(2027, 2, 1), early = DateTime(2027, 1, 28);
        store.movePayment('recurring', id, due, early);
        expect(store.recurringPayments().single.movedDates, {due: early});
        // Ticked off even earlier: it counts on the day it was paid.
        final tick = BillTick(
          kind: 'recurring',
          sourceId: id,
          dueDate: due,
          paidOn: today,
        );
        store.tickBill(tick);
        expect(store.recurringPayments().single.movedDates, {due: today});
        store.untickBill('recurring', id, due);
        expect(store.recurringPayments().single.movedDates, {due: early});
        store.movePayment('recurring', id, due, null);
        expect(store.recurringPayments().single.movedDates, isEmpty);
      },
    );

    test('debt payments record themselves, once each', () async {
      final store = await LocalDatabase.openAtPath(path);
      addTearDown(store.close);
      final id = store.insertDebt(
        'Loan',
        100000,
        10000,
        paymentStartDate: DateTime(2026, 11, 20),
      );
      List<DateTime> paid() => [
        for (final p in store.debts().single.repayments) p.date,
      ];
      // Earlier payments may already be in the balance, so none are added.
      store.recordDueDebtPayments(DateTime(2027, 1, 6));
      expect(paid(), isEmpty);
      // The app was not opened for weeks: both payments are caught up.
      store.recordDueDebtPayments(DateTime(2027, 2, 25, 9));
      expect(paid(), [DateTime(2027, 1, 20), DateTime(2027, 2, 20)]);
      store.recordDueDebtPayments(DateTime(2027, 2, 25, 18));
      expect(paid(), hasLength(2));
      expect(
        debtOutstandingAt(store.debts().single, DateTime(2027, 2, 25)),
        80000,
      );

      // One the user removes does not come back.
      store.deleteRepaymentById(store.debts().single.repayments.last.id!);
      store.recordDueDebtPayments(DateTime(2027, 2, 26));
      expect(paid(), [DateTime(2027, 1, 20)]);

      // A manual debt waits.
      store.setManualPayment('debt', id, true, DateTime(2027, 2, 26));
      store.recordDueDebtPayments(DateTime(2027, 3, 21));
      expect(paid(), hasLength(1));
      store.setManualPayment('debt', id, false, DateTime(2027, 3, 21));
      store.recordDueDebtPayments(DateTime(2027, 4, 21));
      expect(paid(), [DateTime(2027, 1, 20), DateTime(2027, 4, 20)]);
    });

    test('a debt payment on another day leaves the next month alone', () async {
      final store = await LocalDatabase.openAtPath(path);
      addTearDown(store.close);
      store.insertDebt(
        'Loan',
        100000,
        10000,
        paymentStartDate: DateTime(2027, 1, 20),
      );
      store.recordDueDebtPayments(DateTime(2027, 1, 6));
      final due = DateTime(2027, 1, 20);
      void move(DateTime from, DateTime to, DateTime now) =>
          store.moveDebtPayment(
            store.debts().single,
            due: due,
            from: from,
            to: to,
            amountCents: 10000,
            now: now,
          );
      List<DateTime> paid() => [
        for (final p in store.debts().single.repayments) p.date,
      ];
      DateTime next(DateTime now) =>
          plannedDebtPayments(store.debts().single, now).first.date;

      // Paid early: recorded that day, and January is not taken twice.
      final early = DateTime(2027, 1, 12);
      move(due, early, early);
      expect(paid(), [early]);
      expect(next(early), DateTime(2027, 2, 20));
      store.recordDueDebtPayments(DateTime(2027, 1, 22));
      expect(paid(), [early]);

      // Corrected afterwards to a day that has been.
      move(early, DateTime(2027, 1, 21), DateTime(2027, 1, 22));
      expect(paid(), [DateTime(2027, 1, 21)]);
      expect(next(DateTime(2027, 1, 22)), DateTime(2027, 2, 20));

      // Put off: it records itself on the new day instead.
      final late = DateTime(2027, 1, 29);
      move(DateTime(2027, 1, 21), late, DateTime(2027, 1, 22));
      expect(paid(), isEmpty);
      expect(next(DateTime(2027, 1, 22)), late);
      store.recordDueDebtPayments(DateTime(2027, 1, 30));
      expect(paid(), [late]);
      expect(next(DateTime(2027, 1, 30)), DateTime(2027, 2, 20));
    });

    test('a manual payment counts on the day it is ticked', () async {
      final store = await LocalDatabase.openAtPath(path);
      addTearDown(store.close);
      final id = store.addRecurring(rule(1, 'Cleaner', -3000, 4));
      store
        ..setManualPayment('recurring', id, true, DateTime(2027, 1, 1))
        ..tickBill(
          BillTick(
            kind: 'recurring',
            sourceId: id,
            dueDate: DateTime(2027, 1, 4),
            paidOn: today,
          ),
        );
      expect(store.recurringPayments().single.movedDates, {
        DateTime(2027, 1, 4): today,
      });
    });

    test('backups carry ticks and kept pairs but not phone choices', () async {
      final store = await LocalDatabase.openAtPath(
        path,
        encryptionHexKey: 'ab' * 32,
      );
      addTearDown(store.close);
      final due = DateTime(2027, 1, 15);
      store
        ..tickBill(
          BillTick(kind: 'recurring', sourceId: 3, dueDate: due, paidOn: today),
        )
        ..addRecurring(rule(3, 'Rent', -85000, 1))
        ..movePayment(
          'recurring',
          1,
          DateTime(2027, 2, 1),
          DateTime(2027, 1, 30),
        )
        ..setManualPayment('recurring', 1, true, today)
        ..keepDuplicate('a|b')
        ..setOption('phone_calendar', '1');
      final copy = '${directory.path}${Platform.pathSeparator}copy.sqlite';
      const passphrase = 'a long test passphrase';
      await store.exportPortableCopy(copy, passphrase);
      store
        ..clearFinancialData()
        ..setOption('phone_calendar', '0');
      expect(store.billTicks(), isEmpty);
      expect(store.keptDuplicates(), isEmpty);
      store.restoreFromBackup(copy, passphrase: passphrase);
      expect(store.billTicks().single.dueDate, due);
      expect(store.keptDuplicates(), {'a|b'});
      expect(store.manualPayments(), {'recurring|1': today});
      expect(store.recurringPayments().single.movedDates, {
        DateTime(2027, 2, 1): DateTime(2027, 1, 30),
      });
      expect(store.option('phone_calendar'), '0');
    });

    test('removing a duplicate undoes its effect on today', () async {
      final store = await LocalDatabase.openAtPath(path);
      addTearDown(store.close);
      store
        ..addAnchor(
          BalanceAnchor(date: DateTime(2026, 12, 20), totalCents: 100000),
        )
        ..addRecurring(rule(1, 'Gym', -2000, 2))
        ..addRecurring(rule(2, 'Gym', -2000, 2));
      int? balance() => projectForecast(
        start: today,
        end: today,
        asOf: today,
        thresholdCents: 0,
        anchors: store.anchors(),
        recurring: store.recurringPayments(),
        oneOffs: const [],
        debts: const [],
        paymentOccurrences: store.paymentOccurrences(),
        holidays: const {},
      ).closingBalanceCents;
      expect(balance(), 96000);
      final copy = store.recurringPayments().last;
      PaymentOccurrence past(DateTime date) => PaymentOccurrence(
        recurringPaymentId: copy.id,
        date: date,
        name: copy.name,
        amountCents: copy.amountCents,
      );
      store.deleteDuplicateRecurring(copy, [
        past(DateTime(2026, 12, 2)),
        past(DateTime(2027, 1, 2)),
      ], DateTime(2027, 1, 5));
      expect(balance(), 98000);
      // History behind the last balance check is kept.
      expect(store.paymentOccurrences().single.date, DateTime(2026, 12, 2));
    });
  });

  group('screens', () {
    late Directory directory;
    late LocalDatabase store;
    final date = day(DateTime.now());

    setUp(() async {
      directory = Directory.systemTemp.createTempSync('money_home_ui_');
      store = await LocalDatabase.openAtPath(
        '${directory.path}${Platform.pathSeparator}ui.sqlite',
      );
      store
        ..setOnboardingComplete(true)
        ..addAnchor(BalanceAnchor(date: date, totalCents: 100000));
    });
    tearDown(() {
      store.close();
      directory.deleteSync(recursive: true);
    });

    Future<void> open(WidgetTester tester, {double scale = 1}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester, String name, String amount) async {
      await tester.enterText(
        find.byKey(const ValueKey('field-What for?')),
        name,
      );
      await tester.enterText(
        find.byKey(const ValueKey('field-amount')),
        amount,
      );
      await tester.pump();
    }

    /// Switches from a one-off to a monthly payment and saves it.
    Future<void> monthly(WidgetTester tester) async {
      await tapVisible(tester, find.text('How often'));
      await tapVisible(tester, find.text('Every month'));
      await tapVisible(tester, find.text('Save payment'));
    }

    Future<void> openMore(WidgetTester tester, String choice) async {
      await tester.tap(find.text('More').last);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(choice).last);
    }

    testWidgets('a bill added from Home appears and can be ticked off', (
      tester,
    ) async {
      // Keeps its date even on a bank holiday, so it is always due today.
      store.addRecurring(
        RecurringPayment(
          name: 'Bins',
          amountCents: -100,
          frequency: 'weekly',
          startDate: date,
        ),
      );
      await open(tester);
      expect(find.text('Safe to spend'), findsOneWidget);
      expect(find.text('£1,000'), findsWidgets);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await fill(tester, 'Rent', '400');
      await monthly(tester);
      final saved = store.recurringPayments().last;
      expect(saved.category, 'Housing');
      expect(saved.dueDay, date.day);
      expect(saved.startDate, date);

      expect(find.text('Money in and out'), findsOneWidget);
      expect(find.text('£400'), findsWidgets);
      // Due today, so it is already ticked. Tapping offers another date.
      Checkbox box() => tester.widget<Checkbox>(find.byType(Checkbox).first);
      expect(box().value, isTrue);
      await tapVisible(tester, find.byType(Checkbox).first);
      expect(find.text('Change this date only'), findsOneWidget);
      await tester.tap(find.text('Make it manual'));
      await tester.pumpAndSettle();
      expect(box().value, isFalse);
      await tapVisible(tester, find.byType(Checkbox).first);
      expect(store.billTicks(), hasLength(1));
      expect(box().value, isTrue);
      await tapVisible(tester, find.byType(Checkbox).first);
      expect(store.billTicks(), isEmpty);
    });

    testWidgets('the list shows everything and one date can be changed', (
      tester,
    ) async {
      final due = addCalendarDays(date, 10);
      store
        ..addRecurring(
          RecurringPayment(
            name: 'Rent',
            amountCents: -40000,
            frequency: 'every_4_weeks',
            startDate: due,
          ),
        )
        ..addRecurring(
          RecurringPayment(
            name: 'Wages',
            amountCents: 150000,
            frequency: 'every_4_weeks',
            startDate: addCalendarDays(date, 7),
          ),
        );
      await open(tester);
      expect(find.text('Spare after payday'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Wages'), findsOneWidget);
      await tapVisible(tester, find.textContaining('Show everything'));
      expect(find.text('Rent'), findsAtLeastNWidgets(3));
      await tapVisible(tester, find.text('In'));
      expect(find.text('Rent'), findsNothing);
      await tapVisible(tester, find.text('Out'));
      expect(find.text('Wages'), findsNothing);

      await tapVisible(tester, find.text('Rent').first);
      await tester.tap(find.text('Change this date only'));
      await tester.pumpAndSettle();
      final target = addCalendarDays(due, due.day > 1 ? -1 : 1);
      await tester.tap(find.text('${target.day}').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(store.recurringPayments().first.movedDates, {due: target});
      expect(find.textContaining('Moved from'), findsOneWidget);

      await tapVisible(tester, find.text('Rent').first);
      await tester.tap(find.textContaining('Put back to'));
      await tester.pumpAndSettle();
      expect(store.recurringPayments().first.movedDates, isEmpty);
    });

    testWidgets('a payment can be set to manual when it is added', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await fill(tester, 'Cleaner', '30');
      await tapVisible(tester, find.text('Automatic'));
      await tapVisible(tester, find.text('Save'));
      final id = store.oneOffs().single.id;
      expect(store.manualPayments().keys, ['one_off|$id']);
      expect(find.text('Manual'), findsOneWidget);
    });

    testWidgets('a debt due today is recorded when the app opens', (
      tester,
    ) async {
      store.insertDebt('Car loan', 50000, 10000, paymentStartDate: date);
      await open(tester);
      expect(store.debts().single.repayments, hasLength(1));
      await tapVisible(tester, find.text('Car loan').first);
      expect(find.text('Change this date only'), findsOneWidget);
      await tester.tap(find.text('It was not paid'));
      await tester.pumpAndSettle();
      expect(store.debts().single.repayments, isEmpty);
    });

    testWidgets('recording a payment by hand can stand in for the usual one', (
      tester,
    ) async {
      store.insertDebt(
        'Car loan',
        50000,
        10000,
        paymentStartDate: addCalendarDays(date, 4),
      );
      await open(tester);
      await tester.tap(find.text('Payments').last);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Record a debt payment'));
      await tester.tap(find.text('Save payment'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Is this the'), findsOneWidget);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      final debt = store.debts().single;
      expect(sameDay(debt.repayments.single.date, date), isTrue);
      expect(
        plannedDebtPayments(
          debt,
          date,
        ).first.date.isAfter(addCalendarDays(date, 20)),
        isTrue,
      );
    });

    testWidgets('a debt payment made early can be ticked and unticked', (
      tester,
    ) async {
      store.insertDebt(
        'Car loan',
        50000,
        10000,
        paymentStartDate: addCalendarDays(date, 3),
      );
      await open(tester);
      await tapVisible(tester, find.byType(Checkbox).first);
      expect(
        sameDay(store.debts().single.repayments.single.date, date),
        isTrue,
      );
      expect(plannedDebtPayments(store.debts().single, date), hasLength(4));
      await tapVisible(tester, find.byType(Checkbox).first);
      expect(store.debts().single.repayments, isEmpty);
      expect(store.debts().single.movedDates, isEmpty);
    });

    testWidgets('adding the same thing warns, and duplicates can be removed', (
      tester,
    ) async {
      store.addRecurring(
        RecurringPayment(
          name: 'Gym',
          amountCents: -2000,
          frequency: 'monthly',
          dueDay: 5,
          startDate: date,
        ),
      );
      await open(tester);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await fill(tester, 'gym', '20');
      await monthly(tester);
      expect(find.text('You may already have this'), findsOneWidget);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(store.recurringPayments(), hasLength(1));
      await tapVisible(tester, find.text('Save payment'));
      await tester.tap(find.text('Add anyway'));
      await tester.pumpAndSettle();
      expect(store.recurringPayments(), hasLength(2));

      await openMore(tester, 'Find duplicates');
      await tapVisible(tester, find.text('Remove this one').last);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(store.recurringPayments(), hasLength(1));
      expect(find.textContaining('No duplicates found'), findsOneWidget);
    });

    testWidgets('an overdrawn balance stays negative when edited', (
      tester,
    ) async {
      final id = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Bank',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      store.saveBalanceCheck(date, [
        BalanceAccountEntry(
          accountId: id,
          date: date,
          accountType: 'current',
          accountName: 'Bank',
          amountCents: -2550,
        ),
      ]);
      await open(tester);
      await tester.tap(find.text('Accounts').last);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Past balances'));
      await tapVisible(tester, find.text('−£25.50').last);
      await tapVisible(tester, find.text('Edit'));
      expect(find.widgetWithText(TextField, '-25.50'), findsOneWidget);
    });

    testWidgets('reminders and the phone calendar are set when turned on', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <String, Object?>{};
      const channel = MethodChannel('money_calendar/phone');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls[call.method] = call.arguments;
        return true;
      });
      try {
        store.addRecurring(
          RecurringPayment(
            name: 'Rent',
            amountCents: -85000,
            frequency: 'weekly',
            startDate: addCalendarDays(date, 3),
          ),
        );
        await open(tester);
        await openMore(tester, 'Reminders and calendar');
        await tapVisible(tester, find.text('Bills due'));
        final reminders = (calls['setReminders']! as Map)['items'] as List;
        expect((reminders.first as Map)['title'], startsWith('Rent due'));
        await tapVisible(tester, find.text('Show bills in my calendar'));
        await tapVisible(tester, find.text('Only on this phone'));
        final entries = (calls['setCalendar']! as Map)['items'] as List;
        expect(entries.length, greaterThan(50));
        expect((entries.first as Map)['title'], 'Out: Rent');

        // Later changes are passed on without being asked.
        calls.clear();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 3));
        expect(calls.keys, containsAll(['setReminders', 'setCalendar']));
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('bills can go in a shared calendar', (tester) async {
      const channel = MethodChannel('money_calendar/phone');
      final messenger = tester.binding.defaultBinaryMessenger;
      final sent = <Map<Object?, Object?>>[];
      var works = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'listCalendars') {
          return [
            {'account': 'me@gmail.com', 'owner': 'me@gmail.com', 'name': 'Me'},
            {'account': 'me@gmail.com', 'owner': 'b@group', 'name': 'Bills'},
          ];
        }
        if (call.method == 'setCalendar') {
          sent.add(call.arguments as Map<Object?, Object?>);
          return works;
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -85000,
          frequency: 'weekly',
          startDate: addCalendarDays(date, 3),
        ),
      );
      await open(tester);
      await openMore(tester, 'Reminders and calendar');

      // Saying no leaves everything as it was.
      await tapVisible(tester, find.text('Show bills in my calendar'));
      await tapVisible(tester, find.text('Bills'));
      await tapVisible(tester, find.text('Cancel'));
      expect(sent, isEmpty);
      expect(store.option('phone_calendar'), isNull);

      await tapVisible(tester, find.text('Show bills in my calendar'));
      await tapVisible(tester, find.text('Bills'));
      expect(find.textContaining('Everyone who can see'), findsOneWidget);
      await tapVisible(tester, find.text('Add my bills'));
      expect(sent.last['owner'], 'b@group');
      expect(sent.last.toString(), contains('Out: Rent'));
      expect(sent.last.toString(), isNot(contains('850')));
      expect(find.text('Bills'), findsOneWidget);

      // A calendar that cannot be used is not kept.
      works = false;
      await tapVisible(tester, find.text('Which calendar'));
      await tapVisible(tester, find.text('Me'));
      await tapVisible(tester, find.text('Add my bills'));
      expect(store.option('phone_calendar.target'), contains('b@group'));
      expect(find.textContaining('could not be updated'), findsWidgets);

      works = true;
      await tapVisible(tester, find.text('Update now'));
      expect(find.textContaining('or choose it again'), findsNothing);
      await tapVisible(tester, find.text('Show bills in my calendar'));
      expect(store.option('phone_calendar'), '0');
    });

    testWidgets('refused permission leaves reminders off', (tester) async {
      const channel = MethodChannel('money_calendar/phone');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await open(tester);
      await openMore(tester, 'Reminders and calendar');
      await tapVisible(tester, find.text('Bills due'));
      expect(store.option('reminders.bills'), isNull);
      expect(find.textContaining('Allow notifications'), findsOneWidget);
    });

    testWidgets('new screens hold together at double text size', (
      tester,
    ) async {
      for (final n in [1, 2]) {
        store.addRecurring(
          RecurringPayment(
            name: 'A payment with quite a long name',
            amountCents: -123456,
            frequency: 'weekly',
            startDate: addCalendarDays(date, n),
          ),
        );
      }
      await open(tester, scale: 2);
      await tester.drag(
        find.byKey(const Key('blocks-home')),
        const Offset(0, -900),
      );
      await tester.pumpAndSettle();
      for (final page in ['Find duplicates', 'Reminders and calendar']) {
        await openMore(tester, page);
        expect(tester.takeException(), isNull, reason: page);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('blocks-home')),
        const Offset(0, 2000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Home meets contrast and touch-size guidelines', (
      tester,
    ) async {
      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -40000,
          category: 'Housing',
          frequency: 'weekly',
          startDate: date,
        ),
      );
      for (final mode in ['light', 'dark']) {
        store.setThemeMode(mode);
        await tester.pumpWidget(const SizedBox.shrink());
        await open(tester);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    });
  });
}
