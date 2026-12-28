import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/finance/account_outlook.dart';
import 'package:money_calendar/layout_designs.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/models.dart';
import 'package:sqlite3/sqlite3.dart';

FinanceAccount account(int id, String name, String owner) => FinanceAccount(
  id: id,
  name: name,
  owner: owner,
  accountType: 'current',
  accountKind: 'cash',
);

BalanceAccountEntry entry(int id, DateTime date, int cents) =>
    BalanceAccountEntry(
      accountId: id,
      date: date,
      accountType: 'current',
      accountName: 'Account $id',
      amountCents: cents,
    );

RecurringPayment monthly(String name, int cents, int dueDay, int? accountId) =>
    RecurringPayment(
      name: name,
      amountCents: cents,
      frequency: 'monthly',
      dueDay: dueDay,
      startDate: DateTime(2026, 1, 1),
      accountId: accountId,
    );

void main() {
  group('sums', () {
    final today = DateTime(2027, 1, 6);
    final through = DateTime(2027, 2, 5);

    AccountOutlook check(
      int id, {
      required List<BalanceAccountEntry> entries,
      required List<RecurringPayment> recurring,
      List<Debt> debts = const [],
      List<OneOffTransaction> oneOffs = const [],
    }) => accountOutlook(
      account: account(id, 'Account', 'Me'),
      inputs: FinanceInputs(
        anchors: const [],
        recurring: recurring,
        oneOffs: oneOffs,
        debts: debts,
        occurrences: const [],
      ),
      entries: entries,
      today: today,
      through: through,
      holidays: const {},
    );

    test('money in one account never hides a shortfall in another', () {
      final entries = [entry(1, today, 500000), entry(2, today, 10000)];
      final recurring = [
        monthly('Wages', 200000, 22, 1),
        monthly('Rent', -85000, 18, 2),
        monthly('Not chosen', -99999, 10, null),
      ];
      final mine = check(1, entries: entries, recurring: recurring);
      expect(mine.isShort, isFalse);
      expect(mine.lowestCents, 500000);
      expect(mine.moneyInCents, 200000);

      final joint = check(2, entries: entries, recurring: recurring);
      expect(joint.balanceTodayCents, 10000);
      expect(joint.isShort, isTrue);
      expect(joint.shortByCents, 75000);
      expect(joint.firstShortDate, DateTime(2027, 1, 18));
      expect(joint.moneyOutCents, 85000);
    });

    test('money arriving after a bill does not rescue it', () {
      final result = check(
        1,
        entries: [entry(1, today, 5000)],
        recurring: [
          monthly('Bill', -9000, 12, 1),
          monthly('Wages', 200000, 22, 1),
        ],
      );
      expect(result.isShort, isTrue);
      expect(result.shortByCents, 4000);
      expect(result.firstShortDate, DateTime(2027, 1, 12));
    });

    test('debts and one-offs count only for their own account', () {
      final debt = Debt(
        id: 1,
        name: 'Loan',
        originalBalanceCents: 100000,
        defaultPaymentCents: 10000,
        paymentStartDate: DateTime(2027, 1, 10),
        paymentAccountId: 2,
      );
      final gift = OneOffTransaction(
        date: DateTime(2027, 1, 9),
        name: 'Gift',
        amountCents: -3000,
        accountId: 1,
      );
      final entries = [entry(1, today, 20000), entry(2, today, 20000)];
      expect(
        check(
          1,
          entries: entries,
          recurring: const [],
          debts: [debt],
          oneOffs: [gift],
        ).lowestCents,
        17000,
      );
      expect(
        check(
          2,
          entries: entries,
          recurring: const [],
          debts: [debt],
          oneOffs: [gift],
        ).lowestCents,
        10000,
      );
    });

    test('money is moved from the right account', () {
      AccountOutlook outlook(int id, String type, int lowest) => AccountOutlook(
        account: FinanceAccount(
          id: id,
          name: 'A$id',
          accountType: type,
          accountKind: 'cash',
        ),
        balanceTodayCents: 0,
        lowestCents: lowest,
        lowestDate: today,
        firstShortDate: lowest < 0 ? DateTime(2027, 1, 10) : null,
        moneyInCents: 0,
        moneyOutCents: 0,
        through: through,
      );
      String plan(List<AccountOutlook> all) => [
        for (final m in suggestMoves(all, today))
          '${m.from.name}>${m.to.name} ${m.cents}',
      ].join(', ');
      final bills = outlook(1, 'current', -20000);
      // Everyday money before savings, even when savings hold more.
      expect(
        plan([
          bills,
          outlook(2, 'savings', 90000),
          outlook(3, 'current', 30000),
        ]),
        'A3>A1 20000',
      );
      // One account that covers it all before splitting it.
      expect(
        plan([
          bills,
          outlook(2, 'savings', 90000),
          outlook(3, 'current', 5000),
        ]),
        'A2>A1 20000',
      );
      expect(
        plan([bills, outlook(2, 'savings', 9000), outlook(3, 'current', 5000)]),
        'A3>A1 5000, A2>A1 9000',
      );
      // The same spare money is not offered twice.
      expect(
        plan([
          bills,
          outlook(4, 'current', -20000),
          outlook(3, 'current', 30000),
        ]),
        'A3>A1 20000, A3>A4 10000',
      );
      expect(suggestMoves([bills, outlook(2, 'current', 0)], today), isEmpty);
      expect(
        suggestMoves([bills, outlook(3, 'current', 30000)], today).single.by,
        DateTime(2027, 1, 9),
      );
    });

    test('an account without a balance is unknown, not short', () {
      final result = check(
        3,
        entries: [entry(1, today, 100)],
        recurring: [monthly('Bill', -5000, 12, 3)],
      );
      expect(result.isKnown, isFalse);
      expect(result.isShort, isFalse);
    });

    test('a person is only totalled from checks covering all accounts', () {
      final inputs = const FinanceInputs(
        anchors: [],
        recurring: [],
        oneOffs: [],
        debts: [],
        occurrences: [],
      );
      final scoped = inputs.forAccounts(
        {1, 2},
        [
          entry(1, DateTime(2027, 1, 1), 100),
          entry(2, DateTime(2027, 1, 1), 200),
          entry(1, DateTime(2027, 1, 5), 900),
        ],
      );
      expect(scoped.anchors.single.totalCents, 300);
    });

    test('people come first, then their accounts when they have several', () {
      final scopes = accountScopes([
        account(1, 'Barclays', 'Me'),
        account(2, 'Savings', 'me'),
        account(3, 'Monzo', 'Partner'),
        account(4, 'Old pot', ''),
        const FinanceAccount(
          id: 5,
          name: 'Card',
          accountType: 'credit_card',
          accountKind: 'liability',
        ),
      ]);
      expect(scopes.map((s) => s.label), [
        'Me',
        'Me • Barclays',
        'me • Savings',
        'Partner',
        'Old pot',
      ]);
      expect(scopes.first.accountIds, {1, 2});
    });
  });

  group('stored data', () {
    late Directory directory;
    late String path;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('money_accounts_');
      path = '${directory.path}${Platform.pathSeparator}accounts.sqlite';
    });
    tearDown(() => directory.deleteSync(recursive: true));

    test('a version 9 database upgrades with everything intact', () async {
      var store = await LocalDatabase.openAtPath(path);
      final accountId = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Barclays',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      final today = DateTime.now();
      store
        ..saveBalanceCheck(today, [entry(accountId, today, 12345)])
        ..addRecurring(monthly('Rent', -85000, 1, null))
        ..insertDebt('Loan', 5000, 100, paymentStartDate: today);
      store.close();

      final raw = sqlite3.open(path);
      for (final (table, column) in const [
        ('recurring_payments', 'account_id'),
        ('payment_occurrences', 'account_id'),
        ('balance_accounts', 'owner'),
        ('debts', 'payment_account_id'),
      ]) {
        for (final action in const ['insert', 'update', 'delete']) {
          raw.execute('DROP TRIGGER IF EXISTS sync_${table}_$action');
        }
        raw.execute('ALTER TABLE $table DROP COLUMN $column');
      }
      raw
        ..execute('PRAGMA user_version = 9')
        ..close();

      store = await LocalDatabase.openAtPath(path);
      expect(store.schemaVersion, currentDatabaseSchemaVersion);
      expect(store.verifyIntegrity(), 'ok');
      expect(store.anchors().single.totalCents, 12345);
      expect(store.balanceAccounts().single.owner, '');
      expect(store.recurringPayments().single.amountCents, -85000);
      expect(store.recurringPayments().single.accountId, isNull);
      expect(store.debts().single.paymentAccountId, isNull);

      // The upgraded database accepts and keeps the new choices.
      store
        ..assignRecurringAccount(
          store.recurringPayments().single.id!,
          accountId,
        )
        ..assignDebtAccount(store.debts().single.id!, accountId);
      store.close();
      store = await LocalDatabase.openAtPath(path);
      expect(store.recurringPayments().single.accountId, accountId);
      expect(store.debts().single.paymentAccountId, accountId);
      store.close();
    });

    test('choosing an account also fills in earlier payments', () async {
      final store = await LocalDatabase.openAtPath(path);
      addTearDown(store.close);
      store.addRecurring(monthly('Rent', -85000, 1, null));
      final rule = store.recurringPayments().single;
      final past = DateTime(2026, 12, 1);
      store
        ..freezeRecurringHistory(rule, [
          PaymentOccurrence(
            recurringPaymentId: rule.id,
            date: past,
            name: 'Rent',
            amountCents: -85000,
          ),
        ], past)
        ..assignRecurringAccount(rule.id!, 7);
      expect(store.paymentOccurrences().single.accountId, 7);

      // Moving the payment later must not rewrite where history came from.
      store.updateRecurringWithFrozenHistory(
        store.recurringPayments().single,
        store.recurringPayments().single.copyWith(accountId: 8),
        const [],
        past,
      );
      expect(store.recurringPayments().single.accountId, 8);
      expect(store.paymentOccurrences().single.accountId, 7);
    });

    test('a Recovery Backup keeps owners and account choices', () async {
      final store = await LocalDatabase.openAtPath(
        path,
        encryptionHexKey: 'ab' * 32,
      );
      addTearDown(store.close);
      final id = store.insertBalanceAccount(
        const FinanceAccount(
          name: 'Monzo',
          owner: 'Partner',
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      store
        ..addRecurring(monthly('Phone', -2200, 12, id))
        ..insertDebt(
          'Loan',
          5000,
          100,
          paymentStartDate: DateTime(2027, 1, 1),
          paymentAccountId: id,
        );
      final copy = '${directory.path}${Platform.pathSeparator}copy.sqlite';
      const passphrase = 'a long test passphrase';
      await store.exportPortableCopy(copy, passphrase);
      store
        ..clearFinancialData()
        ..restoreFromBackup(copy, passphrase: passphrase);
      expect(store.balanceAccounts().single.owner, 'Partner');
      expect(store.recurringPayments().single.accountId, id);
      expect(store.debts().single.paymentAccountId, id);
    });
  });

  group('screens', () {
    late Directory directory;
    late LocalDatabase store;
    late int mine, joint;
    final today = DateTime.now();

    setUp(() async {
      directory = Directory.systemTemp.createTempSync('money_accounts_ui_');
      store = await LocalDatabase.openAtPath(
        '${directory.path}${Platform.pathSeparator}ui.sqlite',
      );
      store
        ..setOnboardingComplete(true)
        ..setLayoutStyle(colourBlocksLayoutId);
      int add(String owner, String name) => store.insertBalanceAccount(
        FinanceAccount(
          name: name,
          owner: owner,
          accountType: 'current',
          accountKind: 'cash',
        ),
      );
      mine = add('Me', 'Barclays');
      joint = add('Joint', 'Bills');
      store.saveBalanceCheck(today, [
        entry(mine, today, 200000),
        entry(joint, today, 10000),
      ]);
      final soon = DateTime(today.year, today.month, today.day + 5);
      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -85000,
          category: 'Housing',
          frequency: 'every_4_weeks',
          startDate: soon,
          accountId: joint,
        ),
      );
      store.addRecurring(
        RecurringPayment(
          name: 'Gym',
          amountCents: -3000,
          frequency: 'every_4_weeks',
          startDate: soon,
        ),
      );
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

    testWidgets('warns about the short account and filters to it', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('£2,100'), findsWidgets);
      expect(
        find.textContaining('Joint • Bills cannot cover its bills'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Move £750 from Me • Barclays by'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Me'));
      await tester.pumpAndSettle();
      expect(find.text('£2,000'), findsWidgets);
      expect(find.textContaining('Move £750'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Joint'));
      await tester.pumpAndSettle();
      expect(find.text('£100'), findsWidgets);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Everyone'));
      await tester.pumpAndSettle();
      expect(find.text('£2,100'), findsWidgets);
    });

    testWidgets('payments without an account can be set in one place', (
      tester,
    ) async {
      await open(tester);
      final button = find.text('Choose accounts');
      await tester.scrollUntilVisible(
        button,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('1 payment has no account'), findsOneWidget);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<int?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Me • Barclays').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final gym = store.recurringPayments().firstWhere((r) => r.name == 'Gym');
      expect(gym.accountId, mine);
      expect(find.textContaining('no account yet'), findsNothing);
    });

    testWidgets('an overdrawn balance can be saved', (tester) async {
      await open(tester);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Balance'));
      await tester.pumpAndSettle();
      final boxes = find.widgetWithText(TextField, 'Current balance £');
      await tester.scrollUntilVisible(
        boxes.first,
        200,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.enterText(boxes.first, '-25.50');
      final save = find.text('Save balance check');
      await tester.scrollUntilVisible(
        save,
        200,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(
        store.accountEntriesForDate(today).map((e) => e.amountCents),
        contains(-2550),
      );
    });

    testWidgets('account screens hold together at double text size', (
      tester,
    ) async {
      await open(tester, scale: 2);
      await tester.drag(
        find.byKey(const Key('blocks-home')),
        const Offset(0, -1200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forecast'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
