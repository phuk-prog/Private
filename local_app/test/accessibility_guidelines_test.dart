import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/layout_designs.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/secure_auth.dart';

Future<void> _expectAccessibilityGuidelines(
  WidgetTester tester,
  String surface,
) async {
  print('A11Y [$surface] androidTapTarget start');
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  print('A11Y [$surface] androidTapTarget done');
  print('A11Y [$surface] iOSTapTarget start');
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  print('A11Y [$surface] iOSTapTarget done');
  print('A11Y [$surface] labeledTapTarget start');
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  print('A11Y [$surface] labeledTapTarget done');
  print('A11Y [$surface] textContrast start');
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  print('A11Y [$surface] textContrast done');
}

Future<void> _pumpUntilVisible(
  WidgetTester tester,
  Finder finder, {
  int maxPumps = 40,
}) async {
  for (var pump = 0; pump < maxPumps; pump++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('UI did not become ready for $finder after $maxPumps bounded pumps.');
}

void _phoneSurface(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
}

void _resetSurface(WidgetTester tester) {
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
}

Future<LocalDatabase> _openDatabaseForWidgetTest(
  WidgetTester tester,
  String path,
) async {
  late LocalDatabase store;
  await tester.runAsync(() async {
    store = await LocalDatabase.openAtPath(path);
  });
  return store;
}

void main() {
  testWidgets(
    'all five primary destinations run Flutter accessibility guidelines',
    (tester) async {
      print('A11Y TRACE primary test body start');
      final directory = Directory.systemTemp.createTempSync(
        'money_calendar_a11y_primary_',
      );
      print('A11Y TRACE primary database open start');
      final store = await _openDatabaseForWidgetTest(
        tester,
        '${directory.path}${Platform.pathSeparator}primary.sqlite',
      );
      print('A11Y TRACE primary database open done');
      store.setOnboardingComplete(true);
      _phoneSurface(tester);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        store.close();
        if (directory.existsSync()) directory.deleteSync(recursive: true);
        _resetSurface(tester);
      });

      print('A11Y TRACE primary pumpWidget start');
      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      print('A11Y TRACE primary pumpWidget done');
      print('A11Y TRACE primary readiness start');
      await _pumpUntilVisible(tester, find.byTooltip('Choose month'));
      print('A11Y TRACE primary readiness done');

      await _expectAccessibilityGuidelines(tester, 'Calendar');
      const destinations = <String, String>{
        'Recurring': 'Add recurring payment',
        'Balance': 'Accounts & Balance',
        'Debts': 'Add a debt',
        'Settings': 'Appearance & accessibility',
      };
      for (final destination in destinations.entries) {
        await tester.tap(find.text(destination.key).last);
        await _pumpUntilVisible(tester, find.text(destination.value));
        await _expectAccessibilityGuidelines(tester, destination.key);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets('onboarding runs Flutter accessibility guidelines', (
    tester,
  ) async {
    print('A11Y TRACE onboarding test body start');
    final directory = Directory.systemTemp.createTempSync(
      'money_calendar_a11y_onboarding_',
    );
    print('A11Y TRACE onboarding database open start');
    final store = await _openDatabaseForWidgetTest(
      tester,
      '${directory.path}${Platform.pathSeparator}onboarding.sqlite',
    );
    print('A11Y TRACE onboarding database open done');
    _phoneSurface(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      store.close();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      _resetSurface(tester);
    });

    print('A11Y TRACE onboarding pumpWidget start');
    await tester.pumpWidget(MoneyCalendarApp(store: store));
    print('A11Y TRACE onboarding pumpWidget done');
    print('A11Y TRACE onboarding readiness start');
    await _pumpUntilVisible(tester, find.text('Welcome to Money Calendar'));
    print('A11Y TRACE onboarding readiness done');

    expect(find.text('Welcome to Money Calendar'), findsOneWidget);
    await _expectAccessibilityGuidelines(tester, 'Onboarding');
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('locked app surface runs Flutter accessibility guidelines', (
    tester,
  ) async {
    print('A11Y TRACE locked test body start');
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    await SecureAuth.saveVerifier(
      'synthetic-verifier-not-used-by-this-test',
      'synthetic-salt',
      'sha256-v0',
    );
    final directory = Directory.systemTemp.createTempSync(
      'money_calendar_a11y_lock_',
    );
    print('A11Y TRACE locked database open start');
    final store = await _openDatabaseForWidgetTest(
      tester,
      '${directory.path}${Platform.pathSeparator}lock.sqlite',
    );
    print('A11Y TRACE locked database open done');
    store.setOnboardingComplete(true);
    store.setPinEnabled();
    _phoneSurface(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      store.close();
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      _resetSurface(tester);
    });

    print('A11Y TRACE locked pumpWidget start');
    await tester.pumpWidget(MoneyCalendarApp(store: store));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    print('A11Y TRACE locked pumpWidget done');
    print('A11Y TRACE locked readiness start');
    await _pumpUntilVisible(tester, find.text('Unlock'));
    print('A11Y TRACE locked readiness done');

    expect(find.text('Unlock'), findsOneWidget);
    expect(find.text('PIN'), findsOneWidget);
    await _expectAccessibilityGuidelines(tester, 'Locked app');
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('all presets meet rendered text contrast in high-contrast mode', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'money_calendar_a11y_contrast_',
    );
    final store = await _openDatabaseForWidgetTest(
      tester,
      '${directory.path}${Platform.pathSeparator}contrast.sqlite',
    );
    store.setOnboardingComplete(true);
    store.setHighContrast(true);
    _phoneSurface(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      store.close();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      _resetSurface(tester);
    });

    for (final layout in moneyLayouts) {
      store.setLayoutStyle(layout.id);
      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      await _pumpUntilVisible(
        tester,
        layout.isColourBlocks
            ? find.byKey(const Key('blocks-home'))
            : find.byTooltip('Choose month'),
      );
      print('A11Y [${layout.name}] high-contrast textContrast start');
      await expectLater(
        tester,
        meetsGuideline(textContrastGuideline),
        reason:
            '${layout.name} high-contrast Calendar must meet rendered text contrast.',
      );
      print('A11Y [${layout.name}] high-contrast textContrast done');
      expect(tester.takeException(), isNull);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets(
    'backup settings and layout picker run Flutter accessibility guidelines',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'money_calendar_a11y_settings_',
      );
      final store = await _openDatabaseForWidgetTest(
        tester,
        '${directory.path}${Platform.pathSeparator}settings.sqlite',
      );
      store.setOnboardingComplete(true);
      _phoneSurface(tester);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        store.close();
        if (directory.existsSync()) directory.deleteSync(recursive: true);
        _resetSurface(tester);
      });

      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      await _pumpUntilVisible(tester, find.byTooltip('Choose month'));
      await tester.tap(find.text('Settings').last);
      await _pumpUntilVisible(tester, find.text('Appearance & accessibility'));

      final settingsList = find.byKey(const Key('settings-list'));
      expect(settingsList, findsOneWidget);
      await tester.dragUntilVisible(
        find.text('Backup & recovery'),
        settingsList,
        const Offset(0, -280),
      );
      await tester.ensureVisible(find.text('Backup & recovery'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backup & recovery'));
      await _pumpUntilVisible(tester, find.text('Create Recovery Backup'));
      await tester.pumpAndSettle();
      expect(find.text('Create Recovery Backup'), findsOneWidget);
      expect(find.text('Restore Recovery Backup'), findsOneWidget);
      await _expectAccessibilityGuidelines(tester, 'Backup & recovery');
      await tester.pageBack();
      await _pumpUntilVisible(tester, find.text('Backup & recovery'));
      await _pumpUntilVisible(tester, find.byKey(const Key('settings-list')));

      await tester.dragUntilVisible(
        find.text('Appearance & accessibility'),
        find.byKey(const Key('settings-list')),
        const Offset(0, 280),
      );
      await tester.ensureVisible(find.text('Appearance & accessibility').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Appearance & accessibility').last);
      await _pumpUntilVisible(tester, find.text('Restore preset defaults'));
      await tester.pumpAndSettle();
      await _expectAccessibilityGuidelines(
        tester,
        'Appearance & accessibility',
      );

      await tester.tap(find.widgetWithText(OutlinedButton, 'Change'));
      await _pumpUntilVisible(tester, find.byType(MoneyLayoutPicker));
      await tester.pumpAndSettle();
      expect(find.byType(MoneyLayoutPicker), findsOneWidget);
      await _expectAccessibilityGuidelines(tester, 'Layout picker');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
