import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  testWidgets(
    'empty calendar opens the main Calendar shell',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final dir=Directory.systemTemp.createTempSync('money_calendar_empty_shell_');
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

      expect(find.text('Start with an empty calendar'),findsOneWidget);
      expect(tester.takeException(),isNull);

      await tester.tap(find.text('Start with an empty calendar'));
      await tester.pump();

      expect(find.text('Opening balance'),findsOneWidget);
      expect(find.byType(NavigationBar),findsOneWidget);
      expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,0);
      expect(tester.takeException(),isNull);
    },
    timeout:const Timeout(Duration(seconds:60)),
  );
}
