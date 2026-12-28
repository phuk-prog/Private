import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  late Directory directory;
  late LocalDatabase store;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('money_calendar_rapid_');
    store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}rapid.sqlite',
    );
    store.setOnboardingComplete(true);
  });

  tearDown(() {
    store.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> launch(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
    description: 'TextField(labelText: $label)',
  );

  testWidgets(
    'rapid primary navigation settles on the last requested destination',
    (tester) async {
      await launch(tester);

      for (final label in const [
        'Recurring',
        'Balance',
        'Debts',
        'Calendar',
        'Settings',
      ]) {
        await tester.tap(find.text(label).last);
      }
      await tester.pumpAndSettle();

      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        4,
      );
      expect(find.text('Appearance & accessibility'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'double action on debt save and delete does not duplicate writes or dialogs',
    (tester) async {
      await launch(tester);
      await tester.tap(find.text('Debts').last);
      await tester.pumpAndSettle();

      await tester.enterText(field('Debt name'), 'Synthetic rapid debt');
      await tester.enterText(field('Opening balance £'), '100.00');
      await tester.enterText(field('Default payment £'), '10.00');

      final addButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Add debt'),
      );
      addButton.onPressed!();
      addButton.onPressed!();
      await tester.pumpAndSettle();

      expect(store.debts(), hasLength(1));
      expect(find.text('Synthetic rapid debt'), findsWidgets);

      final deleteButton = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.delete_outline).last,
      );
      deleteButton.onPressed!();
      deleteButton.onPressed!();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Delete Synthetic rapid debt?'), findsOneWidget);

      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();

      expect(store.debts(), isEmpty);
      expect(find.text('Debt deleted'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
