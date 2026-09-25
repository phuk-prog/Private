import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  late Directory dir;
  late LocalDatabase store;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('money_calendar_widget_');
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}widget.sqlite',
    );
    store.setOnboardingComplete(true);
  });

  tearDown(() {
    store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MoneyCalendarApp(
        store: store,
        initiallyUnlocked: true,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder textFieldLabel(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
        description: 'TextField(labelText: $label)',
      );

  testWidgets('calendar exposes core balance controls', (tester) async {
    await launch(tester);

    expect(find.text('Calendar'), findsWidgets);
    expect(find.text('Opening balance'), findsOneWidget);
    expect(find.text('Low balance threshold'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Closing balance'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Closing balance'), findsOneWidget);
  });

  testWidgets('recurring page renders its data-entry form', (tester) async {
    await launch(tester);

    await tester.tap(find.text('Recurring').last);
    await tester.pumpAndSettle();

    expect(find.text('Add recurring payment'), findsOneWidget);
    expect(textFieldLabel('Payment name'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Amount £',
        description: 'Recurring amount field',
      ),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.text('Add payment'),
      350,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Add payment'), findsOneWidget);
  });

  testWidgets('balance page exposes account and balance-check controls', (tester) async {
    await launch(tester);

    await tester.tap(find.text('Balance').last);
    await tester.pumpAndSettle();

    expect(find.text('Accounts & Balance'), findsOneWidget);
    expect(find.text('Add account'), findsOneWidget);
    expect(find.text('Balance check'), findsOneWidget);
  });

  testWidgets('debts page exposes debt data-entry form', (tester) async {
    await launch(tester);

    await tester.tap(find.text('Debts').last);
    await tester.pumpAndSettle();

    expect(find.text('Add a debt'), findsOneWidget);
    expect(textFieldLabel('Debt name'), findsOneWidget);
    expect(textFieldLabel('Total amount owed £'), findsOneWidget);
    expect(textFieldLabel('Default payment £'), findsOneWidget);
  });

  testWidgets('settings page exposes core settings groups', (tester) async {
    await launch(tester);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();

    expect(find.text('Appearance & display'), findsOneWidget);
    expect(find.text('Security & privacy'), findsOneWidget);
    expect(find.text('Backup & sync'), findsOneWidget);
    expect(find.text('Updates'), findsOneWidget);
    expect(find.text('Data & history'), findsOneWidget);
  });
}
