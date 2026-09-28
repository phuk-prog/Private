import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

void main() {
  late Directory directory;
  late LocalDatabase store;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('money_calendar_pinch_');
    store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}pinch.sqlite',
    );
    store.setOnboardingComplete(true);
  });

  tearDown(() {
    store.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pumpAndSettle();
  }

  Finder pageList(Finder viewer) =>
      find.ancestor(of: viewer, matching: find.byType(ListView)).first;

  testWidgets('fit-scale one-finger drag leaves page scrolling enabled', (
    tester,
  ) async {
    await launch(tester);
    final viewer = find.byType(InteractiveViewer);
    await tester.ensureVisible(viewer);
    await tester.pump();
    final list = pageList(viewer);
    expect(
      tester.widget<ListView>(list).physics,
      isNot(isA<NeverScrollableScrollPhysics>()),
    );

    final gesture = await tester.startGesture(tester.getCenter(viewer));
    await tester.pump();
    expect(
      tester.widget<ListView>(list).physics,
      isNot(isA<NeverScrollableScrollPhysics>()),
    );
    await gesture.up();
  });

  testWidgets('two-pointer pinch owns page scroll until pointers end', (
    tester,
  ) async {
    await launch(tester);
    final viewer = find.byType(InteractiveViewer);
    await tester.ensureVisible(viewer);
    await tester.pump();
    final list = pageList(viewer);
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
      tester.widget<ListView>(list).physics,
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
      tester.widget<ListView>(list).physics,
      isNot(isA<NeverScrollableScrollPhysics>()),
    );
  });

  testWidgets(
    'zoomed one-pointer pan locks page and cancellation restores it',
    (tester) async {
      await launch(tester);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(find.text('125%'), findsOneWidget);

      final viewer = find.byType(InteractiveViewer);
      await tester.ensureVisible(viewer);
      await tester.pump();
      final list = pageList(viewer);
      final gesture = await tester.startGesture(
        tester.getCenter(viewer),
        pointer: 7,
      );
      await tester.pump();
      expect(
        tester.widget<ListView>(list).physics,
        isA<NeverScrollableScrollPhysics>(),
      );

      await gesture.moveBy(const Offset(45, 0));
      await tester.pump();
      await gesture.cancel();
      await tester.pump();
      expect(
        tester.widget<ListView>(list).physics,
        isNot(isA<NeverScrollableScrollPhysics>()),
      );
    },
  );
}
