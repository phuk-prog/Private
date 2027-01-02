import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/finance/account_outlook.dart';
import 'package:money_calendar/finance/plans.dart';
import 'package:money_calendar/models.dart';

void main() {
  final today = DateTime(2027, 1, 2);
  final house = DateTime(2028, 6, 1);

  RecurringPayment pay(
    int id,
    String name,
    int cents, {
    int due = 5,
    String frequency = 'monthly',
    String rule = 'exact',
  }) => RecurringPayment(
    id: id,
    name: name,
    amountCents: cents,
    frequency: frequency,
    dueDay: frequency == 'monthly' ? due : null,
    startDate: DateTime(2026, 1, due),
    workingDayRule: rule,
  );
  Debt loan({int owed = 1000000, int apr = 0}) => Debt(
    id: 1,
    name: 'Loan',
    originalBalanceCents: owed,
    defaultPaymentCents: 20000,
    paymentStartDate: DateTime(2026, 1, 10),
    aprBasisPoints: apr,
    interestFrom: apr == 0 ? null : today,
  );
  FinanceInputs inputs({Debt? debt, List<OneOffTransaction>? oneOffs}) =>
      FinanceInputs(
        anchors: [BalanceAnchor(date: today, totalCents: 100000)],
        recurring: [
          pay(1, 'Wages', 200000, due: 31, rule: 'previous_working_day'),
          pay(2, 'Rent', -80000, due: 31, rule: 'next_working_day'),
          pay(3, 'Phone', -2000),
        ],
        oneOffs: oneOffs ?? const [],
        debts: [debt ?? loan()],
        occurrences: const [],
      );
  ForecastProjection run(FinanceInputs i, DateTime end) =>
      i.forecast(start: today, end: end, thresholdCents: 0, holidays: const {});
  Iterable<MoneyEvent> named(ForecastProjection f, String name) =>
      f.upcoming.where((e) => e.name == name);
  final plan = MoneyPlan(
    id: 1,
    name: 'House',
    start: house,
    changes: {
      planDebtKey(1): const PlanChange(stops: PlanDate.start()),
      planRecurringKey(2): const PlanChange(stops: PlanDate.start()),
      planRecurringKey(3): PlanChange(
        cents: 3000,
        centsFrom: PlanDate.on(DateTime(2028, 9, 1)),
      ),
    },
    added: [
      const PlanPayment(name: 'Mortgage', amountCents: -95000),
      const PlanPayment(
        name: 'Deposit',
        amountCents: -500000,
        frequency: planOnce,
      ),
    ],
  );

  test('a plan keeps bills, drops debts and adds payments from its date', () {
    final before = run(inputs(), addCalendarDays(house, -1));
    final planned = applyPlan(inputs(), plan, today);
    // Nothing is different until the plan starts.
    expect(
      run(planned, addCalendarDays(house, -1)).closingBalanceCents,
      before.closingBalanceCents,
    );
    final f = run(planned, DateTime(2029, 5, 31));
    expect(named(f, 'Loan').last.date.isBefore(house), isTrue);
    expect(named(f, 'Rent').last.date, DateTime(2028, 5, 31));
    expect(named(f, 'Mortgage'), hasLength(12));
    expect(named(f, 'Mortgage').first.date, house);
    expect(named(f, 'Deposit').single.date, house);
    expect(
      [
        for (final e in named(f, 'Phone'))
          if (!e.date.isBefore(DateTime(2028, 8, 1))) e.amountCents,
      ].take(3),
      [-2000, -3000, -3000],
    );
  });

  test('moving the plan moves everything that starts with it', () {
    final later = plan.copyWith(start: DateTime(2028, 8, 1));
    final f = run(applyPlan(inputs(), later, today), DateTime(2028, 12, 31));
    expect(named(f, 'Mortgage').first.date, DateTime(2028, 8, 1));
    expect(named(f, 'Loan').last.date, DateTime(2028, 7, 10));
  });

  test('an average month covers a whole year, whatever the weekends do', () {
    for (var month = 1; month <= 12; month++) {
      final p = MoneyPlan(name: 'x', start: DateTime(2028, month, 1));
      final from = planAverageFrom(p, today);
      final m = averageMonth(inputs(debt: loan(owed: 9000000)), from, today);
      expect(m.incomeCents, 200000);
      expect(m.billsCents, 82000);
      expect(m.debtsCents, 20000);
    }
    final m = averageMonth(applyPlan(inputs(), plan, today), house, today);
    expect(m.debtsCents, 0);
    // The deposit is paid once, so it is not part of a usual month.
    expect(m.billsCents, 95000 + (2000 * 3 + 3000 * 9) ~/ 12);
    expect(m.leftCents, 200000 - m.billsCents);
  });

  test('a yearly payment counts as a twelfth and a weekly one in full', () {
    final p = MoneyPlan(
      name: 'x',
      start: house,
      added: const [
        PlanPayment(name: 'Cover', amountCents: -12000, frequency: 'yearly'),
        PlanPayment(name: 'Club', amountCents: -1200, frequency: 'weekly'),
      ],
    );
    final none = averageMonth(inputs(), house, today);
    final with_ = averageMonth(applyPlan(inputs(), p, today), house, today);
    expect(with_.billsCents - none.billsCents, 1000 + 5300);
  });

  test('what is still owed allows for payments and interest', () {
    // 17 payments of £200 from 10 Jan 2027 to 10 May 2028.
    expect(debtOwedOn(loan(), house, today), 1000000 - 17 * 20000);
    expect(
      debtOwedOn(loan(apr: 1000), house, today),
      greaterThan(1000000 - 17 * 20000),
    );
    expect(debtOwedOn(loan(owed: 30000), house, today), 0);
    expect(debtOwedOn(loan(), today, today), 1000000);
  });

  test('a debt can be paid at another rate, then stop', () {
    final p = MoneyPlan(
      name: 'x',
      start: house,
      changes: {
        planDebtKey(1): PlanChange(
          cents: 40000,
          centsFrom: PlanDate.on(DateTime(2027, 6, 1)),
          stops: const PlanDate.start(),
        ),
      },
    );
    final debt = applyPlan(inputs(), p, today).debts.single;
    expect(debtOwedOn(debt, house, today), 1000000 - 5 * 20000 - 12 * 40000);
    expect(plannedDebtPayments(debt, today), hasLength(17));
  });

  test('a payment held back keeps its usual days', () {
    final weekly = pay(9, 'Club', -500, frequency: 'weekly');
    final f = run(
      applyPlan(
        FinanceInputs(
          anchors: const [],
          recurring: [weekly],
          oneOffs: const [],
          debts: const [],
          occurrences: const [],
        ),
        MoneyPlan(
          name: 'x',
          start: house,
          changes: {
            planRecurringKey(9): const PlanChange(starts: PlanDate.start()),
          },
        ),
        today,
      ),
      DateTime(2028, 6, 30),
    );
    final first = named(f, 'Club').first.date;
    expect(first.isBefore(house), isFalse);
    expect(first.weekday, weekly.startDate!.weekday);
  });

  test('a plan whose date has passed never changes the past', () {
    final old = plan.copyWith(start: DateTime(2026, 6, 1));
    final planned = applyPlan(inputs(), old, today);
    int? balance(FinanceInputs i) => balanceAtEndOfDay(
      target: addCalendarDays(today, -1),
      anchors: [BalanceAnchor(date: DateTime(2026, 7, 1), totalCents: 0)],
      recurring: i.recurring,
      oneOffs: i.oneOffs,
      debts: i.debts,
      holidays: const {},
    );
    expect(balance(planned), balance(inputs()));
    final f = run(planned, DateTime(2027, 3, 31));
    expect(named(f, 'Loan'), isEmpty);
    expect(named(f, 'Deposit'), isEmpty);
    // January's would have been yesterday.
    expect(named(f, 'Mortgage'), hasLength(2));
  });

  test('a planned one-off can be left out', () {
    final trip = OneOffTransaction(
      id: 4,
      date: DateTime(2027, 3, 1),
      name: 'Trip',
      amountCents: -50000,
    );
    final p = MoneyPlan(
      name: 'x',
      start: house,
      changes: {planOneOffKey(4): const PlanChange(stops: PlanDate.start())},
    );
    expect(applyPlan(inputs(oneOffs: [trip]), p, today).oneOffs, isEmpty);
  });

  test('a plan can count from nothing, a few days before it starts', () {
    final p = MoneyPlan(
      name: 'x',
      start: house,
      opening: const PlanOpening(daysBefore: 3),
      changes: {planDebtKey(1): const PlanChange(stops: PlanDate.start())},
      added: const [PlanPayment(name: 'Mortgage', amountCents: -95000)],
    );
    ForecastProjection f(MoneyPlan p) => forecastPlan(
      applyPlan(inputs(), p, today),
      p,
      end: DateTime(2028, 6, 30),
      today: today,
      thresholdCents: 50000,
      holidays: const {},
    );
    final soon = f(p);
    // Wages and rent on 31 May count, and nothing before 29 May does.
    expect(soon.start, DateTime(2028, 5, 29));
    expect(soon.days.first.closingBalanceCents, 0);
    expect(soon.days[2].closingBalanceCents, 120000);
    expect(soon.days[3].closingBalanceCents, 25000);
    expect(soon.firstLowBalanceDate, isNull);
    // From the day itself, the first mortgage payment comes out of nothing.
    final bare = f(
      MoneyPlan(
        name: 'x',
        start: house,
        opening: const PlanOpening(),
        changes: p.changes,
        added: p.added,
      ),
    );
    expect(bare.days.first.closingBalanceCents, -95000);
    expect(bare.firstLowBalanceDate, house);
    // The days before move with the plan.
    final later = p.copyWith(start: DateTime(2028, 8, 1));
    expect(later.countsFrom(today), DateTime(2028, 7, 29));
    expect(MoneyPlan.decode(1, later.encode())!.encode(), later.encode());
    // It never counts from a day that has gone.
    expect(p.copyWith(start: today).countsFrom(today), today);
  });

  test('counting from a later day still knows what is owed by then', () {
    const p = PlanOpening();
    final plan = MoneyPlan(name: 'x', start: house, opening: p);
    final small = inputs(debt: loan(owed: 360000));
    final f = forecastPlan(
      applyPlan(small, plan, today),
      plan,
      end: DateTime(2028, 12, 31),
      today: today,
      thresholdCents: 0,
      holidays: const {},
    );
    // 18 payments from January 2027, so only June 2028 is left.
    expect(named(f, 'Loan').single.date, DateTime(2028, 6, 10));
  });

  group('a month', () {
    // Counts from £0 on Mon 29 May, three days before the plan starts.
    final p = MoneyPlan(
      name: 'x',
      start: house,
      opening: const PlanOpening(daysBefore: 3),
      changes: {
        for (final key in [
          planRecurringKey(1),
          planRecurringKey(2),
          planRecurringKey(3),
          planDebtKey(1),
        ])
          key: PlanChange(stops: PlanDate.on(DateTime(2028, 5, 29))),
      },
      added: const [
        PlanPayment(name: 'Pay', amountCents: 200000, dueDay: 30),
        PlanPayment(name: 'Mortgage', amountCents: -95000, dueDay: 5),
        PlanPayment(name: 'Water', amountCents: -4000, dueDay: 17),
        PlanPayment(
          name: 'Gym',
          amountCents: -1000,
          frequency: 'weekly',
          from: PlanDate.start(),
        ),
      ],
    );
    PlanMonthView month(int m, [MoneyPlan? plan]) => planMonthView(
      applyPlan(inputs(), plan ?? p, today),
      plan ?? p,
      month: DateTime(2028, m),
      today: today,
      thresholdCents: 50000,
      holidays: const {},
    );
    int? on(PlanMonthView v, int d) =>
        v.projection.days[d - 1].closingBalanceCents;

    test('puts every payment on its own day, whenever the plan starts', () {
      final may = month(5), june = month(6);
      expect(may.projection.days, hasLength(31));
      expect(on(may, 28), isNull);
      expect(on(may, 29), 0);
      // The payday before the plan starts is not missed.
      expect(on(may, 30), 200000);
      // The gym goes on the day the plan starts, then the mortgage on the 5th.
      expect(on(june, 1), 199000);
      expect(on(june, 4), 199000);
      expect(on(june, 5), 104000);
      // The 17th is a Saturday, so it goes on Monday.
      expect(on(june, 18), 104000 - 2 * 1000);
      expect(on(june, 19), 104000 - 2 * 1000 - 4000);
      expect(june.moneyInCents, 200000);
      expect(june.moneyOutCents, 95000 + 4000 + 5 * 1000);
      // Moving the start leaves the due days alone.
      final later = month(7, p.copyWith(start: DateTime(2028, 6, 20)));
      expect(
        [
          for (final d in later.projection.days)
            for (final e in d.events)
              if (e.name == 'Mortgage') d.date.day,
        ],
        [5],
      );
    });

    test('says what can be spent without missing a later bill', () {
      final june = month(6);
      // Up to the day before pay, on the 30th.
      final first = june.spendableFrom(DateTime(2028, 6, 1))!;
      expect(first.cents, 96000);
      expect(first.lowestDate, DateTime(2028, 6, 29));
      // After pay, next month's mortgage is held back too.
      final payday = june.spendableFrom(DateTime(2028, 6, 30))!;
      expect(on(june, 30), 296000);
      expect(payday.lowestDate.month, 7);
      expect(payday.cents, 296000 - 95000 - 4000 - 4 * 1000);
    });

    test('is short when the payments come to more than there is', () {
      final bare = MoneyPlan(
        name: 'x',
        start: house,
        opening: const PlanOpening(),
        changes: p.changes,
        added: p.added,
      );
      final spend = month(6, bare).spendableFrom(house)!;
      expect(spend.cents, lessThan(0));
    });
  });

  test('a plan survives being saved, and bad ones are refused', () {
    final read = MoneyPlan.decode(1, plan.encode())!;
    expect(read.encode(), plan.encode());
    expect(read.changes[planDebtKey(1)]!.stops, const PlanDate.start());
    expect(read.added.first.from.isStart, isTrue);
    for (final bad in ['', '[]', '{}', '{"name":"x","start":"start"}']) {
      expect(MoneyPlan.decode(1, bad), isNull, reason: bad);
    }
    final partly = MoneyPlan.decode(
      1,
      '{"name":"x","start":"2028-06-01","changes":{"debt:1":3},'
      '"added":[{"name":"a","cents":5,"every":"never"},4]}',
    )!;
    expect(partly.changes, isEmpty);
    expect(partly.added, isEmpty);
  });
}
