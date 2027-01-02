import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/finance/plans.dart';
import 'package:money_calendar/finance/spending.dart';
import 'package:money_calendar/models.dart';

/// Walks through the app the way someone would use it.
void main() {
  late Directory directory;
  late LocalDatabase store;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final monthStart = DateTime(now.year, now.month, 1);

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('screens_');
    store = await LocalDatabase.openAtPath('${directory.path}/test.sqlite');
    store.setOnboardingComplete(true);
  });
  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> open(
    WidgetTester tester, {
    double scale = 1,
    Size size = const Size(390, 844),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    store.refreshFinancialSnapshot();
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.last);
    await tester.pumpAndSettle();
    await tester.tap(finder.last);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String text) =>
      tap(tester, find.text(text));
  Future<void> go(WidgetTester tester, String label) => tap(
    tester,
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  Future<void> goDebts(WidgetTester tester) async {
    await go(tester, 'Payments');
  }

  Future<void> back(WidgetTester tester) => tap(tester, find.byTooltip('Back'));
  Finder field(String label) => find.byKey(ValueKey('field-$label'));
  Finder dayCell(int n) =>
      find.byKey(ValueKey('calendar-day-${now.year}-${now.month}-$n'));
  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

  void addRent({DateTime? endDate}) => store.addRecurring(
    RecurringPayment(
      name: 'Rent',
      amountCents: -85000,
      category: 'Housing',
      iconKey: 'home',
      frequency: 'monthly',
      dueDay: 5,
      startDate: DateTime(now.year - 1, 1, 1),
      endDate: endDate,
      workingDayRule: 'next_working_day',
    ),
  );
  int addAccount(String name, {bool owed = false, int? debt}) =>
      store.insertBalanceAccount(
        FinanceAccount(
          name: name,
          accountType: owed ? 'loan' : 'current',
          accountKind: owed ? 'liability' : 'cash',
          linkedDebtId: debt,
        ),
      );
  int addLoan(String name) => store.insertDebt(
    name,
    100000,
    10000,
    // Far enough off that recording one by hand is clearly a new payment.
    paymentStartDate: addCalendarDays(today, 60),
  );

  test('data from a newer version is refused without being touched', () async {
    final path = '${directory.path}/newer.sqlite';
    final newer = await LocalDatabase.openAtPath(path);
    newer.db.execute('PRAGMA user_version = 9999');
    newer.close();
    final before = File(path).readAsBytesSync();
    await expectLater(
      LocalDatabase.openAtPath(path),
      throwsA(isA<NewerDatabaseException>()),
    );
    expect(File(path).readAsBytesSync(), before);
  });

  group('bottom bar', () {
    testWidgets('opens all five pages and survives quick taps', (tester) async {
      await open(tester);
      for (final label in ['Payments', 'Accounts', 'Calendar', 'Home']) {
        await tester.tap(find.text(label).last);
      }
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(selectedTab(tester), 4);
      expect(find.text('Activity'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Back goes to the month, then Home, before leaving the app', (
      tester,
    ) async {
      await open(tester);
      await go(tester, 'Calendar');
      await press(tester, 'Ahead');
      expect(find.text('Coming up'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Choose month'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(selectedTab(tester), 0);
    });

    test('Android manifest explicitly enables predictive Back callback', () {
      expect(
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains('android:enableOnBackInvokedCallback="true"'),
      );
    });
  });

  group('calendar', () {
    testWidgets('asks for a balance, then shows each day', (tester) async {
      await open(tester);
      await go(tester, 'Calendar');
      await press(tester, 'Add your balance');
      expect(find.text('Update balances'), findsOneWidget);
      expect(find.text('Add an account'), findsOneWidget);
      await back(tester);

      store
        ..addAnchor(
          BalanceAnchor(
            date: addCalendarDays(monthStart, -1),
            totalCents: 100000,
          ),
        )
        ..addOneOff(
          OneOffTransaction(
            date: DateTime(now.year, now.month, 15),
            name: 'Concert',
            amountCents: -4550,
          ),
        );
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await go(tester, 'Calendar');
      expect(
        find.descendant(of: dayCell(1), matching: find.text('1,000')),
        findsOneWidget,
      );
      // A day with nothing on it stays quiet until it is tapped.
      final quiet = find.descendant(
        of: dayCell(now.day == 14 ? 13 : 14),
        matching: find.text('1,000'),
      );
      expect(quiet, findsNothing);
      await tap(tester, dayCell(now.day == 14 ? 13 : 14));
      expect(quiet, findsOneWidget);
      expect(
        find.descendant(of: dayCell(15), matching: find.text('954.50')),
        findsOneWidget,
      );
      await tap(tester, dayCell(15));
      expect(find.text('Concert'), findsOneWidget);
      expect(find.text('Ends with £954.50'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              (w.properties.label ?? '').contains('Concert, Other, -£45.50'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a low day is marked with words as well as colour', (
      tester,
    ) async {
      store.addAnchor(BalanceAnchor(date: today, totalCents: 500));
      await open(tester);
      await go(tester, 'Calendar');
      expect(find.text('Under your £100 limit'), findsOneWidget);
    });

    testWidgets('every month shows the right number of days', (tester) async {
      await open(tester);
      await go(tester, 'Calendar');
      await tap(tester, find.byTooltip('Choose month'));
      await tap(tester, find.byTooltip('Next year'));
      await press(tester, 'Feb');
      final last = DateTime(now.year + 1, 3, 0).day;
      expect(
        find.byKey(ValueKey('calendar-day-${now.year + 1}-2-$last')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('calendar-day-${now.year + 1}-2-${last + 1}')),
        findsNothing,
      );
      await tap(tester, find.byTooltip('Next month'));
      expect(
        find.byKey(ValueKey('calendar-day-${now.year + 1}-3-31')),
        findsOneWidget,
      );
      await tap(tester, find.byTooltip('Today'));
      expect(dayCell(now.day), findsOneWidget);
    });

    testWidgets('a one-off is added to the tapped day, edited and deleted', (
      tester,
    ) async {
      await open(tester);
      await go(tester, 'Calendar');
      await tap(tester, dayCell(3));
      await press(tester, 'Add');
      await press(tester, 'Save');
      expect(find.text('Amount is required.'), findsOneWidget);
      expect(find.text('Say what it is for.'), findsOneWidget);
      await tester.enterText(field('amount'), '12.50');
      await tester.enterText(field('What for?'), 'Lunch');
      await press(tester, 'Save');
      expect(store.oneOffs().single.date, DateTime(now.year, now.month, 3));
      expect(store.oneOffs().single.amountCents, -1250);

      await press(tester, 'Lunch');
      await press(tester, 'Money in');
      await press(tester, 'Save');
      expect(store.oneOffs().single.amountCents, 1250);

      await press(tester, 'Lunch');
      await press(tester, 'Delete');
      expect(store.oneOffs(), isEmpty);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.oneOffs().single.name, 'Lunch');
      expect(tester.takeException(), isNull);
    });
  });

  group('recurring', () {
    testWidgets('the form is hidden until Add is pressed', (tester) async {
      await open(tester);
      await go(tester, 'Payments');
      expect(find.byType(TextField), findsNothing);
      await press(tester, 'Add payment');
      expect(find.text('New regular payment'), findsOneWidget);
      await press(tester, 'Save payment');
      expect(find.text('Amount is required.'), findsOneWidget);
      expect(find.text('Enter a name.'), findsOneWidget);
      expect(find.text('Choose the first payment date.'), findsOneWidget);
      await tester.enterText(field('amount'), '0');
      await press(tester, 'Save payment');
      expect(find.text('Amount must be greater than zero.'), findsOneWidget);
      expect(store.recurringPayments(), isEmpty);

      await tester.enterText(field('amount'), '850');
      await tester.enterText(field('Name'), 'Rent');
      await press(tester, 'Category');
      await press(tester, 'Housing');
      await press(tester, 'First payment');
      await press(tester, 'OK');
      expect(find.textContaining('Next dates: '), findsOneWidget);
      await press(tester, 'Save payment');
      final saved = store.recurringPayments().single;
      expect(saved.amountCents, -85000);
      expect(saved.category, 'Housing');
      expect(saved.iconKey, 'home');
      expect(saved.dueDay, now.day);
      expect(find.text('−£850'), findsOneWidget);
    });

    testWidgets('editing keeps the due day and past payments', (tester) async {
      addRent();
      await open(tester);
      await go(tester, 'Payments');
      await press(tester, 'Rent');
      expect(find.text('Every month, on the 5th'), findsOneWidget);
      await press(tester, 'Edit');
      await tester.enterText(field('amount'), '900');
      await press(tester, 'Save payment');
      final saved = store.recurringPayments().single;
      expect(saved.amountCents, -90000);
      expect(saved.dueDay, 5);
      expect(store.paymentOccurrences(), isNotEmpty);
      expect(
        store.paymentOccurrences().every((o) => o.amountCents == -85000),
        isTrue,
      );
      expect(find.text('£900'), findsWidgets);
    });

    testWidgets('pause, copy, delete and undo', (tester) async {
      addRent();
      await open(tester);
      await go(tester, 'Payments');
      await press(tester, 'Rent');
      await press(tester, 'Pause');
      expect(store.recurringPayments().single.active, isFalse);
      await press(tester, 'Resume');
      expect(store.recurringPayments().single.active, isTrue);
      await press(tester, 'Copy');
      await press(tester, 'Save payment');
      expect(
        store.recurringPayments().map((r) => r.name),
        containsAll(['Rent', 'Rent copy']),
      );
      await press(tester, 'Rent copy');
      await press(tester, 'Delete');
      expect(store.recurringPayments().single.name, 'Rent');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.recurringPayments(), hasLength(2));
    });

    testWidgets('an end date before the first payment is refused', (
      tester,
    ) async {
      addRent(endDate: DateTime(now.year - 2, 1, 1));
      await open(tester);
      await go(tester, 'Payments');
      await press(tester, 'Rent');
      await press(tester, 'Edit');
      await press(tester, 'Save payment');
      expect(find.text('This is before the first payment.'), findsOneWidget);
      await press(tester, 'Stops on');
      await press(tester, 'Never');
      await press(tester, 'Save payment');
      expect(store.recurringPayments().single.endDate, isNull);
    });

    testWidgets('leaving a half-filled form asks first', (tester) async {
      await open(tester);
      await go(tester, 'Payments');
      await press(tester, 'Add payment');
      await back(tester);
      expect(find.text('Discard unsaved changes?'), findsNothing);
      await press(tester, 'Add payment');
      await tester.enterText(field('Name'), 'Gym');
      await tester.pump();
      await back(tester);
      await press(tester, 'Keep editing');
      expect(find.text('Gym'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await press(tester, 'Discard');
      expect(find.text('New regular payment'), findsNothing);
      expect(store.recurringPayments(), isEmpty);
    });
  });

  group('accounts', () {
    testWidgets('a new account goes straight on to its balance', (
      tester,
    ) async {
      await open(tester);
      await go(tester, 'Accounts');
      expect(find.text('Update balances'), findsNothing);
      await press(tester, 'Add');
      await press(tester, 'Next: enter its balance');
      expect(find.text('Enter a name for the account.'), findsOneWidget);
      await tester.enterText(field('Name'), 'Bank');
      await press(tester, 'Next: enter its balance');
      final id = store.balanceAccounts().single.id;
      await press(tester, 'Save balances');
      expect(find.text('Balance is required.'), findsOneWidget);
      await tester.enterText(find.byKey(ValueKey('balance-$id')), '250');
      await press(tester, 'Save balances');
      expect(store.anchors().single.totalCents, 25000);
      expect(find.text('You have £250'), findsOneWidget);
      expect(find.text('£250'), findsWidgets);
      expect(find.text('Checked today'), findsOneWidget);
    });

    testWidgets('a past balance can be opened, edited and deleted', (
      tester,
    ) async {
      final id = addAccount('Bank');
      store.addAnchor(BalanceAnchor(date: monthStart, totalCents: 12345));
      await open(tester);
      await go(tester, 'Accounts');
      await press(tester, 'Past balances');
      await press(tester, '£123.45');
      await press(tester, 'Edit');
      expect(find.textContaining('one saved total of £123.45'), findsOneWidget);
      await tester.enterText(find.byKey(ValueKey('balance-$id')), '100');
      await press(tester, 'Save balances');
      if (now.day != 1) await press(tester, 'Replace');
      expect(store.anchors().single.totalCents, 10000);
      await press(tester, '£100');
      await press(tester, 'Delete');
      await press(tester, 'Delete');
      expect(store.anchors(), isEmpty);
    });

    testWidgets('an account can be edited and removed', (tester) async {
      addAccount('Bank');
      await open(tester);
      await go(tester, 'Accounts');
      await press(tester, 'Bank');
      await press(tester, 'Edit account');
      await tester.enterText(field('Name'), 'Savings pot');
      await press(tester, 'Save account');
      expect(store.balanceAccounts().single.name, 'Savings pot');
      // The saved message covers the bottom of the page for a moment.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await press(tester, 'Edit account');
      await press(tester, 'Remove account');
      await press(tester, 'Remove account');
      expect(store.balanceAccounts(), isEmpty);
    });
  });

  group('debts', () {
    testWidgets('add once, however fast Save is pressed', (tester) async {
      await open(tester);
      await goDebts(tester);
      expect(find.byType(TextField), findsNothing);
      await press(tester, 'Add debt');
      await press(tester, 'Save debt');
      expect(find.text('Each payment is required.'), findsOneWidget);
      await tester.enterText(field('amount'), '1000');
      await tester.enterText(field('Name'), 'Loan');
      await tester.enterText(field('Each payment'), '100');
      await tester.tap(find.text('Save debt'));
      await tester.tap(find.text('Save debt'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(store.debts(), hasLength(1));
      expect(find.text('1 of 10 payments made'), findsOneWidget);
    });

    testWidgets('usual and extra payments, history and undo', (tester) async {
      final id = addLoan('Loan');
      await open(tester);
      await goDebts(tester);
      await press(tester, 'Record a debt payment');
      expect(find.text('£900'), findsOneWidget);
      await press(tester, 'Save payment');
      await press(tester, 'Record a debt payment');
      await press(tester, 'Extra payment');
      await tester.enterText(field('amount'), '50');
      await tester.pump();
      expect(find.text('£850'), findsOneWidget);
      await press(tester, 'Save payment');
      expect(debtOutstandingAt(store.debts().single, now), 85000);

      await press(tester, 'Loan');
      await press(tester, 'What if I paid more?');
      expect(find.textContaining('sooner than'), findsOneWidget);
      await back(tester);
      expect(store.debts().single.paymentChanges, isEmpty);

      await press(tester, 'Payment history');
      await tap(tester, find.byTooltip('Delete payment'));
      await press(tester, 'Delete');
      expect(store.debts().single.repayments, hasLength(1));
      await back(tester);

      await press(tester, 'Change future payments');
      await tester.enterText(field('amount'), '200');
      await press(tester, 'Save');
      expect(store.debts().single.paymentChanges.single.paymentCents, 20000);

      // Wait for the saved message to go, as it sits over the last button.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await press(tester, 'Archive');
      await press(tester, 'Archive');
      expect(store.debts().single.active, isFalse);
      await press(tester, 'Reopen');
      expect(store.debts().single.active, isTrue);

      await press(tester, 'Delete debt');
      await press(tester, 'Delete');
      expect(store.debts(), isEmpty);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.debts().single.id, id);
      expect(tester.takeException(), isNull);
    });

    testWidgets('what is owed is entered in one place only', (tester) async {
      final linked = addLoan('Card');
      addLoan('Other');
      addAccount('Card account', owed: true, debt: linked);
      await open(tester);
      await goDebts(tester);
      await press(tester, 'Card');
      expect(find.text('Update what I owe'), findsNothing);
      expect(find.textContaining('Accounts, Update balances'), findsOneWidget);
      await back(tester);
      await press(tester, 'Other');
      await press(tester, 'Update what I owe');
      await tester.enterText(field('amount'), '700');
      await press(tester, 'Save');
      final other = store.debts().firstWhere((d) => d.name == 'Other');
      expect(debtOutstandingAt(other, now), 70000);
    });
  });

  group('more', () {
    testWidgets('activity can be searched and filtered', (tester) async {
      store
        ..addAnchor(BalanceAnchor(date: today, totalCents: 12345))
        ..addOneOff(
          OneOffTransaction(date: today, name: 'Shoes', amountCents: -4000),
        );
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Activity');
      expect(find.text('Shoes'), findsOneWidget);
      expect(find.text('Balance checked'), findsOneWidget);
      await press(tester, 'Filter');
      await press(tester, 'What');
      await press(tester, 'Balance checks');
      await press(tester, 'Show results');
      expect(find.text('Shoes'), findsNothing);
      expect(find.text('Filter (1)'), findsOneWidget);
      await press(tester, 'Filter (1)');
      await press(tester, 'Clear filters');
      await tester.enterText(
        find.byKey(const ValueKey('activity-search')),
        'sho',
      );
      await tester.pumpAndSettle();
      expect(find.text('Balance checked'), findsNothing);
      expect(find.text('Shoes'), findsOneWidget);
    });

    testWidgets('settings show a change straight away', (tester) async {
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Settings');
      await press(tester, 'Backups');
      await tap(tester, find.byType(Switch));
      expect(store.automaticBackupDays, 30);
      expect(find.text('Every 30 days, on this phone'), findsOneWidget);
      await back(tester);
      await press(tester, 'Currency and region');
      await press(tester, 'Low balance limit');
      await tester.enterText(field('amount'), '77');
      await press(tester, 'Save');
      expect(find.text('£77'), findsOneWidget);
      await back(tester);
      await press(tester, 'Look and text size');
      await press(tester, 'Light or dark');
      await press(tester, 'Light');
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light,
      );
      await back(tester);
      expect(find.text('Light, normal text'), findsOneWidget);
    });

    testWidgets('hiding from screenshots can be turned off', (tester) async {
      const channel = MethodChannel('money_calendar/privacy');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Settings');
      await press(tester, 'Lock and privacy');
      final toggle = find.widgetWithText(
        SwitchListTile,
        'Hide from screenshots',
      );
      await tester.runAsync(() async {
        tester.widget<SwitchListTile>(toggle).onChanged!(false);
        for (var i = 0; i < 100 && store.screenPrivacyEnabled; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pumpAndSettle();
      expect(store.screenPrivacyEnabled, isFalse);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    });

    testWidgets('reset is reachable and asks first', (tester) async {
      addRent();
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Settings');
      await press(tester, 'Import and export');
      await press(tester, 'Reset financial data');
      expect(find.text('Reset financial data?'), findsOneWidget);
      await press(tester, 'Cancel');
      expect(store.recurringPayments(), hasLength(1));
    });
  });

  group('new in 0.18', () {
    testWidgets('budgets are kept out of safe to spend', (tester) async {
      store
        ..setLowBalanceThresholdCents(0)
        ..addAnchor(BalanceAnchor(date: today, totalCents: 100000))
        ..setBudget('Food', 15000)
        ..addOneOff(
          OneOffTransaction(
            date: today,
            name: 'Shop',
            amountCents: -5000,
            category: 'Food',
          ),
        );
      await open(tester);
      expect(find.text('£900'), findsOneWidget);
      expect(find.text('£100 is kept for your budgets.'), findsOneWidget);
      await press(tester, '£900');
      expect(find.text('−£100'), findsOneWidget);
    });

    testWidgets('Activity counts regular payments and finds any month', (
      tester,
    ) async {
      final paid = DateTime(now.year, now.month - 2, 10);
      store
        ..addRecurring(
          RecurringPayment(
            name: 'Rent',
            amountCents: -85000,
            category: 'Housing',
            frequency: 'monthly',
            dueDay: 1,
            startDate: DateTime(now.year, now.month, 1),
          ),
        )
        ..addOneOff(
          OneOffTransaction(date: today, name: 'Shop', amountCents: -2500),
        )
        ..addOneOff(
          OneOffTransaction(date: paid, name: 'Sofa', amountCents: -30000),
        );
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Activity');
      expect(find.text('£875'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Everyday spending'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('activity-search')),
        'sofa',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 result'), findsOneWidget);
      expect(find.text('Sofa'), findsOneWidget);
      await back(tester);
      await go(tester, 'Payments');
      expect(find.text('£850'), findsWidgets);
    });

    testWidgets('a balance that differs can be recorded without moving it', (
      tester,
    ) async {
      final bank = addAccount('Bank');
      store.saveBalanceCheck(addCalendarDays(today, -10), [
        BalanceAccountEntry(
          accountId: bank,
          date: addCalendarDays(today, -10),
          accountType: 'current',
          accountName: 'Bank',
          amountCents: 50000,
        ),
      ]);
      await open(tester);
      expect(find.text('You last checked 10 days ago.'), findsOneWidget);
      await press(tester, 'Check your balance');
      await tester.enterText(find.byKey(ValueKey('balance-$bank')), '457');
      await tester.pumpAndSettle();
      expect(find.text('£43 less than expected'), findsOneWidget);
      await press(tester, 'Save balances');
      expect(find.text('What changed?'), findsOneWidget);
      await press(tester, 'Bank');
      expect(find.text('43.00'), findsOneWidget);
      await tester.enterText(field('What for?'), 'Shopping');
      await press(tester, 'Save');
      expect(find.text('Recorded'), findsOneWidget);
      final saved = store.oneOffs().single;
      expect((saved.amountCents, saved.accountId), (-4300, bank));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await press(tester, 'Done');
      expect(find.text('Check your balance'), findsNothing);
      expect(find.text('£457'), findsWidgets);
    });

    testWidgets('recent entries fill in all but the amount', (tester) async {
      store.addOneOff(
        OneOffTransaction(
          date: addCalendarDays(today, -3),
          name: 'Tesco',
          amountCents: -2000,
          category: 'Food',
        ),
      );
      await open(tester);
      await press(tester, 'Add');
      await press(tester, 'Tesco');
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Recent'), findsNothing);
      await tester.enterText(field('amount'), '12');
      await press(tester, 'Save');
      expect(store.oneOffs().last.category, 'Food');
      expect(store.oneOffs(), hasLength(2));
    });

    testWidgets('a price change is set, used and removed', (tester) async {
      addRent();
      await open(tester);
      await go(tester, 'Payments');
      await press(tester, 'Rent');
      await press(tester, 'Price change');
      await tester.enterText(field('amount'), '900');
      await press(tester, 'Save change');
      expect(find.text('Choose when it starts.'), findsOneWidget);
      await press(tester, 'Starts on');
      await press(tester, 'OK');
      await press(tester, 'Save change');
      final from = addCalendarDays(today, 1);
      expect(store.recurringPayments().single.priceChanges, {from: 90000});
      expect(find.text('£900'), findsWidgets);
      await press(tester, 'Price change');
      await press(tester, 'Remove');
      expect(store.recurringPayments().single.priceChanges, isEmpty);
    });

    testWidgets('editing a payment starts from its price now', (tester) async {
      addRent();
      final id = store.recurringPayments().single.id!;
      final later = addCalendarDays(today, 90);
      store
        ..setPriceChange(id, addCalendarDays(today, -40), 90000)
        ..setPriceChange(id, later, 95000);
      await open(tester);
      await go(tester, 'Payments');
      await press(tester, 'Rent');
      await press(tester, 'Edit');
      expect(find.text('900.00'), findsOneWidget);
      await tester.enterText(field('Name'), 'Flat');
      await press(tester, 'Save payment');
      final rent = store.recurringPayments().single;
      expect(rent.amountCents, -90000);
      expect(rent.priceChanges, {later: 95000});
    });

    testWidgets('budgets can run payday to payday', (tester) async {
      store.setBudget('Food', 10000);
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Budgets');
      await press(tester, 'Budgets run');
      await press(tester, 'Payday to payday');
      expect(store.budgetsByPayday, isFalse);
      store.addRecurring(
        RecurringPayment(
          name: 'Wages',
          amountCents: 200000,
          category: 'Income',
          frequency: 'every_4_weeks',
          startDate: addCalendarDays(today, -10),
        ),
      );
      await press(tester, 'Budgets run');
      await press(tester, 'Payday to payday');
      expect(store.budgetsByPayday, isTrue);
      expect(find.text('Left until payday'), findsOneWidget);
      expect(find.textContaining('17 days to go'), findsOneWidget);
    });

    testWidgets('a goal is added, changed and deleted', (tester) async {
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Savings goals');
      await press(tester, 'Add');
      await tester.enterText(field('amount'), '1200');
      await tester.enterText(field('Name'), 'Holiday');
      await tester.enterText(field('Saved so far'), '300');
      await press(tester, 'Save goal');
      expect(find.text('£900 to go.'), findsOneWidget);
      await press(tester, 'Holiday');
      await tester.enterText(field('Saved so far'), '1200');
      await press(tester, 'Save goal');
      expect(find.text('You’ve done it.'), findsOneWidget);
      await press(tester, 'Holiday');
      await press(tester, 'Delete');
      expect(store.goals(), isEmpty);
      await press(tester, 'Undo');
      expect(store.goals(), hasLength(1));
    });

    testWidgets('a plan tries out a house without touching real money', (
      tester,
    ) async {
      addRent();
      final loan = addLoan('Loan');
      addLoan('Card');
      store
        ..addRecurring(
          RecurringPayment(
            name: 'Wages',
            amountCents: 200000,
            frequency: 'monthly',
            dueDay: 1,
            startDate: DateTime(now.year - 1, 1, 1),
          ),
        )
        ..addAnchor(BalanceAnchor(date: today, totalCents: 100000));
      List<Object?> real() => [
        for (final table in [
          'recurring_payments',
          'debts',
          'one_off_transactions',
          'balance_anchors',
        ])
          store.db.select('SELECT * FROM $table').rows.toString(),
      ];
      final before = real();
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Plans');
      await press(tester, 'Add');
      await press(tester, 'Make plan');
      expect(find.text('Enter a name.'), findsOneWidget);
      await tester.enterText(field('Name'), 'House');
      await press(tester, 'Starts');
      await press(tester, 'OK');
      await press(tester, 'Make plan');
      // It starts from nothing until the real balance is asked for.
      expect(find.text('£0 on today'), findsOneWidget);
      await press(tester, 'Balance');
      await press(tester, 'My real balance');
      await press(tester, 'Save plan');
      expect(find.text('My real balance'), findsOneWidget);
      expect(find.text('£950 left each month'), findsNothing);
      await press(tester, 'Payments');
      await press(tester, 'Take out all debts');
      MoneyPlan plan() => MoneyPlan.decode(1, store.plans()[1]!)!;
      expect(plan().changes.keys, contains(planDebtKey(loan)));
      expect(find.textContaining('would still be owed'), findsOneWidget);
      Future<void> left(String text) async {
        await press(tester, 'Overview');
        expect(find.text(text), findsOneWidget);
        await press(tester, 'Payments');
      }

      await left('£1,150 left each month');
      await press(tester, 'Add a payment to this plan');
      await tester.enterText(field('amount'), '950');
      await tester.enterText(field('Name'), 'Mortgage');
      await press(tester, 'Day of the month');
      await press(tester, '17th');
      await press(tester, 'Save in this plan');
      expect(plan().added.single.dueDay, 17);
      expect(find.text('Every month on the 17th'), findsOneWidget);
      await left('£200 left each month');

      // Rent goes with its switch, then comes back at a new price.
      final keepRent = find.descendant(
        of: find.ancestor(of: find.text('Rent'), matching: find.byType(Row)),
        matching: find.byType(Switch),
      );
      await tap(tester, keepRent);
      await left('£1,050 left each month');
      await tap(tester, keepRent);
      await press(tester, 'Rent');
      await tester.enterText(field('amount'), '1100');
      await press(tester, 'Save in this plan');
      await left('£50 short each month');
      await press(tester, 'Mortgage');
      await press(tester, 'Remove');
      await left('£900 left each month');
      await press(tester, 'Switch everything off');
      expect(plan().changes, hasLength(4));
      await press(tester, 'Switch everything on');
      // The new price is kept when it is switched back on.
      expect(plan().changes, hasLength(1));

      // A payment can be added from a day in the calendar.
      await press(tester, 'Month');
      await tap(tester, find.byTooltip('Next month'));
      final next = DateTime(now.year, now.month + 1, 9);
      await tap(
        tester,
        find.byKey(ValueKey('calendar-day-${next.year}-${next.month}-9')),
      );
      await tap(tester, find.textContaining('Add a payment on 9'));
      await tester.enterText(field('amount'), '40');
      await tester.enterText(field('Name'), 'Window cleaner');
      await press(tester, 'Save in this plan');
      expect(plan().added.single.dueDay, 9);
      expect(find.text('You can spend'), findsOneWidget);
      await press(tester, 'Overview');
      await press(tester, 'Copy');
      expect(store.plans(), hasLength(2));
      await press(tester, 'Overview');
      await press(tester, 'Delete');
      expect(store.plans(), hasLength(1));
      await press(tester, 'Undo');
      expect(store.plans(), hasLength(2));
      expect(real(), before);
    });

    testWidgets('Home asks for a statement once interest is a month old', (
      tester,
    ) async {
      final id = addLoan('Card');
      store
        ..addAnchor(BalanceAnchor(date: today, totalCents: 100000))
        ..setDebtApr(id, 2490);
      store.setOption(
        'aprfrom:$id',
        addCalendarDays(today, -40).toIso8601String().substring(0, 10),
      );
      await open(tester);
      await press(tester, 'Check what you owe on Card');
      expect(find.textContaining('interest estimated since'), findsOneWidget);
      await press(tester, 'Update what I owe');
      await tester.enterText(field('amount'), '1010');
      await press(tester, 'Save');
      await back(tester);
      expect(find.text('Check what you owe on Card'), findsNothing);
    });
  });

  group('new in 0.17', () {
    testWidgets('payments and debts share a page, with a button each', (
      tester,
    ) async {
      addRent();
      addLoan('Loan');
      await open(tester);
      await go(tester, 'Payments');
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Loan'), findsOneWidget);
      // The filter comes before the heading of the same name.
      await tester.tap(find.text('Debts').first);
      await tester.pumpAndSettle();
      expect(find.text('Rent'), findsNothing);
      await press(tester, 'Regular');
      expect(find.text('Loan'), findsNothing);
      await press(tester, 'Add debt');
      expect(find.text('New debt'), findsOneWidget);
      await back(tester);
      await press(tester, 'Add payment');
      expect(find.text('New regular payment'), findsOneWidget);
      await back(tester);
      await go(tester, 'More');
      expect(find.text('Debts'), findsNothing);
    });

    testWidgets('the icon follows the name until one is picked', (
      tester,
    ) async {
      await open(tester);
      await go(tester, 'Payments');
      await press(tester, 'Add payment');
      await tester.enterText(field('Name'), 'Netflix');
      await tester.pumpAndSettle();
      expect(find.text('Subscriptions'), findsOneWidget);
      expect(find.text('TV streaming, matched for you'), findsOneWidget);
      await tester.enterText(field('Name'), 'Claude');
      await tester.pumpAndSettle();
      expect(find.text('AI, matched for you'), findsOneWidget);

      await press(tester, 'Icon');
      await tester.enterText(
        find.byKey(const ValueKey('icon-search')),
        'spotify',
      );
      await tester.pumpAndSettle();
      await press(tester, 'Music streaming');
      expect(find.text('Music streaming'), findsOneWidget);
      await tester.enterText(field('Name'), 'Family plan');
      await tester.enterText(field('amount'), '17.99');
      await press(tester, 'First payment');
      await press(tester, 'OK');
      await press(tester, 'Save payment');
      final saved = store.recurringPayments().single;
      expect((saved.iconKey, saved.category), ('music', 'Subscriptions'));

      await press(tester, 'Family plan');
      await press(tester, 'Edit');
      await press(tester, 'Icon');
      await press(tester, 'Match it for me');
      await press(tester, 'Save payment');
      expect(store.recurringPayments().single.iconKey, 'subscription');
    });
  });

  group('new in 0.16', () {
    testWidgets('one figure for safe to spend, with the sum behind it', (
      tester,
    ) async {
      store
        ..setLowBalanceThresholdCents(10000)
        ..addAnchor(BalanceAnchor(date: today, totalCents: 128400))
        ..addOneOff(
          OneOffTransaction(
            date: addCalendarDays(today, 2),
            name: 'Power',
            amountCents: -11400,
          ),
        );
      await open(tester);
      expect(find.text('£1,070'), findsOneWidget);
      await go(tester, 'Accounts');
      expect(find.text('£1,070'), findsOneWidget);
      await press(tester, 'How it’s worked out');
      for (final text in ['£1,284', '−£114', '£1,170', '−£100']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('£1,070'), findsNWidgets(2));
      await press(tester, 'Kept back');
      await tester.enterText(field('amount'), '0');
      await press(tester, 'Save');
      expect(find.text('£1,170'), findsNWidgets(3));
    });

    testWidgets('one payment can be changed, skipped and put back', (
      tester,
    ) async {
      final due = addCalendarDays(today, 3);
      store
        ..addAnchor(BalanceAnchor(date: today, totalCents: 100000))
        ..addRecurring(
          RecurringPayment(
            name: 'Power',
            amountCents: -9600,
            frequency: 'every_4_weeks',
            startDate: due,
          ),
        );
      Map<DateTime, int> changes() =>
          store.recurringPayments().single.changedAmounts;
      await open(tester);
      await press(tester, 'Power');
      await press(tester, 'Change this amount only');
      await tester.enterText(field('amount'), '104.50');
      await press(tester, 'Save');
      expect(changes(), {due: -10450});
      expect(find.text('£104.50'), findsOneWidget);
      await press(tester, 'Power');
      await press(tester, 'Skip this one');
      expect(changes(), {due: 0});
      expect(find.text('£104.50'), findsNothing);
      await press(tester, 'Undo');
      expect(changes(), {due: -10450});
      await go(tester, 'Payments');
      await press(tester, 'Power');
      expect(find.text('£104.50 instead of £96'), findsOneWidget);
      await press(tester, 'Put back');
      expect(changes(), isEmpty);
    });

    testWidgets('a budget is added, warns on Home and is removed', (
      tester,
    ) async {
      store
        ..addAnchor(BalanceAnchor(date: today, totalCents: 100000))
        ..addOneOff(
          OneOffTransaction(
            date: today,
            name: 'Shop',
            amountCents: -8500,
            category: 'Food',
          ),
        );
      await open(tester);
      await go(tester, 'More');
      await press(tester, 'Budgets');
      await press(tester, 'Add');
      await press(tester, 'Food');
      await tester.enterText(field('amount'), '80');
      await press(tester, 'Save');
      expect(find.text('£5 over'), findsOneWidget);
      await back(tester);
      await go(tester, 'Home');
      await press(tester, 'Food is £5 over');
      await press(tester, 'Food');
      expect(find.text('Shop'), findsOneWidget);
      await press(tester, 'Change limit');
      await press(tester, 'Remove');
      expect(store.budgets(), isEmpty);
    });

    testWidgets('an interest rate changes the payoff date and saving', (
      tester,
    ) async {
      store.insertDebt(
        'Card',
        200000,
        10000,
        paymentStartDate: addCalendarDays(today, 10),
      );
      final before = projectDebt(store.debts().single, now).payoffDate!;
      await open(tester);
      await goDebts(tester);
      await press(tester, 'Card');
      await press(tester, 'Edit debt');
      await tester.enterText(field('Interest rate (APR)'), 'lots');
      await press(tester, 'Save debt');
      expect(find.text('Enter a rate such as 19.9.'), findsOneWidget);
      await tester.enterText(field('Interest rate (APR)'), '24.9');
      await press(tester, 'Save debt');
      final debt = store.debts().single;
      expect(debt.aprBasisPoints, 2490);
      expect(projectDebt(debt, now).payoffDate!.isAfter(before), isTrue);
      await press(tester, 'What if I paid more?');
      expect(find.text('Interest you would save'), findsOneWidget);
    });

    testWidgets('Home asks for a copy off the phone until told not to', (
      tester,
    ) async {
      store.addAnchor(BalanceAnchor(date: today, totalCents: 100000));
      await open(tester);
      await press(tester, 'Your data is only on this phone');
      expect(find.text('Save a copy to keep'), findsOneWidget);
      await press(tester, 'Remind me to save a copy');
      await back(tester);
      await back(tester);
      expect(find.text('Your data is only on this phone'), findsNothing);
    });
  });

  /// Opens every page and calls [check] on each.
  Future<void> visitAll(
    WidgetTester tester,
    Future<void> Function(String page) check,
  ) async {
    await check('home');
    await go(tester, 'Calendar');
    await check('calendar');
    await press(tester, 'Ahead');
    await check('ahead');
    await press(tester, 'Add');
    await check('one-off');
    await back(tester);
    await go(tester, 'Payments');
    await check('payments');
    await press(tester, 'Add payment');
    await press(tester, 'Icon');
    await check('icons');
    await back(tester);
    await press(tester, 'More options');
    // Back to the top, so no button is half scrolled away.
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, 1500),
    );
    await tester.pumpAndSettle();
    await check('recurring form');
    await back(tester);
    await press(tester, 'Rent');
    await check('recurring payment');
    await back(tester);
    await go(tester, 'Accounts');
    await check('accounts');
    await press(tester, 'How it’s worked out');
    await check('safe to spend');
    await back(tester);
    await press(tester, 'Main current account');
    await check('account');
    await back(tester);
    for (final page in ['Add', 'Update balances', 'Past balances']) {
      await press(tester, page);
      await check(page);
      await back(tester);
    }
    await go(tester, 'Payments');
    await press(tester, 'Debts');
    for (final page in ['Add debt', 'Record a debt payment']) {
      await press(tester, page);
      await check(page);
      await back(tester);
    }
    await press(tester, 'Loan');
    await check('debt');
    for (final page in [
      'What if I paid more?',
      'Change future payments',
      'Payment history',
      'Update what I owe',
      'Edit debt',
    ]) {
      await press(tester, page);
      await check(page);
      await back(tester);
    }
    await back(tester);
    await go(tester, 'Payments');
    await press(tester, 'Rent');
    await press(tester, 'Price change');
    await check('price change');
    await back(tester);
    await back(tester);
    await go(tester, 'Home');
    await press(tester, 'Add');
    await check('one-off');
    await back(tester);
    await go(tester, 'More');
    await press(tester, 'Budgets');
    await press(tester, 'Food');
    await check('budget');
    await back(tester);
    await back(tester);
    await press(tester, 'Savings goals');
    await press(tester, 'Add');
    await check('goal form');
    await back(tester);
    await back(tester);
    await press(tester, 'Plans');
    await press(tester, 'Add');
    await check('plan form');
    await back(tester);
    await press(tester, 'House');
    await check('plan month');
    await press(tester, 'Payments');
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, 1500),
    );
    await tester.pumpAndSettle();
    await check('plan payments');
    for (final item in ['Add a payment to this plan', 'Rent', 'Loan']) {
      await press(tester, item);
      await check('plan: $item');
      await back(tester);
    }
    await press(tester, 'Overview');
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, 1500),
    );
    await tester.pumpAndSettle();
    await check('plan overview');
    await press(tester, 'Copy');
    await check('copied plan');
    await back(tester);
    await back(tester);
    await check('more');
    for (final page in [
      'Activity',
      'Budgets',
      'Savings goals',
      'Plans',
      'Reminders and calendar',
      'Widgets',
      'Find duplicates',
      'Help',
    ]) {
      await press(tester, page);
      await check(page);
      await back(tester);
    }
    await press(tester, 'Settings');
    await check('settings');
    for (final page in [
      'Look and text size',
      'Currency and region',
      'Lock and privacy',
      'Backups',
      'Import and export',
      'Connections',
      'App updates',
    ]) {
      await press(tester, page);
      await check(page);
      await back(tester);
    }
    await back(tester);
  }

  void seedEverything() {
    final bank = addAccount('Main current account');
    addRent();
    addLoan('Loan');
    store
      ..setDebtApr(store.debts().single.id!, 1990)
      ..setBudget('Food', 7000)
      ..setBudget('Transport', 5000)
      ..setGoal(
        1,
        SavingsGoal(
          name: 'Holiday',
          targetCents: 100000,
          by: addCalendarDays(today, 200),
        ).encode(),
      )
      ..setPlan(
        1,
        MoneyPlan(
          name: 'House',
          start: addCalendarDays(today, 400),
          changes: {
            planDebtKey(store.debts().single.id!): const PlanChange(
              stops: PlanDate.start(),
            ),
          },
          added: const [PlanPayment(name: 'Mortgage', amountCents: -95000)],
        ).encode(),
      )
      ..setPaymentAmount(
        store.recurringPayments().single.id!,
        addCalendarDays(today, 5),
        0,
      )
      ..insertRepayment(store.debts().single.id!, today, 10000)
      ..addOneOff(
        OneOffTransaction(date: today, name: 'Weekly shop', amountCents: -6420),
      )
      ..saveBalanceCheck(monthStart, [
        BalanceAccountEntry(
          accountId: bank,
          date: monthStart,
          accountType: 'current',
          accountName: 'Main current account',
          amountCents: 123456,
        ),
      ]);
  }

  testWidgets('every page fits a small phone, even with very large text', (
    tester,
  ) async {
    seedEverything();
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, scale: scale, size: const Size(360, 700));
      await visitAll(tester, (page) async {
        expect(tester.takeException(), isNull, reason: '$page at $scale');
      });
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  for (final mode in ['light', 'dark']) {
    testWidgets('every page is readable and easy to tap in $mode', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      seedEverything();
      store.setThemeMode(mode);
      await open(tester);
      await visitAll(tester, (page) async {
        for (final guideline in [
          androidTapTargetGuideline,
          labeledTapTargetGuideline,
          textContrastGuideline,
        ]) {
          await expectLater(
            tester,
            meetsGuideline(guideline),
            reason: '$page in $mode',
          );
        }
      });
      semantics.dispose();
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  testWidgets('appearance changes do not reload the finances', (tester) async {
    await open(tester);
    final loads = store.financialSnapshotLoadCountForTesting;
    store.setThemeMode('light');
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();
    expect(store.financialSnapshotLoadCountForTesting, loads);
  });
}
