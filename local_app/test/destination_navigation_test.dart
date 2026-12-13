import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/main.dart';

Future<void> _pumpUi(WidgetTester tester, {int frames = 8}) async {
  for (var frame = 0; frame < frames; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets(
    'rail and drawer navigation participate in deterministic focus groups',
    (tester) async {
      for (final scenario in <({int layout, double width, String family})>[
        (layout: 9, width: 1100, family: 'rail'),
        (layout: 10, width: 390, family: 'drawer'),
      ]) {
        final directory = Directory.systemTemp.createTempSync(
          'focus_navigation_',
        );
        final store = (await tester.runAsync<LocalDatabase>(
          () => LocalDatabase.openAtPath('${directory.path}/test.sqlite'),
        ))!;
        store.setOnboardingComplete(true);
        store.setLayoutStyle(scenario.layout);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(scenario.width, 1000);

        await tester.pumpWidget(
          MoneyCalendarApp(store: store, initiallyUnlocked: true),
        );
        await _pumpUi(tester);

        if (scenario.family == 'drawer') {
          await tester.tap(find.byTooltip('Open navigation menu'));
          await _pumpUi(tester);
          expect(
            find.ancestor(
              of: find.byType(NavigationDrawer),
              matching: find.byType(FocusTraversalGroup),
            ),
            findsWidgets,
          );
          Navigator.of(tester.element(find.byType(NavigationDrawer))).pop();
          await _pumpUi(tester);
        } else {
          expect(
            find.ancestor(
              of: find.byType(NavigationRail),
              matching: find.byType(FocusTraversalGroup),
            ),
            findsWidgets,
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        store.close();
        directory.deleteSync(recursive: true);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    },
  );

  testWidgets(
    'wide rail collapses to phone navigation without losing destination or draft',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'navigation_resize_',
      );
      final store = (await tester.runAsync<LocalDatabase>(
        () => LocalDatabase.openAtPath('${directory.path}/test.sqlite'),
      ))!;
      store.setOnboardingComplete(true);
      store.setLayoutStyle(9);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 1000);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        store.close();
        directory.deleteSync(recursive: true);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      await _pumpUi(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Recurring'),
        ),
      );
      await _pumpUi(tester);

      final paymentName = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Payment name',
      );
      await tester.enterText(paymentName, 'Resize draft');

      tester.view.physicalSize = const Size(390, 844);
      await _pumpUi(tester);

      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(
        tester.widget<TextField>(paymentName).controller?.text,
        'Resize draft',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('drawer Back closes navigation before leaving app content', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('navigation_back_');
    final store = (await tester.runAsync<LocalDatabase>(
      () => LocalDatabase.openAtPath('${directory.path}/test.sqlite'),
    ))!;
    store.setOnboardingComplete(true);
    store.setLayoutStyle(10);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      store.close();
      directory.deleteSync(recursive: true);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await _pumpUi(tester);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await _pumpUi(tester);
    expect(find.byType(NavigationDrawer), findsOneWidget);

    await tester.binding.handlePopRoute();
    await _pumpUi(tester);

    expect(find.byType(NavigationDrawer), findsNothing);
    expect(find.byTooltip('Choose month'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in <({int layout, double width, String family})>[
    (layout: 1, width: 390, family: 'bottom'),
    (layout: 3, width: 390, family: 'top'),
    (layout: 8, width: 390, family: 'floating'),
    (layout: 10, width: 390, family: 'drawer'),
    (layout: 9, width: 1100, family: 'rail'),
    (layout: 0, width: 1100, family: 'side'),
  ]) {
    testWidgets(
      '${scenario.family} navigation opens the matching destination',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync('destinations_');
        final store = (await tester.runAsync<LocalDatabase>(
          () => LocalDatabase.openAtPath('${directory.path}/test.sqlite'),
        ))!;
        store.setOnboardingComplete(true);
        store.setLayoutStyle(scenario.layout);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(scenario.width, 1000);
        addTearDown(() async {
          store.close();
          directory.deleteSync(recursive: true);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MoneyCalendarApp(store: store, initiallyUnlocked: true),
        );
        await _pumpUi(tester);
        Future<void> select(String label) async {
          if (scenario.family == 'drawer') {
            await tester.tap(find.byTooltip('Open navigation menu'));
            await _pumpUi(tester);
            await tester.tap(
              find.descendant(
                of: find.byType(NavigationDrawer),
                matching: find.text(label),
              ),
            );
          } else if (scenario.family == 'rail' || scenario.family == 'side') {
            await tester.tap(
              find.descendant(
                of: find.byType(NavigationRail),
                matching: find.text(label),
              ),
            );
          } else if (scenario.family == 'top') {
            await tester.tap(
              find.descendant(
                of: find.byType(AppBar),
                matching: find.text(label),
              ),
            );
          } else {
            await tester.tap(
              find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text(label),
              ),
            );
          }
          await _pumpUi(tester);
        }

        await select('Recurring');
        expect(find.text('Add recurring payment'), findsOneWidget);
        final paymentName = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Payment name',
        );
        await tester.enterText(paymentName, 'Synthetic draft');
        await select('Balance');
        expect(find.text('Accounts & Balance'), findsOneWidget);
        await select('Debts');
        expect(find.text('Add a debt'), findsOneWidget);
        await select('Settings');
        expect(find.text('Appearance & display'), findsOneWidget);
        await select('Recurring');
        expect(
          tester.widget<TextField>(paymentName).controller?.text,
          'Synthetic draft',
        );
        await select('Calendar');
        expect(find.byTooltip('Choose month'), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: '${scenario.family} navigation must not overflow.',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('contextual Balance jump returns to Calendar on Back', (
      tester,
    ) async {
      final directory = Directory.systemTemp.createTempSync('context_back_');
      final store = (await tester.runAsync<LocalDatabase>(
        () => LocalDatabase.openAtPath('${directory.path}/test.sqlite'),
      ))!;
      store.setOnboardingComplete(true);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        store.close();
        directory.deleteSync(recursive: true);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MoneyCalendarApp(store: store, initiallyUnlocked: true),
      );
      await _pumpUi(tester);

      final day = find
          .byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.button == true &&
                widget.properties.hint ==
                    'Tap to open day details. Long press for quick actions.',
          )
          .first;
      // The first day may sit in a horizontally scrolled-off column
      // (e.g. months starting on a Sunday), so bring it on screen first.
      await Scrollable.ensureVisible(tester.element(day), alignment: 0.5);
      await _pumpUi(tester);
      await tester.longPress(day);
      await _pumpUi(tester);
      await tester.tap(find.text('Balance check'));
      await _pumpUi(tester);
      expect(find.text('Accounts & Balance'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await _pumpUi(tester);
      expect(find.byTooltip('Choose month'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
    });

    testWidgets(
      'Back protects unsaved recurring draft and keeps it on cancel',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync('dirty_back_');
        final store = (await tester.runAsync<LocalDatabase>(
          () => LocalDatabase.openAtPath('${directory.path}/test.sqlite'),
        ))!;
        store.setOnboardingComplete(true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          store.close();
          directory.deleteSync(recursive: true);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MoneyCalendarApp(store: store, initiallyUnlocked: true),
        );
        await _pumpUi(tester);
        await tester.tap(find.text('Recurring').last);
        await _pumpUi(tester);

        final field = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Payment name',
        );
        await tester.enterText(field, 'Protected draft');
        await tester.pump();

        await tester.binding.handlePopRoute();
        await _pumpUi(tester);
        expect(find.text('Discard unsaved changes?'), findsOneWidget);

        await tester.tap(find.text('Keep editing'));
        await _pumpUi(tester);
        expect(
          tester.widget<TextField>(field).controller?.text,
          'Protected draft',
        );

        await tester.binding.handlePopRoute();
        await _pumpUi(tester);
        await tester.tap(find.text('Discard'));
        await _pumpUi(tester);
        expect(tester.widget<TextField>(field).controller?.text, '');
      },
    );

    test('Android manifest explicitly enables predictive Back callback', () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('android:enableOnBackInvokedCallback="true"'));
    });
  }
}
