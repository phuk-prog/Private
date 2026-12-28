import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/category_colours.dart';
import 'package:money_calendar/layout_designs.dart';

void main() {
  ThemeData theme(MoneyLayoutSpec look, {bool still = false}) =>
      moneyLayoutTheme(
        layout: look,
        brightness: look.dark ? Brightness.dark : Brightness.light,
        accent: look.primary,
        highContrast: false,
        brightnessLevel: 1,
        reduceAnimation: still,
      );

  test('light and dark keep full-size controls and readable colours', () {
    for (final look in [colourBlocks, colourBlocksDark]) {
      final data = theme(look);
      expect(data.materialTapTargetSize, MaterialTapTargetSize.padded);
      for (final color in [
        data.colorScheme.primary,
        data.colorScheme.error,
        data.colorScheme.tertiary,
        data.colorScheme.onSurfaceVariant,
        data.colorScheme.onSurface,
      ]) {
        expect(
          moneyContrastRatio(color, data.colorScheme.surface),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
    expect(colourBlocks.forBrightness(Brightness.dark), colourBlocksDark);
    expect(colourBlocksDark.forBrightness(Brightness.light), colourBlocks);
  });

  test('less movement removes page transitions on every platform', () {
    expect(
      theme(colourBlocks, still: true).pageTransitionsTheme.builders.values,
      everyElement(isA<MoneyNoTransitionsPageTransitionsBuilder>()),
    );
  });

  test('category colours are distinct and carry readable text', () {
    for (final brightness in Brightness.values) {
      final seen = <Color>{};
      for (final name in categoryColours.keys) {
        final color = categoryColour(name, brightness);
        expect(seen.add(color), isTrue, reason: '$name repeats a colour.');
        expect(
          moneyContrastRatio(color, moneyReadableForeground(color)),
          greaterThanOrEqualTo(4.5),
          reason: '$name in ${brightness.name} mode',
        );
      }
    }
    expect(normalisedCategory(' housing '), 'Housing');
    expect(normalisedCategory('Something new'), 'Other');
  });
}
