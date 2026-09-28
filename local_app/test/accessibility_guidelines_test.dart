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
  debugPrint('A11Y [$surface] androidTapTarget start');
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  debugPrint('A11Y [$surface] androidTapTarget done');
  debugPrint('A11Y [$surface] iOSTapTarget start');
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  debugPrint('A11Y [$surface] iOSTapTarget done');
  debugPrint('A11Y [$surface] labeledTapTarget start');
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  debugPrint('A11Y [$surface] labeledTapTarget done');
  debugPrint('A11Y [$surface] textContrast start');
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  debugPrint('A11Y [$surface] textContrast done');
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

void main() {
  testWidgets(
    'all five primary destinations run Flutter accessibility guidelines',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'money_calendar_a11y_primary_',
      );
      final store = await LocalDatabase.openAtPath(
        '${directory.path}${Platform.pathSeparator}primary.sqlite',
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
      await _pumpUntilVisible(tester, find.text('Opening balance'));

      await _expectAccessibilityGuidelines(tester, 'Calendar');
      const destinations = <String, String>{
        'Recurring': 'Add recurring payment',
        'Balance': 'Accounts & Balance',
        'Debts': 'Add a debt',
        'Settings': 'Appearance & display',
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
    final directory = Directory.systemTemp.createTempSync(
      'money_calendar_a11y_onboarding_',
    );
    final store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}onboarding.sqlite',
    );
    _phoneSurface(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      store.close();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      _resetSurface(tester);
    });

    await tester.pumpWidget(MoneyCalendarApp(store: store));
    await _pumpUntilVisible(tester, find.text('Welcome to Money Calendar'));

    expect(find.text('Welcome to Money Calendar'), findsOneWidget);
    await _expectAccessibilityGuidelines(tester, 'Onboarding');
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('locked app surface runs Flutter accessibility guidelines', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    await SecureAuth.saveVerifier(
      'synthetic-verifier-not-used-by-this-test',
      'synthetic-salt',
      'sha256-v0',
    );
    final directory = Directory.systemTemp.createTempSync(
      'money_calendar_a11y_lock_',
    );
    final store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}lock.sqlite',
    );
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

    await tester.pumpWidget(MoneyCalendarApp(store: store));
    await _pumpUntilVisible(tester, find.text('Unlock'));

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
    final store = await LocalDatabase.openAtPath(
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
      await _pumpUntilVisible(tester, find.text('Opening balance'));
      debugPrint('A11Y [${layout.name}] high-contrast textContrast start');
      await expectLater(
        tester,
        meetsGuideline(textContrastGuideline),
        reason:
            '${layout.name} high-contrast Calendar must meet rendered text contrast.',
      );
      debugPrint('A11Y [${layout.name}] high-contrast textContrast done');
      expect(tester.takeException(), isNull);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets(
    'backup settings and layout picker run Flutter accessibility guidelines',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'money_calendar_a11y_settings_',
      );
      final store = await LocalDatabase.openAtPath(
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
      await _pumpUntilVisible(tester, find.text('Opening balance'));
      await tester.tap(find.text('Settings').last);
      await _pumpUntilVisible(tester, find.text('Appearance & display'));

      final settingsScroll = find.byType(Scrollable).hitTestable().first;
      await tester.scrollUntilVisible(
        find.text('Backup & sync'),
        280,
        scrollable: settingsScroll,
      );
      await tester.tap(find.text('Backup & sync'));
      await _pumpUntilVisible(tester, find.text('Create Recovery Backup'));
      expect(find.text('Create Recovery Backup'), findsOneWidget);
      expect(find.text('Restore Recovery Backup'), findsOneWidget);
      await _expectAccessibilityGuidelines(tester, 'Backup & sync');
      await tester.pageBack();
      await _pumpUntilVisible(tester, find.text('Backup & sync'));

      await tester.scrollUntilVisible(
        find.text('Appearance & display'),
        -280,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.tap(find.text('Appearance & display').last);
      await _pumpUntilVisible(tester, find.text('Restore preset defaults'));
      await _expectAccessibilityGuidelines(tester, 'Appearance & display');

      await tester.tap(find.widgetWithText(OutlinedButton, 'Change'));
      await _pumpUntilVisible(tester, find.byType(MoneyLayoutPicker));
      expect(find.byType(MoneyLayoutPicker), findsOneWidget);
      await _expectAccessibilityGuidelines(tester, 'Layout picker');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
