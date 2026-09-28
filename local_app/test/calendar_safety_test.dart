import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/calendar_policies.dart';
import 'package:money_calendar/finance/money_display.dart';
import 'package:money_calendar/models.dart';

void main() {
  test('unknown money is never formatted as zero', () {
    expect(formatMoneyDisplay(null, currencySymbol: '£'), 'Unknown');
    expect(formatMoneyDisplay(0, currencySymbol: '£'), '£0.00');
    expect(formatMoneyDisplay(123456, currencySymbol: '£'), '£1,234.56');
  });

  test('stale selected day is ignored after visible month changes', () {
    final result = calendarDefaultAddDate(
      selectedDay: DateTime(2026, 9, 20),
      visibleMonth: DateTime(2026, 10, 1),
      today: DateTime(2026, 9, 26),
    );
    expect(result, DateTime(2026, 10, 1));
  });

  test('selected day remains default when it belongs to visible month', () {
    final result = calendarDefaultAddDate(
      selectedDay: DateTime(2026, 10, 20),
      visibleMonth: DateTime(2026, 10, 1),
      today: DateTime(2026, 9, 26),
    );
    expect(result, DateTime(2026, 10, 20));
  });

  test('provider bank transaction is not generically mutable', () {
    final bank = OneOffTransaction(
      date: DateTime(2026, 9, 1),
      name: 'Bank item',
      amountCents: -1000,
      sourceType: 'bank',
      externalReference: 'provider-1',
    );
    final manual = OneOffTransaction(
      date: DateTime(2026, 9, 1),
      name: 'Manual item',
      amountCents: -1000,
    );
    expect(canMutateCalendarTransaction(bank), false);
    expect(canMutateCalendarTransaction(manual), true);
  });

  test('provider bank balance anchor is not generically mutable', () {
    final bank = BalanceAnchor(
      date: DateTime(2026, 9, 1),
      totalCents: 10000,
      sourceType: 'bank',
      effectiveAt: DateTime.utc(2026, 9, 1, 12),
    );
    final manual = BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 10000);
    expect(canMutateCalendarBalanceAnchor(bank), false);
    expect(canMutateCalendarBalanceAnchor(manual), true);
  });
}
