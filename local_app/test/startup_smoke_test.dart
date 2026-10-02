import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/services/local_diagnostics.dart';

Future<void> _pumpUntilVisible(
  WidgetTester tester,
  Finder finder, {
  int maxPumps = 80,
}) async {
  for (var pump = 0; pump < maxPumps; pump++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync<void>(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
  }
  fail('UI did not become ready for $finder after $maxPumps bounded pumps.');
}

void main() {
  testWidgets('fresh database starts with onboarding', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final dir = Directory.systemTemp.createTempSync(
      'money_calendar_onboarding_',
    );
    final db = (await tester.runAsync<LocalDatabase>(
      () => LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(MoneyCalendarApp(store: db));
    await tester.pump();

    expect(find.text('Welcome to Money Calendar'), findsOneWidget);
    expect(find.text('Start setup'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'bootstrap preserves a successful pre-database unlock for the app shell',
    () {
      final source = File('lib/app/bootstrap.dart').readAsStringSync();
      expect(
        source,
        contains('initiallyUnlocked: _databaseOpenedInitiallyUnlocked'),
      );
      expect(source, isNot(contains('initiallyUnlocked: false,\n    );')));
    },
  );

  testWidgets('completed onboarding opens Calendar and marks usable startup', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final dir = Directory.systemTemp.createTempSync(
      'money_calendar_empty_shell_',
    );
    final db = (await tester.runAsync<LocalDatabase>(
      () => LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);
    final startupSnapshot = db.financialSnapshot;
    expect(
      db.financialSnapshotLoadCountForTesting,
      1,
      reason: 'Database open must perform exactly one full snapshot load.',
    );

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(MoneyCalendarApp(store: db));
    await tester.pump();
    await tester.pump();

    expect(find.byTooltip('Choose month'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(db.lastSuccessfulStartup, isNotNull);
    expect(db.automaticBackupDays, 0);
    expect(
      identical(db.financialSnapshot, startupSnapshot),
      true,
      reason:
          'Home startup must reuse the snapshot already loaded by database open.',
    );
    expect(
      db.financialSnapshotLoadCountForTesting,
      1,
      reason:
          'The first usable Calendar frame must not decode a second full snapshot.',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'pre-database Recovery Mode identifies phase and requires preview',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PreDatabaseRecoveryPanel(
            phase: 'database_key',
            failureType: 'DatabaseKeyUnavailableException',
            failureMessage: 'The encrypted database key could not be read.',
            onCancel: () {},
            onRecovered: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recovery Mode'), findsOneWidget);
      expect(
        find.text('Startup phase: Database encryption key'),
        findsOneWidget,
      );
      expect(find.text('Choose Recovery Backup'), findsOneWidget);
      expect(find.text('Verify & preview'), findsOneWidget);
      expect(find.text('Export startup diagnostics'), findsOneWidget);
      expect(
        find.textContaining('review its record counts before'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Verify & preview'));
      await tester.pump();
      await tester.tap(find.text('Verify & preview'));
      await tester.pump();
      expect(find.text('Choose a Recovery Backup first.'), findsOneWidget);
      expect(find.text('Restore this verified backup'), findsNothing);
    },
  );

  testWidgets(
    'persisted recovery-required marker opens Recovery Mode before database',
    (tester) async {
      final markerDir = Directory.systemTemp.createTempSync(
        'money_calendar_bootstrap_recovery_marker_',
      );
      addTearDown(() async {
        LocalDiagnostics.clearRecoveryRequiredForTesting();
        await tester.pumpWidget(const SizedBox.shrink());
        if (markerDir.existsSync()) markerDir.deleteSync(recursive: true);
      });

      await tester.runAsync<void>(
        () => LocalDiagnostics.requireRecovery(
          operation: 'Excel import',
          message: 'The live database could not be verified.',
          failureType: 'SyntheticFailure',
          directory: markerDir,
        ),
      );
      LocalDiagnostics.clearRecoveryRequiredForTesting();

      await tester.pumpWidget(
        MoneyCalendarBootstrap(recoveryMarkerDirectory: markerDir),
      );
      await _pumpUntilVisible(tester, find.text('Recovery Mode'));

      expect(find.text('Recovery Mode'), findsOneWidget);
      expect(
        find.text('Startup phase: Previous unverified rollback'),
        findsOneWidget,
      );
      expect(find.text('Verify & preview'), findsOneWidget);
      expect(find.text('Back'), findsNothing);
      expect(
        LocalDiagnostics.recoveryRequiredNotifier.value?.operation,
        'Excel import',
      );
    },
  );

  testWidgets('recovery-required state blocks normal financial UI', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final dir = Directory.systemTemp.createTempSync(
      'money_calendar_recovery_required_',
    );
    final db = (await tester.runAsync<LocalDatabase>(
      () => LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);
    LocalDiagnostics.clearRecoveryRequiredForTesting();

    addTearDown(() async {
      LocalDiagnostics.clearRecoveryRequiredForTesting();
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      MoneyCalendarApp(store: db, initiallyUnlocked: true),
    );
    await _pumpUntilVisible(tester, find.byTooltip('Choose month'));
    expect(find.byTooltip('Choose month'), findsOneWidget);

    await tester.runAsync<void>(
      () => LocalDiagnostics.requireRecovery(
        operation: 'Synthetic rollback failure',
        message: 'The live database could not be verified.',
        failureType: 'SyntheticFailure',
        directory: dir,
      ),
    );
    await _pumpUntilVisible(tester, find.text('Recovery required'));

    expect(find.text('Recovery required'), findsOneWidget);
    expect(find.byTooltip('Choose month'), findsNothing);
    expect(find.text('Export privacy-safe diagnostics'), findsOneWidget);

    LocalDiagnostics.requestUiRecovery();
    await _pumpUntilVisible(tester, find.text('Recovery required'));
    expect(find.text('Recovery required'), findsOneWidget);
    expect(find.byTooltip('Choose month'), findsNothing);
  });

  testWidgets(
    'privacy overlay covers root dialogs and preserves them on resume',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync(
        'money_calendar_dialog_lock_',
      );
      final db = (await tester.runAsync<LocalDatabase>(
        () => LocalDatabase.openAtPath(
          '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
        ),
      ))!;
      db.setOnboardingComplete(true);
      db.setScreenPrivacyEnabled(true);
      addTearDown(() async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        db.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      await tester.pumpWidget(
        MoneyCalendarApp(store: db, initiallyUnlocked: true),
      );
      await tester.pumpAndSettle();
      var taps = 0;
      showDialog<void>(
        context: tester.element(find.byTooltip('Choose month')),
        builder: (_) => AlertDialog(
          title: const Text('Private financial dialog'),
          actions: [
            TextButton(
              onPressed: () => taps++,
              child: const Text('Private action'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Private action').hitTestable(), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byKey(const Key('app-lock-overlay')), findsOneWidget);
      expect(find.text('Private action').hitTestable(), findsNothing);
      expect(taps, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Private action').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Private action'));
      expect(taps, 1);
      LocalDiagnostics.requestUiRecovery();
      await tester.pumpAndSettle();
      expect(find.text('Private financial dialog'), findsNothing);
      expect(find.byTooltip('Choose month'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      LocalDiagnostics.requestUiRecovery();
      await tester.pump();
      expect(find.byKey(const Key('app-lock-overlay')), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('privacy overlay securely covers a route-backed settings page', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final dir = Directory.systemTemp.createTempSync(
      'money_calendar_settings_route_lock_',
    );
    final db = (await tester.runAsync<LocalDatabase>(
      () => LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);
    db.setScreenPrivacyEnabled(true);
    addTearDown(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      MoneyCalendarApp(store: db, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    final settingsList = find.byKey(const Key('settings-list'));
    expect(settingsList, findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Security & privacy'),
      settingsList,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Security & privacy'));
    await tester.pumpAndSettle();
    expect(find.text('Encrypted local database'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byKey(const Key('app-lock-overlay')), findsOneWidget);
    expect(find.text('Encrypted local database').hitTestable(), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Encrypted local database'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('privacy hiding preserves mounted primary navigation state', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final dir = Directory.systemTemp.createTempSync(
      'money_calendar_privacy_state_',
    );
    final db = (await tester.runAsync<LocalDatabase>(
      () => LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);
    db.setScreenPrivacyEnabled(true);

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      MoneyCalendarApp(store: db, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Recurring').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );

    for (var pass = 0; pass < 4; pass++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byKey(const Key('app-lock-overlay')), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('repeated pre-ready startup phases enter Recovery Mode', (
    tester,
  ) async {
    final markerDir = Directory.systemTemp.createTempSync(
      'money_calendar_startup_loop_',
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      if (markerDir.existsSync()) markerDir.deleteSync(recursive: true);
    });

    await tester.runAsync<void>(() async {
      for (var failure = 0; failure < 3; failure++) {
        await LocalDiagnostics.recordStartupPhase(
          'database_open',
          directory: markerDir,
        );
        await LocalDiagnostics.recordStartupPhase(
          'secure_storage',
          directory: markerDir,
        );
      }
    });
    await tester.pumpWidget(
      MoneyCalendarBootstrap(recoveryMarkerDirectory: markerDir),
    );
    await _pumpUntilVisible(tester, find.text('Recovery Mode'));
    expect(find.text('Recovery Mode'), findsOneWidget);
    expect(find.textContaining('repeated startup failures'), findsOneWidget);
    expect(find.text('Choose Recovery Backup'), findsOneWidget);
    expect(find.text('Verify & preview'), findsOneWidget);
  });
}
