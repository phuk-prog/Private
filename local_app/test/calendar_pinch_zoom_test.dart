import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  late Directory dir;
  late LocalDatabase store;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('money_calendar_pinch_');
    store = await LocalDatabase.openAtPath(
      '${dir.path}${Platform.pathSeparator}pinch.sqlite',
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
      MoneyCalendarApp(
        store: store,
        initiallyUnlocked: true,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'calendar page stops vertical scrolling while two pointers pinch the calendar',
    (tester) async {
      await launch(tester);

      final viewer = find.byType(InteractiveViewer);
      expect(viewer, findsOneWidget);

      final pageList = find.ancestor(
        of: viewer,
        matching: find.byType(ListView),
      );
      expect(pageList, findsOneWidget);
      expect(
        tester.widget<ListView>(pageList).physics,
        isNot(isA<NeverScrollableScrollPhysics>()),
      );

      final center = tester.getCenter(viewer);
      final first = await tester.startGesture(
        center + const Offset(-30, 0),
        pointer: 1,
      );
      final second = await tester.startGesture(
        center + const Offset(30, 0),
        pointer: 2,
      );
      await tester.pump();

      expect(
        tester.widget<ListView>(pageList).physics,
        isA<NeverScrollableScrollPhysics>(),
      );

      await first.moveTo(center + const Offset(-85, 0));
      await second.moveTo(center + const Offset(85, 0));
      await tester.pump();

      expect(find.text('100%'), findsNothing);

      await first.up();
      await second.up();
      await tester.pumpAndSettle();

      expect(
        tester.widget<ListView>(pageList).physics,
        isNot(isA<NeverScrollableScrollPhysics>()),
      );
    },
  );
}
