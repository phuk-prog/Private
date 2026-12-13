import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/app/app_metadata.dart';
import 'package:money_calendar/features/settings/settings_search_catalog.dart';
import 'package:money_calendar/main.dart';

Future<void> pumpFrames(WidgetTester tester) async {
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> backToSettings(WidgetTester tester) async {
  await tester.pageBack();
  for (var frame = 0; frame < 40; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (find.byTooltip('Back').evaluate().isEmpty) {
      expect(find.byKey(const Key('settings-list')), findsOneWidget);
      return;
    }
  }
  fail('Settings section did not finish closing after 40 frames.');
}

void main() {
  final destinations = <String, ({String title, String marker})>{
    'appearance': (
      title: 'Appearance & display',
      marker: 'Restore preset defaults',
    ),
    'accessibility': (title: 'Accessibility', marker: 'High contrast'),
    'calendar': (title: 'Calendar & planning', marker: 'Low balance threshold'),
    'money-region': (title: 'Money & regional settings', marker: 'Currency'),
    'security': (
      title: 'Security & privacy',
      marker: 'Protect screenshots and recent-app previews',
    ),
    'backup': (title: 'Backup & recovery', marker: 'Create Recovery Backup'),
    'sync': (title: 'Home Wi-Fi sync', marker: 'Home Wi-Fi sync'),
    'banking': (title: 'Connected banking', marker: 'Connected banking'),
    'updates': (title: 'Updates', marker: 'Open private builds on GitHub'),
    'data': (title: 'Data, import & export', marker: 'Export CSV report'),
    'history': (
      title: 'History & audit trail',
      marker: 'No recorded changes yet.',
    ),
    'notifications': (
      title: 'Notifications & reminders',
      marker: 'Reminders are unavailable in this build',
    ),
    'help': (title: 'Help & tutorial', marker: 'Offline help'),
    'diagnostics': (
      title: 'Diagnostics & app health',
      marker: 'Run integrity check',
    ),
    'about': (
      title: 'About & technical information',
      marker: 'Technical information',
    ),
    'danger': (title: 'Danger zone', marker: 'Reset financial data'),
  };

  Future<LocalDatabase> launch(
    WidgetTester tester,
    Size size,
    double scale,
  ) async {
    final directory = Directory.systemTemp.createTempSync('settings_routes_');
    final store = (await tester.runAsync(
      () => LocalDatabase.openAtPath('${directory.path}/synthetic.sqlite'),
    ))!;
    store.setOnboardingComplete(true);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      store.close();
      directory.deleteSync(recursive: true);
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    await tester.pumpWidget(
      MoneyCalendarApp(store: store, initiallyUnlocked: true),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Settings').last);
    await pumpFrames(tester);
    if (scale != 1) {
      // Preserve the real app while applying the platform accessibility scale.
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpFrames(tester);
    }
    return store;
  }

  testWidgets('About shows the injected release version and build', (
    tester,
  ) async {
    await launch(tester, const Size(390, 844), 1);
    await tester.tap(find.byType(TextField).first);
    await pumpFrames(tester);
    await tester.enterText(
      find.byType(TextField).last,
      'About & technical information',
    );
    await pumpFrames(tester);
    tester.testTextInput.hide();
    await tester.tap(find.byKey(const ValueKey('settings-search-about')));
    await pumpFrames(tester);
    expect(find.text('Money Calendar $appDisplayVersion'), findsOneWidget);
    expect(
      find.text('Android • build $appBuildCode • private local-first build'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final entry in settingsSearchEntries) {
    testWidgets('settings search opens ${entry.id} directly', (tester) async {
      final store = await launch(tester, const Size(390, 844), 1);
      final target = destinations[entry.id]!;
      final initialChannel = store.updateChannel;
      await tester.tap(find.byType(TextField).first);
      await pumpFrames(tester);
      await tester.enterText(find.byType(TextField).last, entry.title);
      await pumpFrames(tester);
      tester.testTextInput.hide();
      await tester.tap(find.byKey(ValueKey('settings-search-${entry.id}')));
      await pumpFrames(tester);
      expect(find.widgetWithText(AppBar, target.title), findsOneWidget);
      // Settings are lazily scrollable; markers exist within the section itself.
      if (entry.id == 'money-region') {
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is InputDecorator &&
                widget.decoration.labelText == 'Currency',
          ),
          findsOneWidget,
        );
      } else if (entry.id == 'history') {
        expect(find.byType(ListTile), findsWidgets);
        expect(find.text('Export CSV report'), findsNothing);
      } else {
        expect(find.text(target.marker), findsWidgets);
      }
      if (entry.id == 'notifications') {
        expect(find.text('Offline help'), findsNothing);
        expect(find.byType(SwitchListTile), findsNothing);
      }
      if (entry.id == 'diagnostics') {
        expect(find.text('Not checked'), findsOneWidget);
        expect(find.text('Problem found'), findsNothing);
      }
      if (entry.id == 'updates') {
        expect(find.text('Check for update'), findsNothing);
        expect(find.byType(DropdownButtonFormField<String>), findsNothing);
        expect(store.updateChannel, initialChannel);
      }
      if (entry.id == 'accessibility') {
        expect(find.text('Restore preset defaults'), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await backToSettings(tester);
      expect(find.byKey(const Key('settings-list')), findsOneWidget);
    });
  }

  for (final size in [const Size(320, 740), const Size(1100, 800)]) {
    for (final title in [
      'Notifications & reminders',
      'Diagnostics & app health',
    ]) {
      testWidgets('$title remains reachable at $size with large text', (
        tester,
      ) async {
        await launch(tester, size, 2);
        final list = find.descendant(
          of: find.byKey(const Key('settings-list')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                (widget.axisDirection == AxisDirection.down ||
                    widget.axisDirection == AxisDirection.up),
          ),
        );
        expect(list, findsOneWidget);
        try {
          await tester.scrollUntilVisible(
            find.text(title),
            100,
            scrollable: list,
            maxScrolls: 120,
          );
        } catch (_) {
          final position = tester.state<ScrollableState>(list).position;
          fail(
            'Target $title not found; offset=${position.pixels}, '
            'range=${position.minScrollExtent}..${position.maxScrollExtent}, '
            'viewport=${position.viewportDimension}',
          );
        }
        await tester.ensureVisible(find.text(title));
        await pumpFrames(tester);
        expect(find.text(title).hitTestable(), findsOneWidget);
        await tester.tap(find.text(title));
        await pumpFrames(tester);
        expect(find.widgetWithText(AppBar, title), findsOneWidget);
        expect(tester.takeException(), isNull);
        await backToSettings(tester);
        expect(find.byKey(const Key('settings-list')), findsOneWidget);
      });
    }
  }

  testWidgets(
    'accessibility controls update immediately and persist on reopen',
    (tester) async {
      final store = await launch(tester, const Size(390, 844), 1);
      await tester.tap(find.text('Accessibility'));
      await pumpFrames(tester);
      final toggle = find.widgetWithText(SwitchListTile, 'High contrast');
      expect(tester.widget<SwitchListTile>(toggle).value, false);
      await tester.tap(toggle);
      await pumpFrames(tester);
      expect(store.highContrast, true);
      expect(tester.widget<SwitchListTile>(toggle).value, true);
      await backToSettings(tester);
      await tester.tap(find.text('Accessibility'));
      await pumpFrames(tester);
      expect(tester.widget<SwitchListTile>(toggle).value, true);
      expect(tester.takeException(), isNull);
    },
  );
}
