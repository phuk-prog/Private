import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  late Directory directory;
  late LocalDatabase store;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync(
      'money_calendar_form_workflow_',
    );
    store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}forms.sqlite',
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
    'recurring validation is inline focused and live-region friendly',
    (tester) async {
      await launch(tester);
      await tester.tap(find.text('Recurring').last);
      await tester.pumpAndSettle();

      final scroll = find.byType(Scrollable).hitTestable().first;
      await tester.scrollUntilVisible(
        find.text('Add payment'),
        320,
        scrollable: scroll,
      );
      await tester.ensureVisible(find.text('Add payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add payment'));
      await tester.pump();

      expect(find.text('Enter a payment name.'), findsOneWidget);
      expect(find.textContaining('Form needs attention.'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.liveRegion == true &&
              (widget.properties.label ?? '').contains('Enter a payment name.'),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(field('Payment name')).focusNode?.hasFocus,
        true,
      );
    },
  );

  testWidgets('recurring create delete and Undo preserves the saved rule', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(find.text('Recurring').last);
    await tester.pumpAndSettle();

    await tester.enterText(field('Payment name'), 'Synthetic salary');
    await tester.enterText(field('Amount £'), '100.00');
    await tester.tap(find.text('Choose schedule effective date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Add payment'),
      320,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.ensureVisible(find.text('Add payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add payment'));
    await tester.pumpAndSettle();
    expect(store.recurringPayments(), hasLength(1));

    final savedPaymentMenu = find.byType(PopupMenuButton<String>).last;
    await Scrollable.ensureVisible(
      savedPaymentMenu.evaluate().single,
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(savedPaymentMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(store.recurringPayments(), isEmpty);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(store.recurringPayments(), hasLength(1));
    expect(store.recurringPayments().single.name, 'Synthetic salary');
  });

  testWidgets('debt form shows inline errors and focuses first invalid field', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(find.text('Debts').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add debt'));
    await tester.pump();

    expect(find.text('Enter a debt name.'), findsOneWidget);
    expect(find.textContaining('Form needs attention.'), findsOneWidget);
    expect(
      tester.widget<TextField>(field('Debt name')).focusNode?.hasFocus,
      true,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.liveRegion == true &&
            (widget.properties.label ?? '').contains('Enter a debt name.'),
      ),
      findsOneWidget,
    );
  });
}
