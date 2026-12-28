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
import 'package:money_calendar/finance/duplicate_finder.dart';
import 'package:money_calendar/finance/reminders.dart';
import 'package:money_calendar/layout_designs.dart';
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

    test('a bill paid early is taken off once, on the day it was paid', () {
      final i = inputs(recurring: [rule(1, 'Rent', -50000, 15)]);
      expect(month(i).closingBalanceCents, 50000);
      final tick = BillTick(
        kind: 'recurring',
        sourceId: 1,
        dueDate: DateTime(2027, 1, 15),
        paidOn: DateTime(2027, 1, 8),
      );
      final early = month(applyEarlyPayments(i, [tick]));
      expect(early.closingBalanceCents, 50000);
      expect(
        early.days
            .firstWhere((d) => d.date == DateTime(2027, 1, 8))
            .closingBalanceCents,
        50000,
      );
      // Paid today, then the balance was checked: it is already gone.
      final checked = applyEarlyPayments(i, [
        BillTick(
          kind: 'recurring',
          sourceId: 1,
          dueDate: DateTime(2027, 1, 15),
          paidOn: today,
        ),
      ]);
      expect(month(checked).closingBalanceCents, 100000);
    });

    test('ticking late does not move or repeat the payment', () {
      final i = inputs(recurring: [rule(1, 'Rent', -50000, 4)]);
      final late = applyEarlyPayments(i, [
        BillTick(
          kind: 'recurring',
          sourceId: 1,
          dueDate: DateTime(2027, 1, 4),
          paidOn: today,
        ),
      ]);
      expect(identical(late, i), isTrue);
    });

    test('safe to spend stops at payday and keeps some back', () {
      final forecast = month(
        inputs(
          recurring: [
            rule(1, 'Rent', -60000, 15),
            rule(2, 'Interest', 100, 8),
            rule(3, 'Wages', 200000, 22),
            rule(4, 'Big bill', -190000, 28),
          ],
        ),
      );
      final safe = safeToSpend(forecast, keepBack: 10000)!;
      expect(safe.until, DateTime(2027, 1, 22));
      expect(safe.cents, 100000 + 100 - 60000 - 10000);
      expect(safeToSpend(forecast, keepBack: 900000)!.cents, 0);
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
      expect(list.last.title, 'Open Money Calendar');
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

    test('calendar entries use the right day and can hide amounts', () {
      List<CalendarEntry> make(bool amounts) => calendarEntries(
        events: [
          MoneyEvent(DateTime(2027, 6, 1), 'Rent', -85000, 'recurring'),
          MoneyEvent(DateTime(2027, 6, 2), 'Check', 0, 'balance_anchor'),
        ],
        showAmounts: amounts,
        money: money,
        accountLabel: (_) => 'Joint',
      );
      final entry = make(true).single;
      expect(entry.title, 'Out: Rent £850');
      expect(entry.details, contains('From Joint'));
      expect(
        entry.toMap()['day'],
        DateTime.utc(2027, 6, 1).millisecondsSinceEpoch,
      );
      expect(make(false).single.title, 'Out: Rent');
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
        ..setLayoutStyle(colourBlocksLayoutId)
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

    Future<void> openMore(WidgetTester tester, String choice) async {
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.widgetWithText(ListTile, choice));
    }

    testWidgets('a bill added from Home appears and can be ticked off', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Safe to spend'), findsOneWidget);
      expect(find.text('£1,000'), findsWidgets);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Rent');
      await tester.enterText(find.byType(TextField).at(1), '400');
      await tapVisible(tester, find.text('Monthly'));
      await tapVisible(tester, find.text('Save'));
      final saved = store.recurringPayments().single;
      expect(saved.category, 'Housing');
      expect(saved.dueDay, date.day);
      expect(saved.startDate, date);

      expect(find.text('Bills to pay'), findsOneWidget);
      await tapVisible(tester, find.byType(Checkbox).first);
      expect(store.billTicks(), hasLength(1));
      await tapVisible(tester, find.byType(Checkbox).first);
      expect(store.billTicks(), isEmpty);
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
      await tester.enterText(find.byType(TextField).at(0), 'gym');
      await tester.enterText(find.byType(TextField).at(1), '20');
      await tapVisible(tester, find.text('Monthly'));
      await tapVisible(tester, find.text('Save'));
      expect(find.text('You may already have this'), findsOneWidget);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(store.recurringPayments(), hasLength(1));
      await tapVisible(tester, find.text('Save'));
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
      await openMore(tester, 'Activity');
      final entry = find.widgetWithIcon(ListTile, Icons.tune_rounded);
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tapVisible(tester, entry.first);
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
        await openMore(tester, 'Reminders & phone calendar');
        await tapVisible(tester, find.text('Bills due'));
        final reminders = (calls['setReminders']! as Map)['items'] as List;
        expect((reminders.first as Map)['title'], startsWith('Rent due'));
        await tapVisible(tester, find.text('Show bills in my phone calendar'));
        final entries = (calls['setCalendar']! as Map)['items'] as List;
        expect(entries.length, greaterThan(50));
        expect((entries.first as Map)['title'], 'Out: Rent £850');

        // Later changes are passed on without being asked.
        calls.clear();
        await tester.pageBack();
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

    testWidgets('refused permission leaves reminders off', (tester) async {
      const channel = MethodChannel('money_calendar/phone');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await open(tester);
      await openMore(tester, 'Reminders & phone calendar');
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
      for (final page in ['Find duplicates', 'Reminders & phone calendar']) {
        await openMore(tester, page);
        expect(tester.takeException(), isNull, reason: page);
        await tester.pageBack();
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
