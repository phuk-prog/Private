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
      'money_calendar_layout_matrix_',
    );
    store = await LocalDatabase.openAtPath(
      '${directory.path}${Platform.pathSeparator}layout-matrix.sqlite',
    );
    store.setOnboardingComplete(true);
    store.addAnchor(
      BalanceAnchor(date: DateTime.now(), totalCents: 1234567890),
    );
  });

  tearDown(() {
    store.close();
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    required Size size,
    required int layout,
    double textScale = 2.0,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    store.setLayoutStyle(layout);
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
  }

  testWidgets('all presets survive large system text on a phone', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    });

    for (final layout in moneyLayouts) {
      await pumpApp(tester, size: const Size(390, 844), layout: layout.id);
      // Colour Blocks opens on Home; its calendar is one tap away.
      if (layout.isColourBlocks) {
        await tester.tap(find.text('Calendar').last);
        await tester.pumpAndSettle();
      }
      expect(
        find.byTooltip('Choose month'),
        findsOneWidget,
        reason: '${layout.name} must keep Calendar usable at large text.',
      );
      final now = DateTime.now();
      final firstDay = DateTime(now.year, now.month, 1);
      final weekday = const [
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ][firstDay.weekday - 1];
      final firstDaySurface = find.byKey(
        ValueKey('calendar-day-surface-${now.year}-${now.month}-1'),
      );
      expect(
        tester.getCenter(find.text(weekday)).dx,
        closeTo(tester.getCenter(firstDaySurface).dx, 1),
        reason: '${layout.name} must align weekdays with enlarged day cards.',
      );
      expect(
        tester.takeException(),
        isNull,
        reason: '${layout.name} must not overflow/throw at large text.',
      );
    }
  });

  testWidgets('all presets fit a Pixel 8 with system bars', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 52, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 52, bottom: 24);
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    });

    for (final layout in moneyLayouts) {
      for (final textScale in const [1.0, 2.0]) {
        await pumpApp(
          tester,
          size: const Size(412, 915),
          layout: layout.id,
          textScale: textScale,
        );
        // Colour Blocks opens on Home; its calendar is one tap away.
        if (layout.isColourBlocks) {
          await tester.tap(find.text('Calendar').last);
          await tester.pumpAndSettle();
        }
        final month = find.byTooltip('Choose month');
        expect(month, findsOneWidget);
        expect(
          tester.getTopLeft(month).dy,
          greaterThanOrEqualTo(52),
          reason: '${layout.name} must stay below the status bar.',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '${layout.name} must not overflow at $textScale text.',
        );
      }
    }
  });

  testWidgets(
    'wide-focused presets expose a deliberate pinned-detail workspace only when wide',
    (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      });

      for (final layout in moneyLayouts.where((item) => item.wideFocused)) {
        await pumpApp(
          tester,
          size: const Size(1200, 700),
          layout: layout.id,
          textScale: 1.0,
        );
        expect(find.text('Pinned day details'), findsOneWidget);

        await pumpApp(
          tester,
          size: const Size(390, 844),
          layout: layout.id,
          textScale: 1.0,
        );
        expect(find.text('Pinned day details'), findsNothing);
        expect(find.byTooltip('Choose month'), findsOneWidget);
      }
    },
  );

  testWidgets(
    'wide-focused presets keep a safe landscape composition at large text',
    (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      });

      for (final layout in moneyLayouts.where((item) => item.wideFocused)) {
        await pumpApp(tester, size: const Size(1200, 700), layout: layout.id);
        expect(find.byTooltip('Choose month'), findsOneWidget);
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: '${layout.name} wide layout must reflow at large text.',
        );
      }
    },
  );
}
