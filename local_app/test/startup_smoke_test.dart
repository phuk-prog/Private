import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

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
}
