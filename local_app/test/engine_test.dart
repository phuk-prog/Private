import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/models.dart';

void main() {
  test('pure finance engine has no hidden wall-clock reads', () {
    final source = File('lib/engine.dart').readAsStringSync();
    expect(source, isNot(contains('DateTime.now(')));
  });

  test('four-week rule can occur twice in a month', () {
    final rule = RecurringPayment(
      name: 'Credits',
      amountCents: 25100,
      frequency: 'every_4_weeks',
      startDate: DateTime(2026, 8, 17),
    );
    final events = recurringOccurrences(
      rule,
      DateTime(2027, 3, 1),
      DateTime(2027, 3, 31),
      <DateTime>{},
    );
    expect(events.map((e) => e.date.day).toList(), [1, 29]);
  });

  test('debt repayment is capped at remaining debt', () {
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 40000,
      defaultPaymentCents: 70000,
      paymentStartDate: DateTime(2026, 10, 1),
      repayments: [
        DebtRepayment(date: DateTime(2026, 10, 1), amountCents: 100000),
      ],
    );
    final events = debtRepaymentEvents(
      [debt],
      DateTime(2026, 10, 1),
      DateTime(2026, 10, 31),
      asOf: DateTime(2026, 9, 30),
    );
    expect(events.single.amountCents, -40000);
  });

  test('custom recurring interval works in weeks', () {
    final rule = RecurringPayment(
      name: 'Custom',
      amountCents: -100,
      frequency: 'custom',
      startDate: DateTime(2026, 1, 1),
      customEvery: 3,
      customUnit: 'weeks',
    );
    final events = recurringOccurrences(
      rule,
      DateTime(2026, 1, 1),
      DateTime(2026, 2, 28),
      <DateTime>{},
    );
    expect(events.length, 3);
  });

  test('default debt payments project until the final capped payment', () {
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 100000,
      defaultPaymentCents: 30000,
      paymentStartDate: DateTime(2026, 10, 1),
    );
    final payments = allDebtPayments(debt, asOf: DateTime(2026, 9, 30));
    expect(payments.map((p) => p.amountCents).toList(), [
      30000,
      30000,
      30000,
      10000,
    ]);
  });

  test('working-day shift across month boundary is retained', () {
    final rule = RecurringPayment(
      name: 'Bill',
      amountCents: -1000,
      frequency: 'monthly',
      dueDay: 31,
      workingDayRule: 'next_working_day',
    );
    final events = recurringOccurrences(
      rule,
      DateTime(2027, 2, 1),
      DateTime(2027, 2, 28),
      <DateTime>{},
    );
    expect(events.any((e) => e.date.month == 2), true);
  });

  test('later anchor resets projected balance', () {
    final result = balanceAtEndOfDay(
      target: DateTime(2026, 9, 14),
      anchors: [
        BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 10000),
        BalanceAnchor(date: DateTime(2026, 9, 14), totalCents: 34230),
      ],
      recurring: const [],
      oneOffs: const [],
      debts: const [],
      holidays: <DateTime>{},
    );
    expect(result, 34230);
  });

  test('regional holidays include UK bank holidays', () {
    final ew = regionalBankHolidays(2026, 'england_wales');
    expect(ew.any((d) => d.month == 12 && (d.day == 25 || d.day == 28)), true);
    final ni = regionalBankHolidays(2026, 'northern_ireland');
    expect(ni.any((d) => d.month == 3 && d.day == 17), true);
  });

  test('holiday range keeps custom holidays alongside regional ones', () {
    final custom = {DateTime(2026, 9, 21)};
    final all = holidaysForRange(
      DateTime(2026, 9, 1),
      DateTime(2026, 9, 30),
      'england_wales',
      custom,
    );
    expect(all.any((d) => sameDay(d, DateTime(2026, 9, 21))), true);
  });

  test('recurring end date stops future occurrences', () {
    final rule = RecurringPayment(
      name: 'Temporary',
      amountCents: -1000,
      frequency: 'weekly',
      startDate: DateTime(2026, 9, 1),
      endDate: DateTime(2026, 9, 15),
    );
    final events = recurringOccurrences(
      rule,
      DateTime(2026, 9, 1),
      DateTime(2026, 10, 1),
      <DateTime>{},
    );
    expect(events.map((e) => e.date.day).toList(), [1, 8, 15]);
  });

  test(
    'recorded debt payment reduces outstanding and later payments remain capped',
    () {
      final debt = Debt(
        name: 'Loan',
        originalBalanceCents: 100000,
        defaultPaymentCents: 20000,
        paymentStartDate: DateTime(2026, 1, 1),
        repayments: [
          DebtRepayment(
            date: DateTime(2026, 1, 1),
            amountCents: 50000,
            status: 'recorded',
          ),
        ],
      );
      final projection = projectDebt(debt, DateTime(2026, 1, 2));
      expect(projection.outstandingCents, 50000);
      expect(projection.futurePayments.map((p) => p.amountCents).toList(), [
        20000,
        20000,
        10000,
      ]);
    },
  );

  test('smaller recorded debt payment extends future schedule', () {
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 100000,
      defaultPaymentCents: 30000,
      paymentStartDate: DateTime(2026, 1, 1),
      repayments: [
        DebtRepayment(
          date: DateTime(2026, 1, 1),
          amountCents: 10000,
          status: 'recorded',
        ),
      ],
    );
    final projection = projectDebt(debt, DateTime(2026, 1, 2));
    expect(projection.outstandingCents, 90000);
    expect(projection.futurePayments.map((p) => p.amountCents).toList(), [
      30000,
      30000,
      30000,
    ]);
  });

  test('other recurring interval uses user-defined cadence', () {
    final rule = RecurringPayment(
      name: 'Other',
      amountCents: -500,
      frequency: 'other',
      startDate: DateTime(2026, 1, 1),
      customEvery: 10,
      customUnit: 'days',
    );
    final events = recurringOccurrences(
      rule,
      DateTime(2026, 1, 1),
      DateTime(2026, 1, 31),
      <DateTime>{},
    );
    expect(events.map((e) => e.date.day).toList(), [1, 11, 21, 31]);
  });

  test('money direction controls sign and default working-day rule', () {
    expect(signedPaymentAmount(12345, 'in'), 12345);
    expect(signedPaymentAmount(12345, 'out'), -12345);
    expect(defaultWorkingDayRuleForDirection('in'), 'previous_working_day');
    expect(defaultWorkingDayRuleForDirection('out'), 'next_working_day');
  });

  test(
    'incoming and outgoing working-day defaults move in opposite directions',
    () {
      final weekend = DateTime(2026, 9, 26); // Saturday
      final incoming = applyWorkingDayRule(
        weekend,
        defaultWorkingDayRuleForDirection('in'),
        <DateTime>{},
      );
      final outgoing = applyWorkingDayRule(
        weekend,
        defaultWorkingDayRuleForDirection('out'),
        <DateTime>{},
      );
      expect(incoming, DateTime(2026, 9, 25));
      expect(outgoing, DateTime(2026, 9, 28));
    },
  );

  test(
    'frozen recurring history is used while future dates follow the live rule',
    () {
      final rule = RecurringPayment(
        id: 1,
        name: 'Rent',
        amountCents: -10000,
        direction: 'out',
        category: 'Housing',
        iconKey: 'home',
        frequency: 'weekly',
        startDate: DateTime(2026, 9, 1),
        frozenThrough: DateTime(2026, 9, 8),
      );
      final events = generateEvents(
        recurring: [rule],
        oneOffs: const [],
        debts: const [],
        paymentOccurrences: [
          PaymentOccurrence(
            recurringPaymentId: 1,
            date: DateTime(2026, 9, 1),
            name: 'Rent',
            amountCents: -10000,
            direction: 'out',
            category: 'Housing',
            iconKey: 'home',
          ),
          PaymentOccurrence(
            recurringPaymentId: 1,
            date: DateTime(2026, 9, 8),
            name: 'Rent',
            amountCents: -10000,
            direction: 'out',
            category: 'Housing',
            iconKey: 'home',
          ),
        ],
        holidays: <DateTime>{},
        start: DateTime(2026, 9, 1),
        end: DateTime(2026, 9, 22),
        debtAsOf: DateTime(2026, 9, 22),
      );
      expect(events.map((x) => x.date.day).toList(), [1, 8, 15, 22]);
      expect(events.where((x) => x.kind == 'actual_recurring').length, 2);
      expect(events.where((x) => x.kind == 'recurring').length, 2);
    },
  );

  test('day adjustment excludes balance-check reconciliation', () {
    final d = DayProjection(
      date: DateTime(2026, 9, 18),
      closingBalanceCents: 100000,
      lowBalance: false,
      events: [
        MoneyEvent(
          DateTime(2026, 9, 18),
          'Salary',
          20000,
          'recurring',
          category: 'Income',
          iconKey: 'salary',
        ),
        MoneyEvent(
          DateTime(2026, 9, 18),
          'Bill',
          -5000,
          'one_off',
          sourceId: 1,
          category: 'Utilities',
          iconKey: 'electricity',
        ),
        MoneyEvent(
          DateTime(2026, 9, 18),
          'Balance reconciliation',
          -2500,
          'balance_anchor',
        ),
      ],
    );
    expect(dayAdjustmentCents(d), 15000);
    expect(balanceAnchorAdjustmentCents(d), -2500);
  });

  test('missed scheduled debt payment does not reduce outstanding', () {
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 100000,
      defaultPaymentCents: 25000,
      paymentStartDate: DateTime(2026, 1, 1),
    );
    expect(debtOutstandingAt(debt, DateTime(2026, 3, 15)), 100000);
    final future = plannedDebtPayments(debt, DateTime(2026, 3, 15));
    expect(future.first.date, DateTime(2026, 4, 1));
    expect(future.map((p) => p.amountCents).toList(), [
      25000,
      25000,
      25000,
      25000,
    ]);
  });

  test(
    'extra recorded debt payment recalculates all later projected payments',
    () {
      final debt = Debt(
        name: 'Loan',
        originalBalanceCents: 100000,
        defaultPaymentCents: 30000,
        paymentStartDate: DateTime(2026, 10, 1),
        repayments: [
          DebtRepayment(
            date: DateTime(2026, 9, 20),
            amountCents: 35000,
            status: 'extra',
          ),
        ],
      );
      final projection = projectDebt(debt, DateTime(2026, 9, 22));
      expect(projection.outstandingCents, 65000);
      expect(projection.futurePayments.map((p) => p.amountCents).toList(), [
        30000,
        30000,
        5000,
      ]);
    },
  );

  test('future debt payment change applies from its effective date only', () {
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 100000,
      defaultPaymentCents: 20000,
      paymentStartDate: DateTime(2026, 10, 1),
      paymentChanges: [
        DebtPaymentChange(
          effectiveDate: DateTime(2026, 11, 1),
          paymentCents: 30000,
        ),
      ],
    );
    final future = plannedDebtPayments(debt, DateTime(2026, 9, 22));
    expect(future.map((p) => p.amountCents).toList(), [
      20000,
      30000,
      30000,
      20000,
    ]);
  });

  test(
    'debt balance correction resets outstanding and same-day payments are not double counted',
    () {
      final debt = Debt(
        name: 'Card',
        originalBalanceCents: 100000,
        defaultPaymentCents: 10000,
        paymentStartDate: DateTime(2026, 1, 1),
        repayments: [
          DebtRepayment(
            date: DateTime(2026, 1, 15),
            amountCents: 20000,
            status: 'recorded',
          ),
          DebtRepayment(
            date: DateTime(2026, 2, 15),
            amountCents: 10000,
            status: 'recorded',
          ),
          DebtRepayment(
            date: DateTime(2026, 3, 1),
            amountCents: 5000,
            status: 'recorded',
          ),
        ],
        balanceAnchors: [
          DebtBalanceAnchor(date: DateTime(2026, 2, 15), balanceCents: 85000),
        ],
      );
      expect(debtOutstandingAt(debt, DateTime(2026, 3, 2)), 80000);
    },
  );

  test(
    'forecast uses later balance checks as resets and reports period totals',
    () {
      final forecast = projectForecast(
        start: DateTime(2026, 9, 22),
        end: DateTime(2026, 9, 25),
        asOf: DateTime(2026, 9, 22),
        thresholdCents: 87000,
        anchors: [
          BalanceAnchor(date: DateTime(2026, 9, 21), totalCents: 100000),
          BalanceAnchor(date: DateTime(2026, 9, 24), totalCents: 90000),
        ],
        recurring: const [],
        oneOffs: [
          OneOffTransaction(
            date: DateTime(2026, 9, 22),
            name: 'Bill',
            amountCents: -20000,
          ),
          OneOffTransaction(
            date: DateTime(2026, 9, 23),
            name: 'Refund',
            amountCents: 5000,
          ),
          OneOffTransaction(
            date: DateTime(2026, 9, 24),
            name: 'Food',
            amountCents: -10000,
          ),
          OneOffTransaction(
            date: DateTime(2026, 9, 25),
            name: 'Fuel',
            amountCents: -5000,
          ),
        ],
        debts: const [],
        holidays: <DateTime>{},
      );

      expect(forecast.openingBalanceCents, 100000);
      expect(forecast.days.map((d) => d.closingBalanceCents).toList(), [
        80000,
        85000,
        90000,
        85000,
      ]);
      expect(forecast.closingBalanceCents, 85000);
      expect(forecast.lowestBalanceCents, 80000);
      expect(forecast.lowestBalanceDate, DateTime(2026, 9, 22));
      expect(forecast.firstLowBalanceDate, DateTime(2026, 9, 22));
      expect(forecast.moneyInCents, 5000);
      expect(forecast.moneyOutCents, 35000);
      expect(forecast.netMovementCents, -30000);
      expect(
        forecast.upcoming.any(
          (e) =>
              e.kind == 'balance_anchor' &&
              sameDay(e.date, DateTime(2026, 9, 24)),
        ),
        true,
      );
    },
  );

  test(
    'later sync-batch bank transaction applies after same-day bank anchor',
    () {
      final balance = balanceAtEndOfDay(
        target: DateTime(2026, 9, 24),
        anchors: [
          BalanceAnchor(
            date: DateTime(2026, 9, 24),
            totalCents: 100000,
            sourceType: 'bank',
            sourceSyncBatchId: 10,
          ),
        ],
        recurring: const [],
        oneOffs: [
          OneOffTransaction(
            date: DateTime(2026, 9, 24),
            name: 'Already reflected',
            amountCents: -1000,
            sourceType: 'bank',
            syncBatchId: 10,
          ),
          OneOffTransaction(
            date: DateTime(2026, 9, 24),
            name: 'Later booked',
            amountCents: -500,
            sourceType: 'bank',
            syncBatchId: 11,
          ),
        ],
        debts: const [],
        holidays: const {},
      );

      expect(balance, 99500);
    },
  );

  test(
    'provider booked timestamp takes precedence over sync batch ordering',
    () {
      final anchorTime = DateTime.utc(2026, 9, 24, 12);
      final balance = balanceAtEndOfDay(
        target: DateTime(2026, 9, 24),
        anchors: [
          BalanceAnchor(
            date: DateTime(2026, 9, 24),
            totalCents: 100000,
            sourceType: 'bank',
            effectiveAt: anchorTime,
            sourceSyncBatchId: 10,
          ),
        ],
        recurring: const [],
        oneOffs: [
          OneOffTransaction(
            date: DateTime(2026, 9, 24),
            name: 'Earlier booked',
            amountCents: -1000,
            sourceType: 'bank',
            providerBookedAt: DateTime.utc(2026, 9, 24, 11, 55),
            syncBatchId: 11,
          ),
          OneOffTransaction(
            date: DateTime(2026, 9, 24),
            name: 'Later booked',
            amountCents: -700,
            sourceType: 'bank',
            providerBookedAt: DateTime.utc(2026, 9, 24, 12, 5),
            syncBatchId: 10,
          ),
        ],
        debts: const [],
        holidays: const {},
      );

      expect(balance, 99300);
    },
  );

  test('manual same-day anchor retains date-only reset behavior', () {
    final balance = balanceAtEndOfDay(
      target: DateTime(2026, 9, 24),
      anchors: [BalanceAnchor(date: DateTime(2026, 9, 24), totalCents: 100000)],
      recurring: const [],
      oneOffs: [
        OneOffTransaction(
          date: DateTime(2026, 9, 24),
          name: 'Same day manual item',
          amountCents: -500,
        ),
      ],
      debts: const [],
      holidays: const {},
    );

    expect(balance, 100000);
  });

  test(
    'forecast applies later same-day bank movement after bank correction',
    () {
      final forecast = projectForecast(
        start: DateTime(2026, 9, 24),
        end: DateTime(2026, 9, 24),
        asOf: DateTime(2026, 9, 24),
        thresholdCents: 0,
        anchors: [
          BalanceAnchor(date: DateTime(2026, 9, 23), totalCents: 105000),
          BalanceAnchor(
            date: DateTime(2026, 9, 24),
            totalCents: 100000,
            sourceType: 'bank',
            sourceSyncBatchId: 10,
          ),
        ],
        recurring: const [],
        oneOffs: [
          OneOffTransaction(
            date: DateTime(2026, 9, 24),
            name: 'Reflected',
            amountCents: -5000,
            sourceType: 'bank',
            syncBatchId: 10,
          ),
          OneOffTransaction(
            date: DateTime(2026, 9, 24),
            name: 'After correction',
            amountCents: -800,
            sourceType: 'bank',
            syncBatchId: 11,
          ),
        ],
        debts: const [],
        holidays: const {},
      );

      expect(forecast.closingBalanceCents, 99200);
      expect(
        forecast.days.single.events
            .where((x) => x.name == 'After correction')
            .single
            .amountCents,
        -800,
      );
    },
  );

  test('forecast month range uses the requested rolling period', () {
    expect(
      forecastEndForMonths(DateTime(2026, 9, 22), 1),
      DateTime(2026, 10, 21),
    );
    expect(
      forecastEndForMonths(DateTime(2026, 9, 22), 3),
      DateTime(2026, 12, 21),
    );
    expect(
      forecastEndForMonths(DateTime(2026, 9, 22), 12),
      DateTime(2027, 9, 21),
    );
  });

  test('Activity separates recorded movement from planned future items', () {
    final debt = Debt(
      id: 7,
      name: 'Card',
      originalBalanceCents: 20000,
      defaultPaymentCents: 4000,
      paymentStartDate: DateTime(2026, 9, 28),
      repayments: [
        DebtRepayment(
          date: DateTime(2026, 9, 15),
          amountCents: 3000,
          status: 'recorded',
        ),
      ],
    );
    final recurring = RecurringPayment(
      id: 3,
      name: 'Subscription',
      amountCents: -1000,
      direction: 'out',
      category: 'Subscriptions',
      frequency: 'monthly',
      dueDay: 30,
      startDate: DateTime(2026, 9, 1),
    );
    final anchors = [
      BalanceAnchor(id: 1, date: DateTime(2026, 9, 1), totalCents: 100000),
      BalanceAnchor(id: 2, date: DateTime(2026, 9, 25), totalCents: 95000),
    ];
    final oneOffs = [
      OneOffTransaction(
        id: 1,
        date: DateTime(2026, 9, 5),
        name: 'Refund',
        amountCents: 10000,
        direction: 'in',
        category: 'Other',
      ),
      OneOffTransaction(
        id: 2,
        date: DateTime(2026, 9, 27),
        name: 'Fuel',
        amountCents: -5000,
        direction: 'out',
        category: 'Transport',
      ),
    ];
    final occurrences = [
      PaymentOccurrence(
        recurringPaymentId: 9,
        date: DateTime(2026, 9, 10),
        name: 'Rent',
        amountCents: -2000,
        direction: 'out',
        category: 'Housing',
      ),
    ];

    final recorded = activityEvents(
      start: DateTime(2026, 9, 1),
      end: DateTime(2026, 9, 30),
      asOf: DateTime(2026, 9, 22),
      anchors: anchors,
      recurring: [recurring],
      oneOffs: oneOffs,
      debts: [debt],
      paymentOccurrences: occurrences,
      holidays: <DateTime>{},
    );
    expect(
      activityRecordedMoneyInCents(recorded, DateTime(2026, 9, 22)),
      10000,
    );
    expect(
      activityRecordedMoneyOutCents(recorded, DateTime(2026, 9, 22)),
      3000,
    );
    expect(recorded.any((e) => e.name == 'Fuel'), false);
    expect(recorded.where((e) => e.kind == 'balance_anchor').length, 2);
    expect(
      activityEventIsPlanned(
        recorded.firstWhere(
          (e) => e.sourceId == 2 && e.kind == 'balance_anchor',
        ),
        DateTime(2026, 9, 22),
      ),
      true,
    );

    final withPlanned = activityEvents(
      start: DateTime(2026, 9, 1),
      end: DateTime(2026, 9, 30),
      asOf: DateTime(2026, 9, 22),
      anchors: anchors,
      recurring: [recurring],
      oneOffs: oneOffs,
      debts: [debt],
      paymentOccurrences: occurrences,
      holidays: <DateTime>{},
      includePlannedFuture: true,
    );
    expect(
      withPlanned.any((e) => e.name == 'Fuel' && e.kind == 'one_off'),
      true,
    );
    expect(
      withPlanned.any((e) => e.name == 'Subscription' && e.kind == 'recurring'),
      true,
    );
    expect(
      withPlanned.any((e) => e.name == 'Card' && e.kind == 'debt_repayment'),
      true,
    );
    expect(
      activityRecordedMoneyOutCents(withPlanned, DateTime(2026, 9, 22)),
      3000,
    );
  });
  test('monthly recurrence keeps original anchor day after a short month', () {
    final rule = RecurringPayment(
      name: 'Month end',
      amountCents: -1000,
      frequency: 'monthly',
      startDate: DateTime(2026, 1, 31),
      dueDay: 31,
      workingDayRule: 'exact',
    );
    final events = recurringOccurrences(
      rule,
      DateTime(2026, 1, 1),
      DateTime(2026, 6, 30),
      <DateTime>{},
    );
    expect(
      events
          .map((e) => DateTime(e.date.year, e.date.month, e.date.day))
          .toList(),
      <DateTime>[
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 28),
        DateTime(2026, 3, 31),
        DateTime(2026, 4, 30),
        DateTime(2026, 5, 31),
        DateTime(2026, 6, 30),
      ],
    );
  });

  test('monthly debt schedule keeps original anchor day after February', () {
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 60000,
      defaultPaymentCents: 10000,
      paymentStartDate: DateTime(2026, 1, 31),
      paymentFrequency: 'monthly',
    );
    final payments = plannedDebtPayments(debt, DateTime(2026, 1, 1));
    expect(payments.take(6).map((p) => p.date).toList(), <DateTime>[
      DateTime(2026, 1, 31),
      DateTime(2026, 2, 28),
      DateTime(2026, 3, 31),
      DateTime(2026, 4, 30),
      DateTime(2026, 5, 31),
      DateTime(2026, 6, 30),
    ]);
  });

  test('month anchors 28 through 31 recover after leap-year February', () {
    final expected = <int, List<DateTime>>{
      28: [DateTime(2024, 2, 28), DateTime(2024, 3, 28)],
      29: [DateTime(2024, 2, 29), DateTime(2024, 3, 29)],
      30: [DateTime(2024, 2, 29), DateTime(2024, 3, 30)],
      31: [DateTime(2024, 2, 29), DateTime(2024, 3, 31)],
    };

    for (final anchorDay in expected.keys) {
      var cursor = DateTime(2024, 1, anchorDay);
      final dates = <DateTime>[];
      for (var i = 0; i < 2; i++) {
        cursor = advanceFrequency(cursor, 'monthly', anchorDay: anchorDay);
        dates.add(cursor);
      }
      expect(dates, expected[anchorDay], reason: 'anchor day $anchorDay');
    }
  });

  test('quarterly recurrence retains day 31 after 30-day month', () {
    final events = recurringOccurrences(
      RecurringPayment(
        name: 'Quarterly',
        amountCents: -1000,
        frequency: 'quarterly',
        startDate: DateTime(2026, 1, 31),
        workingDayRule: 'exact',
      ),
      DateTime(2026, 1, 1),
      DateTime(2026, 10, 31),
      <DateTime>{},
    );

    expect(events.map((event) => event.date).toList(), <DateTime>[
      DateTime(2026, 1, 31),
      DateTime(2026, 4, 30),
      DateTime(2026, 7, 31),
      DateTime(2026, 10, 31),
    ]);
  });

  test('yearly recurrence recovers leap-day anchor in the next leap year', () {
    final events = recurringOccurrences(
      RecurringPayment(
        name: 'Leap year',
        amountCents: -1000,
        frequency: 'yearly',
        startDate: DateTime(2024, 2, 29),
        workingDayRule: 'exact',
      ),
      DateTime(2024, 2, 1),
      DateTime(2028, 3, 1),
      <DateTime>{},
    );

    expect(events.map((event) => event.date).toList(), <DateTime>[
      DateTime(2024, 2, 29),
      DateTime(2025, 2, 28),
      DateTime(2026, 2, 28),
      DateTime(2027, 2, 28),
      DateTime(2028, 2, 29),
    ]);
  });

  test('custom month recurrence retains immutable day 31 anchor', () {
    final events = recurringOccurrences(
      RecurringPayment(
        name: 'Every two months',
        amountCents: -1000,
        frequency: 'custom',
        startDate: DateTime(2025, 12, 31),
        customEvery: 2,
        customUnit: 'months',
        workingDayRule: 'exact',
      ),
      DateTime(2025, 12, 1),
      DateTime(2026, 6, 30),
      <DateTime>{},
    );

    expect(events.map((event) => event.date).toList(), <DateTime>[
      DateTime(2025, 12, 31),
      DateTime(2026, 2, 28),
      DateTime(2026, 4, 30),
      DateTime(2026, 6, 30),
    ]);
  });

  test('quarterly and custom-month debt schedules retain their anchor day', () {
    final quarterly = plannedDebtPayments(
      Debt(
        name: 'Quarterly loan',
        originalBalanceCents: 40000,
        defaultPaymentCents: 10000,
        paymentStartDate: DateTime(2026, 1, 31),
        paymentFrequency: 'quarterly',
      ),
      DateTime(2026, 1, 1),
    );
    expect(
      quarterly.take(4).map((payment) => payment.date).toList(),
      <DateTime>[
        DateTime(2026, 1, 31),
        DateTime(2026, 4, 30),
        DateTime(2026, 7, 31),
        DateTime(2026, 10, 31),
      ],
    );

    final custom = plannedDebtPayments(
      Debt(
        name: 'Custom loan',
        originalBalanceCents: 40000,
        defaultPaymentCents: 10000,
        paymentStartDate: DateTime(2025, 12, 31),
        paymentFrequency: 'custom',
        customEvery: 2,
        customUnit: 'months',
      ),
      DateTime(2025, 12, 1),
    );
    expect(custom.take(4).map((payment) => payment.date).toList(), <DateTime>[
      DateTime(2025, 12, 31),
      DateTime(2026, 2, 28),
      DateTime(2026, 4, 30),
      DateTime(2026, 6, 30),
    ]);
  });

  test('unrecorded debt payment due today remains in today plan', () {
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 20000,
      defaultPaymentCents: 10000,
      paymentStartDate: DateTime(2026, 9, 26),
      paymentFrequency: 'monthly',
    );
    final payments = plannedDebtPayments(debt, DateTime(2026, 9, 26));
    expect(payments.first.date, DateTime(2026, 9, 26));
    expect(payments.first.amountCents, 10000);
  });

  test('matched bank transaction suppresses frozen recurring occurrence', () {
    final date = DateTime(2026, 9, 1);
    final events = generateEvents(
      recurring: const [],
      oneOffs: [
        OneOffTransaction(
          date: date,
          name: 'Booked rent',
          amountCents: -10000,
          sourceType: 'bank',
          matchState: 'matched',
          matchedRecurringPaymentId: 42,
          matchedScheduledDate: date,
        ),
      ],
      debts: const [],
      paymentOccurrences: [
        PaymentOccurrence(
          recurringPaymentId: 42,
          date: date,
          name: 'Rent',
          amountCents: -10000,
        ),
      ],
      holidays: <DateTime>{},
      start: date,
      end: date,
      debtAsOf: date,
    );

    expect(events.where((event) => event.kind == 'actual_recurring'), isEmpty);
    expect(events.where((event) => event.kind == 'one_off').length, 1);
  });

  test('activity also suppresses matched frozen recurring occurrence', () {
    final date = DateTime(2026, 9, 1);
    final events = activityEvents(
      start: date,
      end: date,
      asOf: DateTime(2026, 9, 2),
      anchors: const [],
      recurring: const [],
      oneOffs: [
        OneOffTransaction(
          date: date,
          name: 'Booked rent',
          amountCents: -10000,
          sourceType: 'bank',
          matchState: 'matched',
          matchedRecurringPaymentId: 42,
          matchedScheduledDate: date,
        ),
      ],
      debts: const [],
      paymentOccurrences: [
        PaymentOccurrence(
          recurringPaymentId: 42,
          date: date,
          name: 'Rent',
          amountCents: -10000,
        ),
      ],
      holidays: <DateTime>{},
    );

    expect(events.where((event) => event.kind == 'actual_recurring'), isEmpty);
    expect(events.where((event) => event.kind == 'one_off').length, 1);
  });

  test('same-day recurring plan remains due after bank balance anchor', () {
    final date = DateTime(2026, 9, 24);
    final balance = balanceAtEndOfDay(
      target: date,
      anchors: [
        BalanceAnchor(
          date: date,
          totalCents: 100000,
          sourceType: 'bank',
          effectiveAt: DateTime.utc(2026, 9, 24, 10),
          sourceSyncBatchId: 10,
        ),
      ],
      recurring: [
        RecurringPayment(
          id: 1,
          name: 'Salary',
          amountCents: 20000,
          direction: 'in',
          frequency: 'monthly',
          dueDay: 24,
          startDate: DateTime(2026, 1, 24),
        ),
      ],
      oneOffs: const [],
      debts: const [],
      holidays: <DateTime>{},
    );
    expect(balance, 120000);
  });

  test('same-day unpaid debt plan remains due after bank balance anchor', () {
    final date = DateTime(2026, 9, 24);
    final balance = balanceAtEndOfDay(
      target: date,
      anchors: [
        BalanceAnchor(
          date: date,
          totalCents: 100000,
          sourceType: 'bank',
          effectiveAt: DateTime.utc(2026, 9, 24, 10),
          sourceSyncBatchId: 10,
        ),
      ],
      recurring: const [],
      oneOffs: const [],
      debts: [
        Debt(
          id: 1,
          name: 'Loan',
          originalBalanceCents: 50000,
          defaultPaymentCents: 10000,
          paymentStartDate: date,
          paymentFrequency: 'monthly',
        ),
      ],
      holidays: <DateTime>{},
    );
    expect(balance, 90000);
  });

  test('manual same-day anchor keeps reset semantics for date-only plans', () {
    final date = DateTime(2026, 9, 24);
    final balance = balanceAtEndOfDay(
      target: date,
      anchors: [
        BalanceAnchor(date: date, totalCents: 100000, sourceType: 'manual'),
      ],
      recurring: [
        RecurringPayment(
          id: 1,
          name: 'Salary',
          amountCents: 20000,
          direction: 'in',
          frequency: 'monthly',
          dueDay: 24,
          startDate: DateTime(2026, 1, 24),
        ),
      ],
      oneOffs: const [],
      debts: const [],
      holidays: <DateTime>{},
    );
    expect(balance, 100000);
  });

  test('same-day bank anchor keeps unmatched recurring items still due', () {
    final anchor = BalanceAnchor(
      date: DateTime(2026, 9, 26),
      totalCents: 100000,
      sourceType: 'bank',
      effectiveAt: DateTime.utc(2026, 9, 26, 12),
    );
    final salary = RecurringPayment(
      name: 'Salary',
      amountCents: 50000,
      direction: 'in',
      frequency: 'monthly',
      dueDay: 26,
      startDate: DateTime(2026, 1, 26),
    );
    final bill = RecurringPayment(
      name: 'Bill',
      amountCents: -10000,
      direction: 'out',
      frequency: 'monthly',
      dueDay: 26,
      startDate: DateTime(2026, 1, 26),
    );

    final result = projectMonth(
      year: 2026,
      month: 9,
      asOf: DateTime(2026, 9, 26),
      thresholdCents: 0,
      anchors: [anchor],
      recurring: [salary, bill],
      oneOffs: const [],
      debts: const [],
      holidays: const {},
    );

    expect(result.days[25].closingBalanceCents, 140000);
  });

  test('same-day bank anchor keeps unrecorded debt payment still due', () {
    final anchor = BalanceAnchor(
      date: DateTime(2026, 9, 26),
      totalCents: 100000,
      sourceType: 'bank',
      effectiveAt: DateTime.utc(2026, 9, 26, 12),
    );
    final debt = Debt(
      name: 'Loan',
      originalBalanceCents: 20000,
      defaultPaymentCents: 10000,
      paymentStartDate: DateTime(2026, 9, 26),
      paymentFrequency: 'monthly',
    );

    final result = projectMonth(
      year: 2026,
      month: 9,
      asOf: DateTime(2026, 9, 26),
      thresholdCents: 0,
      anchors: [anchor],
      recurring: const [],
      oneOffs: const [],
      debts: [debt],
      holidays: const {},
    );

    expect(result.days[25].closingBalanceCents, 90000);
  });

  test('forecast bank anchor keeps unrecorded same-day debt payment due', () {
    final date = DateTime(2026, 9, 26);
    final result = projectForecast(
      start: date,
      end: date,
      asOf: date,
      thresholdCents: 0,
      anchors: [
        BalanceAnchor(
          date: date,
          totalCents: 100000,
          sourceType: 'bank',
          effectiveAt: DateTime.utc(2026, 9, 26, 12),
        ),
      ],
      recurring: const [],
      oneOffs: const [],
      debts: [
        Debt(
          name: 'Loan',
          originalBalanceCents: 20000,
          defaultPaymentCents: 10000,
          paymentStartDate: date,
          paymentFrequency: 'monthly',
        ),
      ],
      holidays: const {},
    );

    expect(result.days.single.closingBalanceCents, 90000);
  });

  // Regression: unsupported directions must never silently normalize.
  test('signed payment direction rejects unsupported values', () {
    expect(
      () => signedPaymentAmount(100, 'sideways'),
      throwsA(isA<ArgumentError>()),
    );
  });
  test(
    'monthly recurrence remains monotonic and restores immutable anchor across ten years',
    () {
      for (final anchorDay in <int>[28, 29, 30, 31]) {
        var cursor = DateTime(2024, 1, anchorDay);
        for (var i = 0; i < 120; i++) {
          final next = advanceFrequency(
            cursor,
            'monthly',
            anchorDay: anchorDay,
          );
          expect(
            next.isAfter(cursor),
            true,
            reason: 'anchor day $anchorDay at step $i',
          );
          final monthLast = lastDayOfMonth(next.year, next.month).day;
          expect(
            next.day,
            anchorDay.clamp(1, monthLast),
            reason: 'anchor day $anchorDay at ${next.year}-${next.month}',
          );
          cursor = next;
        }
      }
    },
  );

  test(
    'large-range generated events preserve deterministic total movement',
    () {
      final start = DateTime(2026, 1, 1);
      final end = DateTime(2030, 12, 31);
      final events = generateEvents(
        recurring: [
          RecurringPayment(
            name: 'Monthly income',
            amountCents: 100000,
            direction: 'in',
            frequency: 'monthly',
            dueDay: 1,
            startDate: start,
            workingDayRule: 'exact',
          ),
          RecurringPayment(
            name: 'Weekly outgoing',
            amountCents: -1000,
            direction: 'out',
            frequency: 'weekly',
            startDate: start,
            workingDayRule: 'exact',
          ),
        ],
        oneOffs: const [],
        debts: const [],
        holidays: const {},
        start: start,
        end: end,
        debtAsOf: start,
      );

      final monthly = events
          .where((event) => event.name == 'Monthly income')
          .toList();
      final weekly = events
          .where((event) => event.name == 'Weekly outgoing')
          .toList();
      expect(monthly, hasLength(60));
      expect(weekly, hasLength(261));
      expect(
        events.fold<int>(0, (sum, event) => sum + event.amountCents),
        60 * 100000 - 261 * 1000,
      );
    },
  );

  test(
    'balance correction is a reset and remains neutral to day movement totals',
    () {
      final projection = projectMonth(
        year: 2026,
        month: 9,
        asOf: DateTime(2026, 9, 30),
        thresholdCents: 0,
        anchors: [
          BalanceAnchor(date: DateTime(2026, 9, 1), totalCents: 100000),
          BalanceAnchor(date: DateTime(2026, 9, 15), totalCents: 125000),
        ],
        recurring: const [],
        oneOffs: const [],
        debts: const [],
        holidays: const {},
      );

      final correctionDay = projection.days[14];
      expect(correctionDay.closingBalanceCents, 125000);
      expect(dayAdjustmentCents(correctionDay), 0);
      expect(balanceAnchorAdjustmentCents(correctionDay), 25000);
    },
  );
}
