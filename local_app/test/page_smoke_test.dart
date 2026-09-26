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

    final calendarScroll=find.byType(Scrollable).hitTestable().first;
    await tester.scrollUntilVisible(
      find.text('Low balance threshold'),
      350,
      scrollable: calendarScroll,
    );
    expect(find.text('Low balance threshold'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Closing balance'),
      350,
      scrollable: calendarScroll,
    );
    expect(find.text('Closing balance'), findsOneWidget);
  });

  testWidgets('calendar zoom controls change and restore the view scale', (tester) async {
    await launch(tester);

    expect(find.byTooltip('Zoom in'), findsOneWidget);
    expect(find.byTooltip('Zoom out'), findsOneWidget);
    expect(find.byTooltip('Today'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);

    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);

    await tester.tap(find.text('Fit'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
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
      scrollable: find.byType(Scrollable).hitTestable().first,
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
    final settingsScroll=find.byType(Scrollable).hitTestable().first;
    for(final label in const[
      'Security & privacy',
      'Backup & sync',
      'Updates',
      'Data & history',
    ]){
      await tester.scrollUntilVisible(
        find.text(label),
        300,
        scrollable:settingsScroll,
      );
      expect(find.text(label),findsOneWidget);
    }
  });

  testWidgets('Calendar Add follows the visible month after month navigation', (tester) async {
    await launch(tester);
    final now=DateTime.now();
    final selected=DateTime(now.year,now.month,5);
    await tester.tap(find.byKey(
      ValueKey('calendar-day-${selected.year}-${selected.month}-${selected.day}'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add'));
    await tester.pumpAndSettle();

    final next=DateTime(now.year,now.month+1,1);
    final expected=
        '${next.day.toString().padLeft(2,'0')}/'
        '${next.month.toString().padLeft(2,'0')}/${next.year}';
    expect(find.text('One-off expense on $expected'),findsOneWidget);
  });

  testWidgets('bank transactions have no generic edit or delete menu', (tester) async {
    final now=DateTime.now();
    store.addOneOff(OneOffTransaction(
      date:now,
      name:'Provider booked item',
      amountCents:-1234,
      sourceType:'bank',
      externalReference:'provider-1',
      providerStatus:'booked',
      observedAt:DateTime.now(),
      providerBookedAt:DateTime.now(),
      syncBatchId:1,
    ));

    await launch(tester);
    await tester.tap(find.byKey(
      ValueKey('calendar-day-${now.year}-${now.month}-${now.day}'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Provider booked item'),findsOneWidget);
    expect(find.byTooltip('Transaction actions'),findsNothing);
  });

  testWidgets('bank balance corrections open read-only details', (tester) async {
    final now=DateTime.now();
    store.addAnchor(BalanceAnchor(
      date:now,
      totalCents:100000,
      sourceType:'bank',
      correctionCents:500,
      effectiveAt:DateTime.now(),
      sourceSyncBatchId:1,
    ));

    await launch(tester);
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bank balance correction').last);
    await tester.pumpAndSettle();

    expect(find.text('Bank balance observation'),findsOneWidget);
    expect(find.text('Save'),findsNothing);
    expect(find.text('Delete'),findsNothing);
  });


  testWidgets('system text scaling remains authoritative', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue=2.0;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await launch(tester);

    final context=tester.element(find.text('Opening balance'));
    expect(MediaQuery.textScalerOf(context).scale(10),greaterThanOrEqualTo(20));
  });

  testWidgets('system reduce motion cannot be disabled by app preference', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue=
        const FakeAccessibilityFeatures(disableAnimations:true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await launch(tester);

    final context=tester.element(find.text('Opening balance'));
    expect(MediaQuery.disableAnimationsOf(context),true);
  });

}
