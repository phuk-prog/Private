import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/models.dart';

Future<void> _expectSettingsGroupReachable(
  WidgetTester tester,
  String label,
) async {
  final settingsList = find.byKey(const Key('settings-list'));
  expect(settingsList, findsOneWidget);
  final settingsScrollable = find.descendant(
    of: settingsList,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          (widget.axisDirection == AxisDirection.down ||
              widget.axisDirection == AxisDirection.up),
      description: 'vertical Settings scrollable',
    ),
  );
  expect(settingsScrollable, findsOneWidget);

  final target = find.text(label);
  for (var attempt = 0; attempt < 40 && target.evaluate().isEmpty; attempt++) {
    final beforeState = tester.state<ScrollableState>(settingsScrollable);
    final before = beforeState.position.pixels;
    final max = beforeState.position.maxScrollExtent;
    if (before >= max - 0.5) break;

    await tester.drag(settingsScrollable, const Offset(0, -180));
    await tester.pump();

    final after = tester
        .state<ScrollableState>(settingsScrollable)
        .position
        .pixels;
    if ((after - before).abs() < 0.5) break;
  }

  if (target.evaluate().isEmpty) {
    final position = tester.state<ScrollableState>(settingsScrollable).position;
    final allMatches = find.text(label, skipOffstage: false).evaluate().length;
    throw TestFailure(
      'Settings group "$label" was not reachable; '
      'scroll=${position.pixels.toStringAsFixed(1)}/'
      '${position.maxScrollExtent.toStringAsFixed(1)}, '
      'includingOffstage=$allMatches',
    );
  }

  await tester.ensureVisible(target);
  await tester.pump();
  expect(
    target,
    findsOneWidget,
    reason: 'Settings group "$label" should be reachable',
  );
}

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
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();
  }

  Finder textFieldLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
    description: 'TextField(labelText: $label)',
  );

  Finder calendarPageScrollable() => find.descendant(
    of: find.byKey(const Key('calendar-page-scroll')),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          widget.physics is! NeverScrollableScrollPhysics &&
          (widget.axisDirection == AxisDirection.down ||
              widget.axisDirection == AxisDirection.up),
      description: 'vertical Calendar scrollable',
    ),
  );

  testWidgets('calendar exposes core balance controls', (tester) async {
    await launch(tester);

    expect(find.text('Calendar'), findsWidgets);
    expect(find.byTooltip('Choose month'), findsOneWidget);
    expect(find.text('Low balance threshold'), findsNothing);
    expect(find.byTooltip('Add'), findsWidgets);

    final calendarScroll = calendarPageScrollable();
    expect(calendarScroll, findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Monthly closing balance'),
      350,
      scrollable: calendarScroll,
    );
    expect(find.text('Monthly closing balance'), findsOneWidget);
  });

  testWidgets('calendar day cells expose accessible actions and tap targets', (
    tester,
  ) async {
    await launch(tester);

    final daySemantics = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.button == true &&
          widget.properties.hint ==
              'Tap to open day details. Long press for quick actions.' &&
          (widget.properties.label ?? '').contains('End-of-day balance'),
      description: 'calendar day semantics',
    );

    expect(daySemantics, findsWidgets);
    final label =
        tester.widget<Semantics>(daySemantics.first).properties.label ?? '';
    expect(label, contains('payment'));
    expect(label, contains('Total adjustment'));
    expect(
      label.contains('Net movement') ||
          label.contains('Balance check recorded'),
      true,
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  testWidgets('low-balance day detail uses icon and text as well as colour', (
    tester,
  ) async {
    store.setLowBalanceThresholdCents(1);
    final now = DateTime.now();
    store.addAnchor(
      BalanceAnchor(
        date: DateTime(now.year, now.month, 1),
        totalCents: 0,
        note: 'Synthetic low-balance fixture',
      ),
    );
    store.refreshFinancialSnapshot();
    await launch(tester);

    final daySemantics = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.button == true &&
          (widget.properties.label ?? '').contains('Low balance'),
      description: 'low balance calendar day',
    );
    expect(daySemantics, findsWidgets);
    await tester.ensureVisible(daySemantics.first);
    await tester.pumpAndSettle();
    await tester.tap(daySemantics.first);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('End-of-day balance • Low balance'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.warning_amber_rounded), findsWidgets);
  });

  testWidgets(
    'calendar removes zoom controls and exposes horizontal day scrolling',
    (tester) async {
      await launch(tester);

      expect(find.byTooltip('Zoom in'), findsNothing);
      expect(find.byTooltip('Zoom out'), findsNothing);
      expect(find.text('Fit'), findsNothing);
      expect(find.text('100%'), findsNothing);
      expect(find.byTooltip('Today'), findsOneWidget);

      final horizontal = find.byKey(const Key('calendar-horizontal-scroll'));
      expect(horizontal, findsOneWidget);
      final scroller = tester.widget<SingleChildScrollView>(horizontal);
      expect(scroller.scrollDirection, Axis.horizontal);
    },
  );

  testWidgets('custom top navigation has ordered keyboard focus traversal', (
    tester,
  ) async {
    store.setLayoutStyle(3);
    await launch(tester);

    expect(find.byType(FocusTraversalGroup), findsWidgets);
    expect(find.byType(FocusTraversalOrder), findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('lazy primary tabs survive repeated first-open navigation', (
    tester,
  ) async {
    await launch(tester);

    const sequence = <({String label, int index})>[
      (label: 'Recurring', index: 1),
      (label: 'Balance', index: 2),
      (label: 'Debts', index: 3),
      (label: 'Settings', index: 4),
      (label: 'Calendar', index: 0),
    ];

    for (var pass = 0; pass < 2; pass++) {
      for (final target in sequence) {
        await tester.tap(find.text(target.label).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          target.index,
        );
        expect(tester.takeException(), isNull);
      }
    }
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
            widget is TextField && widget.decoration?.labelText == 'Amount £',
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

  testWidgets('balance page exposes account and balance-check controls', (
    tester,
  ) async {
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

  testWidgets('rapid settings-section taps open one route-backed page', (
    tester,
  ) async {
    await launch(tester);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();

    final appearance = find.text('Appearance & accessibility').last;
    await tester.ensureVisible(appearance);
    await tester.pumpAndSettle();
    await tester.tap(appearance);
    await tester.tap(appearance);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Restore preset defaults'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Appearance & accessibility'), findsOneWidget);
  });

  testWidgets('screen privacy switch can be turned off and stays off', (
    tester,
  ) async {
    const privacyChannel = MethodChannel('money_calendar/privacy');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacyChannel, (call) async => null);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(privacyChannel, null),
    );

    expect(store.screenPrivacyEnabled, true);
    await launch(tester);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await _expectSettingsGroupReachable(tester, 'Security & privacy');
    final security = find.text('Security & privacy');
    await tester.pumpAndSettle();
    expect(security.hitTestable(), findsOneWidget);
    await tester.tap(security);
    await tester.pumpAndSettle();

    final privacySwitch = find.widgetWithText(
      SwitchListTile,
      'Protect screenshots and recent-app previews',
    );
    expect(privacySwitch, findsOneWidget);
    expect(tester.widget<SwitchListTile>(privacySwitch).value, true);

    await tester.ensureVisible(privacySwitch);
    await tester.pumpAndSettle();
    expect(privacySwitch.hitTestable(), findsOneWidget);
    final privacyTile = tester.widget<SwitchListTile>(privacySwitch);
    expect(privacyTile.onChanged, isNotNull);
    await tester.runAsync(() async {
      privacyTile.onChanged!(false);
      for (
        var attempt = 0;
        attempt < 100 && store.screenPrivacyEnabled;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();

    expect(store.screenPrivacyEnabled, false);
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(
              SwitchListTile,
              'Protect screenshots and recent-app previews',
            ),
          )
          .value,
      false,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('appearance-only rebuild keeps the loaded finance snapshot', (
    tester,
  ) async {
    await launch(tester);

    final beforeSnapshot = store.financialSnapshot;
    final beforeLoads = store.financialSnapshotLoadCountForTesting;
    store.setThemeMode('light');
    store.setAccentColor('blue');
    store.setLayoutDensity('compact');

    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();

    expect(store.financialSnapshot, same(beforeSnapshot));
    expect(store.financialSnapshotLoadCountForTesting, beforeLoads);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings page exposes core settings groups', (tester) async {
    await launch(tester);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();

    expect(find.text('Appearance & accessibility'), findsOneWidget);
    await _expectSettingsGroupReachable(tester, 'Security & privacy');
    await _expectSettingsGroupReachable(tester, 'Backup & recovery');
    await _expectSettingsGroupReachable(tester, 'Updates');
    await _expectSettingsGroupReachable(tester, 'Help & tutorial');
    final advanced = find.byKey(const Key('settings-advanced'));
    await tester.scrollUntilVisible(
      advanced,
      200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    expect(find.text('Connections'), findsNothing);
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await _expectSettingsGroupReachable(tester, 'Data, import & export');
    await _expectSettingsGroupReachable(tester, 'Connections');
    await _expectSettingsGroupReachable(tester, 'History & audit trail');
  });
}
