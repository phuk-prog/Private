import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/layout_designs.dart';

void main() {
  test('layout catalogue has seventeen stable unique themed layouts', () {
    expect(moneyLayouts, hasLength(17));
    expect(
      moneyLayouts.map((x) => x.id).toList(),
      List<int>.generate(17, (i) => i),
    );
    expect(moneyLayouts.map((x) => x.name).toSet(), hasLength(17));
    expect(
      moneyLayouts.map((x) => x.motifIcon).toSet().length,
      greaterThanOrEqualTo(12),
    );
  });

  test('classic layout has been replaced by the approved Ocean Tide theme', () {
    final first = moneyLayout(0);
    expect(first.name, 'Ocean Tide');
    expect(first.navigation, MoneyLayoutNav.side);
    expect(first.calendarStructure, MoneyCalendarStructure.glass);
    expect(first.glassSurface, isTrue);
  });

  test('exactly two layouts are wide focused and use navigation rail', () {
    final wide = moneyLayouts.where((x) => x.wideFocused).toList();
    expect(wide, hasLength(2));
    expect(wide.every((x) => x.navigation == MoneyLayoutNav.rail), isTrue);
    expect(
      wide.every((x) => x.calendarStructure == MoneyCalendarStructure.wide),
      isTrue,
    );
  });

  test(
    'themes vary navigation, structures, add locations and button geometry',
    () {
      expect(
        moneyLayouts.map((x) => x.navigation).toSet().length,
        greaterThanOrEqualTo(5),
      );
      expect(
        moneyLayouts.map((x) => x.calendarStructure).toSet().length,
        greaterThanOrEqualTo(8),
      );
      expect(moneyLayouts.map((x) => x.addPlacement).toSet(), hasLength(5));
      expect(
        moneyLayouts.map((x) => x.buttonRadius).toSet().length,
        greaterThanOrEqualTo(10),
      );
      expect(
        moneyLayouts.map((x) => x.buttonHeight).toSet().length,
        greaterThanOrEqualTo(7),
      );
    },
  );

  test(
    'preset structural tokens drive typography spacing icons and borders',
    () {
      final tokenSignatures = <String>{};
      for (final layout in moneyLayouts) {
        final tokens = layout.tokens;
        expect(tokens.pagePadding, greaterThanOrEqualTo(10));
        expect(tokens.sectionGap, greaterThanOrEqualTo(6));
        expect(tokens.titleSize, greaterThanOrEqualTo(19));
        expect(tokens.bodySize, greaterThanOrEqualTo(13));
        expect(tokens.iconSize, greaterThanOrEqualTo(20));
        expect(tokens.borderWidth, greaterThan(0));
        tokenSignatures.add(
          '${tokens.pagePadding}/${tokens.sectionGap}/${tokens.titleSize}/'
          '${tokens.iconSize}/${tokens.borderWidth}',
        );

        final theme = moneyLayoutTheme(
          layout: layout,
          brightness: layout.dark ? Brightness.dark : Brightness.light,
          accent: layout.primary,
          compact: false,
          highContrast: false,
          brightnessLevel: 1,
          reduceAnimation: false,
        );
        expect(theme.appBarTheme.titleTextStyle?.fontSize, tokens.titleSize);
        expect(theme.iconTheme.size, tokens.iconSize);
        expect(theme.textTheme.bodyMedium?.fontSize, tokens.bodySize);
      }
      expect(tokenSignatures.length, greaterThanOrEqualTo(6));
    },
  );

  test('all themes preserve padded Material tap targets', () {
    for (final layout in moneyLayouts) {
      for (final compact in [false, true]) {
        final theme = moneyLayoutTheme(
          layout: layout,
          brightness: layout.dark ? Brightness.dark : Brightness.light,
          accent: layout.primary,
          compact: compact,
          highContrast: false,
          brightnessLevel: 1,
          reduceAnimation: false,
        );
        expect(theme.materialTapTargetSize, MaterialTapTargetSize.padded);
      }
    }
  });

  test('preset theme covers the extended Material control families', () {
    for (final layout in moneyLayouts) {
      final theme = moneyLayoutTheme(
        layout: layout,
        brightness: layout.dark ? Brightness.dark : Brightness.light,
        accent: layout.primary,
        compact: false,
        highContrast: false,
        brightnessLevel: 1,
        reduceAnimation: false,
      );
      expect(theme.textButtonTheme.style, isNotNull);
      expect(theme.iconButtonTheme.style, isNotNull);
      expect(theme.popupMenuTheme.shape, isNotNull);
      expect(theme.dropdownMenuTheme.menuStyle, isNotNull);
      expect(theme.switchTheme.trackColor, isNotNull);
      expect(theme.segmentedButtonTheme.style, isNotNull);
      expect(theme.datePickerTheme.shape, isNotNull);
    }
  });

  test('reduce motion removes page transition animation on every platform', () {
    final layout = moneyLayouts.first;
    final theme = moneyLayoutTheme(
      layout: layout,
      brightness: Brightness.dark,
      accent: layout.primary,
      compact: false,
      highContrast: false,
      brightnessLevel: 1,
      reduceAnimation: true,
    );

    expect(
      theme.pageTransitionsTheme.builders.values,
      everyElement(isA<MoneyNoTransitionsPageTransitionsBuilder>()),
    );
  });

  testWidgets('layout picker exposes ordered selectable preset semantics', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1000);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MoneyLayoutPicker(current: 0))),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FocusTraversalGroup), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.button == true &&
            widget.properties.selected == true &&
            widget.properties.label == 'Ocean Tide layout preset',
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((widget) => widget is FocusTraversalOrder),
      findsAtLeastNWidgets(16),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets(
    'preview top navigation exposes selected semantics and padded targets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(home: MoneyLayoutPreview(layout: moneyLayouts[3])),
      );
      await tester.pumpAndSettle();

      final calendar = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.button == true &&
            widget.properties.selected == true &&
            widget.properties.label == 'Calendar preview tab',
      );
      expect(calendar, findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    },
  );

  test('layout lookup safely clamps invalid stored values', () {
    expect(moneyLayout(-100).id, 0);
    expect(moneyLayout(100).id, moneyLayouts.last.id);
  });

  test('every layout has safe non-negative theme metrics', () {
    for (final layout in moneyLayouts) {
      expect(layout.radius, greaterThanOrEqualTo(0));
      expect(layout.buttonRadius, greaterThanOrEqualTo(0));
      expect(layout.cardElevation, greaterThanOrEqualTo(0));
      expect(layout.buttonHeight, greaterThan(0));
      expect(layout.navExtent, greaterThan(0));
      expect(layout.backdropOpacity, inInclusiveRange(0, 1));
    }
  });
  test('all preset highlights stay distinct from their native surfaces', () {
    for (final layout in moneyLayouts) {
      final primary = moneyReadableHighlight(
        layout.primary,
        layout.surface,
        alternateBackground: layout.canvas,
      );
      final secondary = moneyReadableHighlight(
        layout.secondary,
        layout.surface,
        alternateBackground: layout.surfaceAlt,
      );
      final muted = moneyReadableHighlight(
        layout.muted,
        layout.surface,
        alternateBackground: layout.surfaceAlt,
      );
      final dayTotal = moneyReadableHighlight(
        layout.dayTotal,
        layout.surfaceAlt,
        alternateBackground: layout.surface,
      );
      expect(
        moneyContrastRatio(primary, layout.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${layout.name} primary highlight must stand out',
      );
      expect(
        moneyContrastRatio(secondary, layout.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${layout.name} secondary highlight must stand out',
      );
      expect(
        moneyContrastRatio(muted, layout.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${layout.name} supporting text must remain readable',
      );
      expect(
        moneyContrastRatio(dayTotal, layout.surfaceAlt),
        greaterThanOrEqualTo(4.5),
        reason: '${layout.name} day-total highlight must stand out',
      );
      expect(
        moneyContrastRatio(moneyReadableForeground(dayTotal), dayTotal),
        greaterThanOrEqualTo(4.5),
        reason: '${layout.name} day-total text must remain readable',
      );
    }
  });

  test('theme resolves user accent colours to readable highlights', () {
    const accents = <Color>[
      Color(0xFF2AA8FF),
      Color(0xFF8B6CFF),
      Color(0xFFFFA24A),
      Color(0xFFFF6B73),
      Color(0xFFF56BC0),
      Color(0xFF20E6A1),
    ];
    for (final layout in moneyLayouts) {
      for (final brightness in Brightness.values) {
        for (final accent in accents) {
          final theme = moneyLayoutTheme(
            layout: layout,
            brightness: brightness,
            accent: accent,
            compact: false,
            highContrast: false,
            brightnessLevel: 1,
            reduceAnimation: false,
          );
          final scheme = theme.colorScheme;
          expect(
            moneyContrastRatio(scheme.primary, scheme.surface),
            greaterThanOrEqualTo(4.5),
            reason: '${layout.name} $brightness primary',
          );
          expect(
            moneyContrastRatio(scheme.secondary, scheme.surface),
            greaterThanOrEqualTo(4.5),
            reason: '${layout.name} $brightness secondary',
          );
          expect(
            moneyContrastRatio(scheme.onPrimary, scheme.primary),
            greaterThanOrEqualTo(4.5),
            reason: '${layout.name} $brightness button text',
          );
          expect(
            moneyContrastRatio(theme.dividerColor, scheme.surface),
            greaterThanOrEqualTo(3),
            reason: '${layout.name} $brightness borders',
          );
        }
      }
    }
  });
}
