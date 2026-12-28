import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/category_colours.dart';
import 'package:money_calendar/app/new_look.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/layout_designs.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/models.dart';

void main() {
  group('switching to the new look', () {
    test('happens once and respects later choices', () async {
      String? marker;
      final layouts = <int>[];
      Future<bool> start() => applyNewLookOnce(
        readMarker: () async => marker,
        writeMarker: () async => marker = '1',
        setLayout: layouts.add,
      );
      expect(await start(), isTrue);
      expect(await start(), isFalse);
      expect(layouts, [colourBlocksLayoutId]);
    });

    test('storage failure keeps the current look and never throws', () async {
      final layouts = <int>[];
      for (final failOnRead in [true, false]) {
        expect(
          await applyNewLookOnce(
            readMarker: () async =>
                failOnRead ? throw StateError('unavailable') : null,
            writeMarker: () async => throw StateError('unavailable'),
            setLayout: layouts.add,
          ),
          isFalse,
        );
      }
      expect(layouts, isEmpty);
    });
  });

  test('category colours are distinct and carry readable text', () {
    for (final brightness in Brightness.values) {
      final seen = <Color>{};
      for (final name in categoryColours.keys) {
        final color = categoryColour(name, brightness);
        expect(seen.add(color), isTrue, reason: '$name repeats a colour.');
        expect(
          moneyContrastRatio(color, moneyReadableForeground(color)),
          greaterThanOrEqualTo(4.5),
          reason: '$name in ${brightness.name} mode',
        );
      }
    }
    expect(normalisedCategory(' housing '), 'Housing');
    expect(normalisedCategory('Something new'), 'Other');
  });

  group('screens', () {
    late Directory directory;
    late LocalDatabase store;
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);

    setUp(() async {
      directory = Directory.systemTemp.createTempSync('money_calendar_blocks_');
      store = await LocalDatabase.openAtPath(
        '${directory.path}${Platform.pathSeparator}blocks.sqlite',
      );
      store
        ..setOnboardingComplete(true)
        ..setLayoutStyle(colourBlocksLayoutId);
    });

    tearDown(() {
      store.close();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    Future<void> open(WidgetTester tester, {double textScale = 1}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      await tester.pumpAndSettle();
    }

    Future<void> go(WidgetTester tester, String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder dayCell(int n) =>
        find.byKey(ValueKey('calendar-day-${now.year}-${now.month}-$n'));

    void seed() {
      store
        ..addAnchor(
          BalanceAnchor(
            date: DateTime(now.year, now.month, 0),
            totalCents: 100000,
          ),
        )
        ..addOneOff(
          OneOffTransaction(
            date: DateTime(now.year, now.month, 15),
            name: 'Concert',
            amountCents: -4550,
            category: 'Other',
          ),
        );
    }

    testWidgets('the whole week fits and tapping a day shows its payments', (
      tester,
    ) async {
      seed();
      await open(tester);
      await go(tester, 'Calendar');
      for (var n = 1; n <= 28; n++) {
        final rect = tester.getRect(dayCell(n));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(412));
        expect(rect.width, greaterThanOrEqualTo(48));
        expect(rect.height, greaterThanOrEqualTo(48));
      }
      await tester.tap(dayCell(15));
      await tester.pumpAndSettle();
      expect(find.text('Concert'), findsOneWidget);
      // Pennies are shown rather than rounded.
      expect(find.text('−£45.50'), findsWidgets);
      expect(find.text('Ends at £954.50'), findsOneWidget);
    });

    testWidgets('without a balance it asks for one', (tester) async {
      await open(tester);
      await tester.tap(find.text('Add your balance'));
      await tester.pumpAndSettle();
      expect(find.text('Accounts & Balance'), findsOneWidget);
    });

    testWidgets('every former destination is still reachable', (tester) async {
      seed();
      await open(tester);
      await go(tester, 'Forecast');
      expect(find.text('Your balance'), findsOneWidget);
      // Android Back returns Home instead of leaving the app.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('blocks-home')), findsOneWidget);
      await go(tester, 'Calendar');
      expect(find.byTooltip('Choose month'), findsOneWidget);

      for (final (choice, proof) in const [
        ('Debts', 'Debts'),
        ('Balance', 'Accounts & Balance'),
        ('Activity', 'Activity'),
        ('Settings', 'Attention needed'),
      ]) {
        await go(tester, 'More');
        await tester.tap(find.widgetWithText(ListTile, choice));
        await tester.pumpAndSettle();
        expect(find.text(proof), findsWidgets);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a recurring payment can be added, edited and cancelled', (
      tester,
    ) async {
      await open(tester);
      await go(tester, 'Recurring');
      expect(find.text('Payment name'), findsNothing);
      await tester.tap(find.text('Add payment'));
      await tester.pumpAndSettle();
      expect(find.text('What is it for?'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('What is it for?'), findsNothing);
      expect(store.recurringPayments(), isEmpty);

      store.addRecurring(
        RecurringPayment(
          name: 'Rent',
          amountCents: -85000,
          category: 'Housing',
          frequency: 'monthly',
          dueDay: 1,
          startDate: monthStart,
        ),
      );
      await go(tester, 'Calendar');
      await go(tester, 'Recurring');
      await tester.ensureVisible(find.text('Rent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rent'));
      await tester.pumpAndSettle();
      expect(find.text('Edit recurring payment'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Rent'), findsOneWidget);
    });

    testWidgets('debt what-if shows a sooner date and saves nothing', (
      tester,
    ) async {
      store.insertDebt(
        'Car loan',
        190000,
        10000,
        paymentFrequency: 'monthly',
        paymentStartDate: DateTime(now.year, now.month + 1, 10),
      );
      await open(tester);
      await go(tester, 'More');
      await tester.tap(find.widgetWithText(ListTile, 'Debts'));
      await tester.pumpAndSettle();
      expect(find.text('£1,900'), findsOneWidget);
      expect(find.text('19 payments to go'), findsOneWidget);
      await tester.tap(find.text('+£50'));
      await tester.pumpAndSettle();
      expect(find.textContaining('6 months sooner'), findsOneWidget);
      expect(store.debts().single.defaultPaymentCents, 10000);
    });

    testWidgets('all screens hold together at double text size', (
      tester,
    ) async {
      seed();
      store.addRecurring(
        RecurringPayment(
          name: 'A recurring payment with a very long name indeed',
          amountCents: -123456789,
          category: 'Subscriptions',
          frequency: 'monthly',
          dueDay: 3,
          startDate: monthStart,
        ),
      );
      store.insertDebt('Loan', 987654321, 12345, paymentStartDate: monthStart);
      for (final mode in const ['light', 'dark']) {
        store.setThemeMode(mode);
        await tester.pumpWidget(const SizedBox.shrink());
        await open(tester, textScale: 2);
        for (final label in const [
          'Recurring',
          'Forecast',
          'Calendar',
          'Home',
        ]) {
          await go(tester, label);
          await tester.drag(
            find.byType(ListView).hitTestable().first,
            const Offset(0, -600),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$label in $mode');
        }
      }
    });

    testWidgets('new screens meet contrast and touch-size guidelines', (
      tester,
    ) async {
      seed();
      for (final mode in const ['light', 'dark']) {
        store.setThemeMode(mode);
        await tester.pumpWidget(const SizedBox.shrink());
        await open(tester);
        for (final label in const ['Calendar', 'Recurring', 'Forecast']) {
          await go(tester, label);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }
      }
    });
  });
}
