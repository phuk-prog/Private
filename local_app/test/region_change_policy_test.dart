import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/region_change_policy.dart';
import 'package:money_calendar/models.dart';

void main() {
  test('region change freeze preserves old-region past occurrence dates', () {
    final rule = RecurringPayment(
      id: 7,
      name: 'Bill',
      amountCents: -1000,
      frequency: 'monthly',
      dueDay: 3,
      startDate: DateTime(2026, 8, 1),
      workingDayRule: 'previous_working_day',
    );

    final frozen = buildRegionHistoryFreeze(
      recurring: [rule],
      oldRegion: 'scotland',
      customHolidays: <DateTime>{},
      through: DateTime(2026, 8, 31),
    );

    expect(frozen[7], isNotNull);
    expect(frozen[7]!.single.date, DateTime(2026, 7, 31));
  });

  test('already frozen dates are not regenerated', () {
    final rule = RecurringPayment(
      id: 9,
      name: 'Bill',
      amountCents: -1000,
      frequency: 'monthly',
      dueDay: 1,
      startDate: DateTime(2026, 1, 1),
      frozenThrough: DateTime(2026, 8, 31),
    );

    final frozen = buildRegionHistoryFreeze(
      recurring: [rule],
      oldRegion: 'england_wales',
      customHolidays: <DateTime>{},
      through: DateTime(2026, 8, 31),
    );

    expect(frozen[9], isEmpty);
  });
}
