import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/models.dart';

// The clock-change cases only exercise a real clock change when the test
// process runs in UK time; CI runs this file with TZ=Europe/London.
void main() {
  final debt = Debt(
    id: 1,
    name: 'Loan',
    originalBalanceCents: 120000,
    defaultPaymentCents: 10000,
    paymentStartDate: DateTime(2027, 1, 10),
  );

  MonthProjection month(
    int year,
    int number, {
    required DateTime asOf,
    required List<BalanceAnchor> anchors,
  }) => projectMonth(
    year: year,
    month: number,
    asOf: asOf,
    thresholdCents: 0,
    anchors: anchors,
    recurring: const [],
    oneOffs: const [],
    debts: [debt],
    holidays: const {},
  );

  ForecastProjection forecast(
    DateTime start,
    DateTime end,
    OneOffTransaction payment,
  ) => projectForecast(
    start: start,
    end: end,
    asOf: start,
    thresholdCents: 0,
    anchors: [BalanceAnchor(date: DateTime(2026, 10, 1), totalCents: 100000)],
    recurring: const [],
    oneOffs: [payment],
    debts: const [],
    holidays: const {},
  );

  OneOffTransaction bill(DateTime date) =>
      OneOffTransaction(date: date, name: 'Bill', amountCents: -10000);

  test('future months carry forward earlier planned debt payments', () {
    final asOf = DateTime(2026, 12, 27);
    final anchors = [BalanceAnchor(date: asOf, totalCents: 100000)];
    var expectedOpening = 100000;
    for (var n = 1; n <= 12; n++) {
      final projection = month(2027, n, asOf: asOf, anchors: anchors);
      expect(projection.openingBalanceCents, expectedOpening);
      expect(projection.closingBalanceCents, expectedOpening - 10000);
      expectedOpening = projection.closingBalanceCents!;
    }
    // The 120000 debt is paid off after twelve payments.
    final after = month(2028, 1, asOf: asOf, anchors: anchors);
    expect(after.openingBalanceCents, -20000);
    expect(after.closingBalanceCents, -20000);
  });

  test('bank snapshot day debt carries into the next opening balance', () {
    final anchors = [
      BalanceAnchor(
        date: DateTime(2027, 1, 10),
        totalCents: 100000,
        sourceType: 'bank',
      ),
    ];
    final asOf = DateTime(2027, 1, 12);
    final january = month(2027, 1, asOf: asOf, anchors: anchors);
    final february = month(2027, 2, asOf: asOf, anchors: anchors);
    expect(january.closingBalanceCents, 90000);
    expect(february.openingBalanceCents, january.closingBalanceCents);
  });

  test('autumn clock change counts each forecast day once', () {
    final result = forecast(
      DateTime(2026, 10, 20),
      DateTime(2026, 10, 31),
      bill(DateTime(2026, 10, 25)),
    );
    expect(result.days.map((d) => d.date), [
      for (var n = 20; n <= 31; n++) DateTime(2026, 10, n),
    ]);
    expect(result.closingBalanceCents, 90000);
  });

  test('spring clock change keeps the last forecast day', () {
    final result = forecast(
      DateTime(2026, 12, 27),
      DateTime(2027, 3, 31),
      bill(DateTime(2027, 3, 31)),
    );
    expect(result.days.length, 95);
    expect(result.days.last.date, DateTime(2027, 3, 31));
    expect(result.closingBalanceCents, 90000);
  });

  test('weekend payment moved over a clock change lands on midnight', () {
    List<DateTime> dates(int dueDay, String rule, DateTime target) =>
        recurringOccurrences(
          RecurringPayment(
            id: 1,
            name: 'Rent',
            amountCents: -50000,
            frequency: 'monthly',
            dueDay: dueDay,
            workingDayRule: rule,
          ),
          target,
          target,
          holidaysForRange(target, target, 'england_wales', const {}),
        ).map((event) => event.date).toList();

    final monday = DateTime(2026, 10, 26);
    expect(dates(24, 'next_working_day', monday), [monday]);
    expect(dates(25, 'next_working_day', monday), [monday]);
    // Easter Monday 2024 steps back across the spring change.
    final thursday = DateTime(2024, 3, 28);
    expect(
      applyWorkingDayRule(
        DateTime(2024, 4, 1),
        'previous_working_day',
        holidaysForRange(thursday, thursday, 'england_wales', const {}),
      ),
      thursday,
    );
  });

  test('balance check on the clock-change day is not reduced again', () {
    final date = DateTime(2026, 10, 25);
    expect(
      balanceAtEndOfDay(
        target: DateTime(2026, 10, 27),
        anchors: [BalanceAnchor(date: date, totalCents: 100000)],
        recurring: const [],
        oneOffs: [bill(date)],
        debts: const [],
        holidays: const {},
      ),
      100000,
    );
  });

  test('calendar day distance ignores clock changes', () {
    expect(
      calendarDaysBetween(DateTime(2027, 3, 28), DateTime(2027, 3, 29)),
      1,
    );
    expect(
      calendarDaysBetween(DateTime(2026, 10, 26), DateTime(2026, 10, 25)),
      -1,
    );
  });
}
