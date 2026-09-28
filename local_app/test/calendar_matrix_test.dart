import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/layout_designs.dart';
import 'package:money_calendar/main.dart';
import 'package:money_calendar/models.dart';

void main() {
  late Directory directory;
  late LocalDatabase store;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync(
      'money_calendar_calendar_matrix_',
    );
    store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}calendar-matrix.sqlite',
    );
    store.setOnboardingComplete(true);
  });

  tearDown(() {
    store.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  void configureSurface(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
  }

  Future<void> launch(
    WidgetTester tester, {
    int layout = 0,
    Size size = const Size(390, 844),
  }) async {
    configureSurface(tester, size);
    store.setLayoutStyle(layout);
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
  }

  Finder calendarScroll() {
    final pageList = find
        .ancestor(
          of: find.byType(InteractiveViewer),
          matching: find.byType(ListView),
        )
        .first;
    return find
        .descendant(of: pageList, matching: find.byType(Scrollable))
        .first;
  }

  Finder daySemantics() => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.button == true &&
        (widget.properties.label ?? '').contains('End-of-day balance'),
    description: 'calendar day semantics',
  );

  testWidgets(
    'all presets preserve EOD threshold and closing balance at phone and wide sizes',
    (tester) async {
      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month, 1);
      store.addAnchor(
        BalanceAnchor(
          date: monthStart.subtract(const Duration(days: 1)),
          totalCents: 9876543210,
        ),
      );
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final layout in moneyLayouts) {
        for (final size in const [Size(390, 844), Size(1200, 760)]) {
          await launch(tester, layout: layout.id, size: size);

          expect(
            find.text('EOD'),
            findsWidgets,
            reason: '${layout.name} must keep EOD labels in day cells.',
          );
          expect(daySemantics(), findsWidgets);

          final scroll = calendarScroll();
          await tester.scrollUntilVisible(
            find.text('Low balance threshold'),
            600,
            scrollable: scroll,
          );
          expect(find.text('Low balance threshold'), findsOneWidget);

          await tester.scrollUntilVisible(
            find.text('Closing balance'),
            500,
            scrollable: scroll,
          );
          expect(find.text('Closing balance'), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason:
                '${layout.name} at ${size.width.toInt()}×${size.height.toInt()} must not overflow.',
          );
        }
      }
    },
  );

  testWidgets('unknown zero negative and busy-day states remain explicit', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await launch(tester);
    expect(
      tester.widget<Semantics>(daySemantics().first).properties.label,
      contains('End-of-day balance unknown'),
    );

    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    store.addAnchor(
      BalanceAnchor(
        date: monthStart.subtract(const Duration(days: 1)),
        totalCents: 0,
      ),
    );
    store.addOneOff(
      OneOffTransaction(
        date: monthStart,
        name: 'Synthetic busy-day bill',
        amountCents: -1234,
      ),
    );
    store.setLowBalanceThresholdCents(0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await launch(tester);
    final labels = <String>[
      for (final element in daySemantics().evaluate())
        (element.widget as Semantics).properties.label ?? '',
    ];
    expect(labels.any((label) => label.contains('1 event')), true);
    expect(
      labels.any((label) => label.contains('Low balance: below threshold')),
      true,
    );
    expect(labels.any((label) => label.contains('End-of-day balance')), true);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Calendar reaches high zoom and Fit returns to one hundred percent',
    (tester) async {
      final now = DateTime.now();
      store.addAnchor(
        BalanceAnchor(
          date: DateTime(
            now.year,
            now.month,
            1,
          ).subtract(const Duration(days: 1)),
          totalCents: 100000,
        ),
      );
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await launch(tester);

      for (var i = 0; i < 6; i++) {
        await tester.tap(find.byTooltip('Zoom in'));
        await tester.pump();
      }
      expect(find.text('250%'), findsOneWidget);

      await tester.tap(find.text('Fit'));
      await tester.pump();
      expect(find.text('100%'), findsOneWidget);
    },
  );

  testWidgets('month navigation represents February and a 31-day month', (
    tester,
  ) async {
    final now = DateTime.now();
    store.addAnchor(
      BalanceAnchor(
        date: DateTime(
          now.year,
          now.month,
          1,
        ).subtract(const Duration(days: 1)),
        totalCents: 100000,
      ),
    );
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await launch(tester);

    DateTime cursor = DateTime(now.year, now.month, 1);
    var february = DateTime(cursor.year, 2, 1);
    if (february.isBefore(cursor)) february = DateTime(cursor.year + 1, 2, 1);
    final toFebruary =
        (february.year - cursor.year) * 12 + february.month - cursor.month;
    for (var i = 0; i < toFebruary; i++) {
      await tester.tap(find.byTooltip('Next month'));
      await tester.pump();
    }
    expect(
      find.byKey(ValueKey('calendar-day-${february.year}-2-28')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Next month'));
    await tester.pump();
    final march = DateTime(february.year, 3, 1);
    expect(
      find.byKey(ValueKey('calendar-day-${march.year}-3-31')),
      findsOneWidget,
    );
  });
}
