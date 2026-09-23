import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/layout_designs.dart';

void main() {
  test('layout catalogue has sixteen stable unique themed layouts', () {
    expect(moneyLayouts, hasLength(16));
    expect(moneyLayouts.map((x)=>x.id).toList(), List<int>.generate(16,(i)=>i));
    expect(moneyLayouts.map((x)=>x.name).toSet(), hasLength(16));
    expect(moneyLayouts.map((x)=>x.motifIcon).toSet().length, greaterThanOrEqualTo(12));
  });

  test('classic layout has been replaced by the approved Ocean Tide theme', () {
    final first=moneyLayout(0);
    expect(first.name, 'Ocean Tide');
    expect(first.navigation, MoneyLayoutNav.side);
    expect(first.calendarStructure, MoneyCalendarStructure.glass);
    expect(first.glassSurface, isTrue);
  });

  test('exactly two layouts are wide focused and use navigation rail', () {
    final wide=moneyLayouts.where((x)=>x.wideFocused).toList();
    expect(wide, hasLength(2));
    expect(wide.every((x)=>x.navigation==MoneyLayoutNav.rail), isTrue);
    expect(wide.every((x)=>x.calendarStructure==MoneyCalendarStructure.wide), isTrue);
  });

  test('themes vary navigation, structures, add locations and button geometry', () {
    expect(moneyLayouts.map((x)=>x.navigation).toSet().length, greaterThanOrEqualTo(5));
    expect(moneyLayouts.map((x)=>x.calendarStructure).toSet().length, greaterThanOrEqualTo(8));
    expect(moneyLayouts.map((x)=>x.addPlacement).toSet(), hasLength(5));
    expect(moneyLayouts.map((x)=>x.buttonRadius).toSet().length, greaterThanOrEqualTo(10));
    expect(moneyLayouts.map((x)=>x.buttonHeight).toSet().length, greaterThanOrEqualTo(7));
  });

  test('layout lookup safely clamps invalid stored values', () {
    expect(moneyLayout(-100).id, 0);
    expect(moneyLayout(100).id, moneyLayouts.last.id);
  });

  test('every layout has safe non-negative theme metrics', () {
    for(final layout in moneyLayouts){
      expect(layout.radius, greaterThanOrEqualTo(0));
      expect(layout.buttonRadius, greaterThanOrEqualTo(0));
      expect(layout.cardElevation, greaterThanOrEqualTo(0));
      expect(layout.buttonHeight, greaterThan(0));
      expect(layout.navExtent, greaterThan(0));
      expect(layout.backdropOpacity, inInclusiveRange(0,1));
    }
  });
}
