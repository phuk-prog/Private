import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/route_policy.dart';
import 'package:money_calendar/layout_designs.dart';

void main() {
  testWidgets(
    'shared page route uses app transition policy including Reduce Motion',
    (tester) async {
      final route = moneyPageRoute<void>(
        settings: const RouteSettings(name: 'synthetic'),
        builder: (_) => const Scaffold(body: Text('Target')),
      );
      expect(route, isA<MaterialPageRoute<void>>());
      expect(route.settings.name, 'synthetic');

      final layout = moneyLayouts.first;
      final reduced = moneyLayoutTheme(
        layout: layout,
        brightness: Brightness.light,
        accent: layout.primary,
        compact: false,
        highContrast: false,
        brightnessLevel: 1,
        reduceAnimation: true,
      );
      expect(
        reduced.pageTransitionsTheme.builders.values,
        everyElement(isA<MoneyNoTransitionsPageTransitionsBuilder>()),
      );
    },
  );
}
