import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/services/local_diagnostics.dart';

void main() {
  testWidgets('fresh database starts with onboarding', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390,844));
    final dir=Directory.systemTemp.createTempSync('money_calendar_onboarding_');
    final db=(await tester.runAsync<LocalDatabase>(
      ()=>LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if(dir.existsSync())dir.deleteSync(recursive:true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(MoneyCalendarApp(store:db));
    await tester.pump();

    expect(find.text('Welcome to Money Calendar'),findsOneWidget);
    expect(find.text('Start setup'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  test('bootstrap preserves a successful pre-database unlock for the app shell', () {
    final source=File('lib/app/bootstrap.dart').readAsStringSync();
    expect(source,contains('initiallyUnlocked: _databaseOpenedInitiallyUnlocked'));
    expect(source,isNot(contains('initiallyUnlocked: false,\n    );')));
  });

  testWidgets('completed onboarding opens Calendar and marks usable startup', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390,844));
    final dir=Directory.systemTemp.createTempSync('money_calendar_empty_shell_');
    final db=(await tester.runAsync<LocalDatabase>(
      ()=>LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);
    final startupSnapshot=db.financialSnapshot;

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if(dir.existsSync())dir.deleteSync(recursive:true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(MoneyCalendarApp(store:db));
    await tester.pump();
    await tester.pump();

    expect(find.text('Opening balance'),findsOneWidget);
    expect(find.byType(NavigationBar),findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(db.lastSuccessfulStartup,isNotNull);
    expect(db.automaticBackupDays,0);
    expect(
      identical(db.financialSnapshot,startupSnapshot),
      true,
      reason:'Home startup must reuse the snapshot already loaded by database open.',
    );
    expect(tester.takeException(),isNull);
  });

  testWidgets('primary surfaces meet core Flutter accessibility guidelines', (tester) async {
    final semantics=tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(390,844));
    final dir=Directory.systemTemp.createTempSync('money_calendar_a11y_');
    final db=(await tester.runAsync<LocalDatabase>(
      ()=>LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);

    addTearDown(() async {
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if(dir.existsSync())dir.deleteSync(recursive:true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      MoneyCalendarApp(store:db,initiallyUnlocked:true),
    );
    await tester.pumpAndSettle();

    for(final destination in const <String>[
      'Calendar',
      'Recurring',
      'Balance',
      'Debts',
      'Settings',
    ]){
      if(destination!='Calendar'){
        await tester.tap(find.text(destination).last);
        await tester.pumpAndSettle();
      }
      await expectLater(tester,meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester,meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester,meetsGuideline(textContrastGuideline));
      expect(tester.takeException(),isNull);
    }
  });

  testWidgets('privacy hiding preserves mounted primary navigation state', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390,844));
    final dir=Directory.systemTemp.createTempSync('money_calendar_privacy_state_');
    final db=(await tester.runAsync<LocalDatabase>(
      ()=>LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);
    db.setScreenPrivacyEnabled(true);

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if(dir.existsSync())dir.deleteSync(recursive:true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      MoneyCalendarApp(store:db,initiallyUnlocked:true),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Recurring').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byKey(const Key('app-lock-overlay')),findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
  });

  testWidgets('recoverable async error signal is visible and keeps app usable', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390,844));
    final dir=Directory.systemTemp.createTempSync('money_calendar_recoverable_error_');
    final db=(await tester.runAsync<LocalDatabase>(
      ()=>LocalDatabase.openAtPath(
        '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
      ),
    ))!;
    db.setOnboardingComplete(true);

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if(dir.existsSync())dir.deleteSync(recursive:true);
      await tester.binding.setSurfaceSize(null);
    });

    await tester.pumpWidget(
      MoneyCalendarApp(store:db,initiallyUnlocked:true),
    );
    await tester.pumpAndSettle();

    LocalDiagnostics.requestUiRecovery(
      context:'A synthetic asynchronous operation failed locally.',
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.textContaining('synthetic asynchronous operation'),
      findsOneWidget,
    );
    expect(find.text('Money Calendar'),findsOneWidget);
    expect(find.byTooltip('Dismiss recovery notice'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });


  test('named startup and layout regression scenarios stay documented', () {
    final source=File(
      '../docs/STARTUP_LAYOUT_REGRESSION_SCENARIOS.md',
    ).readAsStringSync();
    expect(source,contains('MC-STARTUP-001'));
    expect(source,contains('MC-LAYOUT-001'));
    expect(source,contains('MC-STARTUP-002'));
    expect(source,contains('eager five-tab startup'));
    expect(source,contains('layout-picker rebuild freeze'));
    expect(source,contains('startup test frame-settling timeout'));
  });


}
