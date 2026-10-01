import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  late Directory directory;
  late LocalDatabase store;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync(
      'money_calendar_horizontal_calendar_',
    );
    store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}horizontal.sqlite',
    );
    store.setOnboardingComplete(true);
  });

  tearDown(() {
    store.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> launch(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'compact phone scrolls weekday columns horizontally without zooming',
    (tester) async {
      await launch(tester, const Size(360, 780));

      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.byTooltip('Zoom in'), findsNothing);
      expect(find.byTooltip('Zoom out'), findsNothing);

      final horizontal = find.byKey(const Key('calendar-horizontal-scroll'));
      expect(horizontal, findsOneWidget);
      final scroller = tester.widget<SingleChildScrollView>(horizontal);
      expect(scroller.scrollDirection, Axis.horizontal);
      expect(scroller.controller, isNotNull);
      expect(scroller.controller!.position.maxScrollExtent, greaterThan(0));

      for (final weekday in const [
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ]) {
        expect(
          find.ancestor(of: find.text(weekday), matching: horizontal),
          findsOneWidget,
        );
      }

      final before = scroller.controller!.offset;
      final scrollRect = tester.getRect(horizontal);
      final dragStart = Offset(scrollRect.center.dx, scrollRect.top + 60);
      await tester.dragFrom(dragStart, const Offset(-180, 0));
      await tester.pumpAndSettle();
      expect(scroller.controller!.offset, greaterThan(before));
    },
  );

  testWidgets('wide calendar fits all seven weekday columns without overflow', (
    tester,
  ) async {
    await launch(tester, const Size(1200, 760));

    final horizontal = find.byKey(const Key('calendar-horizontal-scroll'));
    expect(horizontal, findsOneWidget);
    final scroller = tester.widget<SingleChildScrollView>(horizontal);
    expect(scroller.controller, isNotNull);
    expect(scroller.controller!.position.maxScrollExtent, 0);
  });
}
