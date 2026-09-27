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
    expect(textFieldLabel('Opening balance £'), findsOneWidget);
    expect(textFieldLabel('Default payment £'), findsOneWidget);
  });

  testWidgets('all layouts rebuild repeatedly without startup/navigation failure', (tester) async {
    await launch(tester);

    for(var cycle=0;cycle<2;cycle++){
      for(var layout=0;layout<16;layout++){
        store.setLayoutStyle(layout);
        await tester.pumpWidget(
          MoneyCalendarApp(
            key:ValueKey('layout-$cycle-$layout'),
            store:store,
            initiallyUnlocked:true,
          ),
        );
        await tester.pump();
        expect(tester.takeException(),isNull);
        expect(find.text('Money Calendar'),findsOneWidget);
      }
    }
  });

  test('layout apply no longer depends on fixed millisecond delay', () {
    final source=File(
      'lib/features/settings/settings_tab.dart',
    ).readAsStringSync();
    expect(source,isNot(contains('Duration(milliseconds:80)')));
    expect(source,contains('WidgetsBinding.instance.endOfFrame'));
  });

  testWidgets('cold start keeps heavy tabs lazy and repeated navigation stays stable', (tester) async {
    await launch(tester);

    expect(find.text('Add recurring payment'),findsNothing);
    expect(find.text('Accounts & Balance'),findsNothing);
    expect(find.text('Add a debt'),findsNothing);
    expect(find.text('Appearance & display'),findsNothing);

    const destinations=<String,int>{
      'Recurring':1,
      'Balance':2,
      'Debts':3,
      'Settings':4,
      'Calendar':0,
    };
    for(var cycle=0;cycle<3;cycle++){
      for(final entry in destinations.entries){
        await tester.tap(find.text(entry.key).last);
        await tester.pumpAndSettle();
        expect(
          tester.widget<NavigationBar>(
            find.byType(NavigationBar),
          ).selectedIndex,
          entry.value,
        );
        expect(tester.takeException(),isNull);
      }
    }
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
}
