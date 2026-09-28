import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/layout_designs.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/secure_auth.dart';

Future<void> _expectAccessibilityGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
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
      await tester.pumpAndSettle();

      await _expectAccessibilityGuidelines(tester);
      for (final destination in const [
        'Recurring',
        'Balance',
        'Debts',
        'Settings',
      ]) {
        await tester.tap(find.text(destination).last);
        await tester.pumpAndSettle();
        await _expectAccessibilityGuidelines(tester);
      }
    },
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
    await tester.pumpAndSettle();

    expect(find.text('Welcome to Money Calendar'), findsOneWidget);
    await _expectAccessibilityGuidelines(tester);
  });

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
    await tester.pumpAndSettle();

    expect(find.text('Unlock'), findsOneWidget);
    expect(find.text('PIN'), findsOneWidget);
    await _expectAccessibilityGuidelines(tester);
  });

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
      await tester.pumpAndSettle();
      await expectLater(
        tester,
        meetsGuideline(textContrastGuideline),
        reason:
            '${layout.name} high-contrast Calendar must meet rendered text contrast.',
      );
      expect(tester.takeException(), isNull);
    }
  });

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
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();

      final settingsScroll = find.byType(Scrollable).hitTestable().first;
      await tester.scrollUntilVisible(
        find.text('Backup & sync'),
        280,
        scrollable: settingsScroll,
      );
      await tester.tap(find.text('Backup & sync'));
      await tester.pumpAndSettle();
      expect(find.text('Create Recovery Backup'), findsOneWidget);
      expect(find.text('Restore Recovery Backup'), findsOneWidget);
      await _expectAccessibilityGuidelines(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Appearance & display'),
        -280,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.tap(find.text('Appearance & display').last);
      await tester.pumpAndSettle();
      await _expectAccessibilityGuidelines(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Change'));
      await tester.pumpAndSettle();
      expect(find.byType(MoneyLayoutPicker), findsOneWidget);
      await _expectAccessibilityGuidelines(tester);
    },
  );
}
