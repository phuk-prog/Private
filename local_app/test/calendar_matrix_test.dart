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

  Finder calendarPageScroll() => find.descendant(
    of: find.byKey(const Key('calendar-page-scroll')),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          widget.physics is! NeverScrollableScrollPhysics &&
          (widget.axisDirection == AxisDirection.down ||
              widget.axisDirection == AxisDirection.up),
      description: 'vertical Calendar scrollable',
    ),
  );

  Finder daySemantics() => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.button == true &&
        (widget.properties.label ?? '').contains('End-of-day balance'),
    description: 'calendar day semantics',
  );

  testWidgets(
    'all presets keep EOD, weekday header, Add and closing balance without old zoom chrome',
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
          // Colour Blocks opens on Home; its calendar is one tap away.
          if (layout.isColourBlocks) {
            await tester.tap(find.text('Calendar').last);
            await tester.pumpAndSettle();
          }

          // Colour Blocks shows the balance once at the top and in the day
          // panel instead of repeating it in every phone day cell.
          if (layout.isColourBlocks && size.width == 390) continue;

          expect(
            find.descendant(of: daySemantics(), matching: find.text('Balance')),
            findsWidgets,
            reason: '${layout.name} must keep balance labels in day cells.',
          );
          expect(daySemantics(), findsWidgets);
          if (size.width == 390) {
            final dayHeight = tester.getSize(daySemantics().first).height;
            expect(dayHeight, greaterThanOrEqualTo(48));
            expect(
              dayHeight,
              lessThan(120),
              reason: '${layout.name} must use compact readable day cards.',
            );
          }
          for (final weekday in const [
            'Mon',
            'Tue',
            'Wed',
            'Thu',
            'Fri',
            'Sat',
            'Sun',
          ]) {
            expect(find.text(weekday), findsOneWidget);
          }
          expect(find.byTooltip('Zoom in'), findsNothing);
          expect(find.byTooltip('Zoom out'), findsNothing);
          expect(find.text('Fit'), findsNothing);
          expect(find.text('Low balance threshold'), findsNothing);
          expect(
            find.byTooltip('Add'),
            findsWidgets,
            reason:
                '${layout.name} must expose a primary Add action before scrolling.',
          );

          await tester.scrollUntilVisible(
            find.text('Monthly closing balance'),
            500,
            scrollable: calendarPageScroll(),
          );
          expect(find.text('Monthly closing balance'), findsOneWidget);
          expect(find.text('Monthly opening balance'), findsOneWidget);
          expect(
            tester.getCenter(find.text('Monthly opening balance')).dx,
            lessThan(tester.getCenter(find.text('Monthly closing balance')).dx),
          );
          final weekdayHeader = find.byKey(
            const Key('calendar-weekday-header'),
          );
          expect(weekdayHeader, findsOneWidget);
          final weekdayRect = tester.getRect(weekdayHeader);
          final monthRect = tester.getRect(
            find.byKey(const Key('calendar-month-selector')),
          );
          expect(monthRect.bottom, lessThanOrEqualTo(weekdayRect.top));
          expect(
            weekdayRect.bottom,
            greaterThan(0),
            reason:
                '${layout.name} weekday header must remain visible while scrolling the month.',
          );
          expect(
            weekdayRect.top,
            lessThan(size.height),
            reason:
                '${layout.name} weekday header must remain inside the Calendar viewport.',
          );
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
    expect(labels.any((label) => label.contains('1 payment')), true);
    final countBadge = find.byKey(
      ValueKey(
        'calendar-payment-count-${monthStart.year}-${monthStart.month}-1',
      ),
    );
    expect(countBadge, findsOneWidget);
    expect(
      (tester.widget<Container>(countBadge).decoration as BoxDecoration).shape,
      BoxShape.circle,
    );
    expect(
      find.descendant(of: countBadge, matching: find.text('1')),
      findsOneWidget,
    );
    expect(labels.any((label) => label.contains('Total adjustment')), true);
    expect(
      labels.any((label) => label.contains('Low balance: below threshold')),
      true,
    );
    expect(labels.any((label) => label.contains('End-of-day balance')), true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty calendar exposes a direct Add balance check action', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await launch(tester);
    await tester.scrollUntilVisible(
      find.text('Monthly opening balance'),
      500,
      scrollable: calendarPageScroll(),
    );
    expect(find.text('No balance entered yet'), findsOneWidget);
    expect(find.text('Add balance check'), findsOneWidget);
  });

  testWidgets('day details expose normal actions as well as long press', (
    tester,
  ) async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    store.addAnchor(
      BalanceAnchor(
        date: monthStart.subtract(const Duration(days: 1)),
        totalCents: 100000,
      ),
    );
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await launch(tester);

    await tester.tap(find.byTooltip('Today'));
    await tester.pumpAndSettle();
    final todayKey = ValueKey(
      'calendar-day-${now.year}-${now.month}-${now.day}',
    );
    // Centred, so the navigation bar never covers the last week of a month.
    await Scrollable.ensureVisible(
      tester.element(find.byKey(todayKey)),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(todayKey));
    await tester.pumpAndSettle();

    expect(find.text('Day breakdown'), findsOneWidget);
    expect(find.text('Money out'), findsOneWidget);
    expect(find.text('Money in'), findsOneWidget);
    expect(find.text('Balance check'), findsOneWidget);
  });

  testWidgets('month title opens a direct month and year picker', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await launch(tester);

    await tester.tap(find.byTooltip('Choose month'));
    await tester.pumpAndSettle();

    expect(find.text('Choose month'), findsOneWidget);
    expect(find.byTooltip('Previous year'), findsOneWidget);
    expect(find.byTooltip('Next year'), findsOneWidget);
    for (final month in const [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ]) {
      expect(find.text(month), findsOneWidget);
    }
  });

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
