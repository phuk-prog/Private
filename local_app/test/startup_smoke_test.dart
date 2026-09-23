import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  testWidgets('empty calendar opens the main shell and every primary tab', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final dir=await Directory.systemTemp.createTemp('money_calendar_empty_shell_');
    final db=await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}money_calendar.sqlite',
    );

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      db.close();
      if(await dir.exists())await dir.delete(recursive:true);
      await tester.binding.setSurfaceSize(null);
    });

    Future<void> pumpUi() async {
      // Avoid pumpAndSettle: Material widgets can keep scheduling benign frames
      // after the screen is already interactive.
      await tester.pump();
      await tester.pump(const Duration(milliseconds:250));
    }

    await tester.pumpWidget(MoneyCalendarApp(store:db));
    await pumpUi();

    expect(find.text('Start with an empty calendar'),findsOneWidget);
    expect(tester.takeException(),isNull);

    await tester.tap(find.text('Start with an empty calendar'));
    await pumpUi();

    expect(find.text('Opening balance'),findsOneWidget);
    expect(tester.takeException(),isNull);

    for(var index=1;index<5;index++){
      final bar=tester.widget<NavigationBar>(find.byType(NavigationBar));
      bar.onDestinationSelected?.call(index);
      await pumpUi();
      expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,index);
      expect(tester.takeException(),isNull);
    }
  });
}
