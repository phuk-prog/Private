import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/finance/bill_list.dart';
import 'package:money_calendar/finance/home_widgets.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/models.dart';

void main() {
  final today = day(DateTime.now());

  test('amounts are left out unless they are switched on', () {
    BillItem bill(String name, int cents, int days, {bool paid = false}) =>
        BillItem(
          kind: 'recurring',
          sourceId: 1,
          date: addCalendarDays(today, days),
          name: name,
          amountCents: cents,
          category: 'Other',
          iconKey: 'repeat',
          paid: paid,
        );
    String data({required bool amounts}) => homeWidgetData(
      safe: SafeToSpend(
        cents: 12345,
        payday: addCalendarDays(today, 3),
        through: addCalendarDays(today, 90),
        beforeCents: 12345,
        afterCents: 0,
        lowestCents: 22345,
        lowestDate: today,
        savingsCents: 0,
      ),
      bills: [
        bill('Later', -500, 4),
        bill('Wages', 90000, 2),
        bill('Gone', -100, -1),
        bill('Ticked', -100, 1, paid: true),
      ],
      today: today,
      showAmounts: amounts,
      money: (c) => '£$c',
      dateText: (_) => 'payday',
      colours: (_) => (colour: 1, ink: 2),
    );
    expect(data(amounts: false), isNot(contains('£')));
    final shown = jsonDecode(data(amounts: true)) as Map;
    expect(shown['safe'], '£12345');
    expect(shown['safeNote'], 'Until payday, after bills');
    expect(
      [for (final b in shown['bills'] as List) (b as Map)['name']],
      ['Wages', 'Later'],
    );
    expect(((shown['bills'] as List).first as Map)['amount'], '+£90000');
  });

  group('in the app', () {
    late Directory directory;
    late LocalDatabase store;
    const channel = MethodChannel('money_calendar/phone');
    final calls = <MethodCall>[];
    String? request;
    var inUse = true;

    setUp(() async {
      directory = Directory.systemTemp.createTempSync('widgets_');
      store = await LocalDatabase.openAtPath('${directory.path}/w.sqlite');
      store
        ..setOnboardingComplete(true)
        ..addAnchor(BalanceAnchor(date: today, totalCents: 100000))
        ..addOneOff(
          OneOffTransaction(
            date: addCalendarDays(today, 1),
            name: 'Dentist',
            amountCents: -4567,
          ),
        );
      calls.clear();
      request = null;
      inUse = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'takeOpenRequest') {
              final value = request;
              request = null;
              return value;
            }
            return call.method == 'widgetsInUse' ? inUse : true;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      store.close();
      directory.deleteSync(recursive: true);
    });

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }

    List<String> sent() => [
      for (final c in calls)
        if (c.method == 'setWidgets') (c.arguments as Map)['data'] as String,
    ];

    testWidgets('nothing leaves the database when no widget is in use', (
      tester,
    ) async {
      inUse = false;
      await open(tester);
      expect(sent(), isEmpty);
    });

    testWidgets('amounts appear only after the switch is turned on', (
      tester,
    ) async {
      await open(tester);
      expect(sent().last, contains('Dentist'));
      expect(sent().last, isNot(contains('£')));
      await tester.tap(find.text('More').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Widgets'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show amounts'));
      await tester.pumpAndSettle();
      expect(sent().last, contains('£45.67'));
      await tester.tap(find.text('Coming up'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'pinWidget');
      expect(calls.last.arguments, {'kind': 'coming'});
    });

    testWidgets('a tapped button opens the right form once', (tester) async {
      request = 'in';
      await open(tester);
      expect(find.text('New one-off'), findsOneWidget);
      expect(find.text('Goes into'), findsNothing);
      expect(find.text('Income'), findsOneWidget);
      // Tapping the widget again keeps the form that is already open.
      request = 'out';
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('New one-off'), findsNothing);
      expect(find.text('Safe to spend'), findsOneWidget);
    });

    testWidgets('a PIN still comes first', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      store.setPinEnabled();
      request = 'out';
      await tester.pumpWidget(MoneyCalendarApp(store: store));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Nothing is opened, and the request waits for the PIN.
      expect(find.text('New one-off', skipOffstage: false), findsNothing);
      expect(request, 'out');
      expect(find.text('Save').hitTestable(), findsNothing);
      expect(find.text('How much?').hitTestable(), findsNothing);
      expect(find.text('Unlock').hitTestable(), findsWidgets);
    });
  });
}
