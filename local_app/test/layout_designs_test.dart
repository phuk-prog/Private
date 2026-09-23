import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/layout_designs.dart';

void main() {
  test('layout catalogue has twelve stable unique layouts', () {
    expect(moneyLayouts, hasLength(12));
    expect(moneyLayouts.map((x)=>x.id).toList(), List<int>.generate(12,(i)=>i));
    expect(moneyLayouts.map((x)=>x.name).toSet(), hasLength(12));
  });

  test('classic remains the default approved layout', () {
    final classic=moneyLayout(0);
    expect(classic.name, 'Money Calendar Classic');
    expect(classic.dark, isTrue);
    expect(classic.navigation, MoneyLayoutNav.bottom);
    expect(classic.calendarStructure, MoneyCalendarStructure.classic);
  });

  test('exactly two layouts are wide focused and use navigation rail', () {
    final wide=moneyLayouts.where((x)=>x.wideFocused).toList();
    expect(wide, hasLength(2));
    expect(wide.every((x)=>x.navigation==MoneyLayoutNav.rail), isTrue);
    expect(wide.every((x)=>x.calendarStructure==MoneyCalendarStructure.wide), isTrue);
  });

  test('layout lookup safely clamps invalid stored values', () {
    expect(moneyLayout(-100).id, 0);
    expect(moneyLayout(100).id, moneyLayouts.last.id);
  });

  test('every layout has non-negative shape metrics', () {
    for(final layout in moneyLayouts){
      expect(layout.radius, greaterThanOrEqualTo(0));
      expect(layout.buttonRadius, greaterThanOrEqualTo(0));
      expect(layout.cardElevation, greaterThanOrEqualTo(0));
    }
  });
}
