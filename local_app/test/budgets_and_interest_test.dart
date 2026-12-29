import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/app/category_colours.dart';
import 'package:money_calendar/database.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/finance/budgets.dart';
import 'package:money_calendar/models.dart';

void main() {
  final start = DateTime(2027, 1, 5);
  Debt loan({int apr = 0, int payment = 18000}) => Debt(
    id: 1,
    name: 'Loan',
    originalBalanceCents: 216000,
    defaultPaymentCents: payment,
    paymentStartDate: start,
    aprBasisPoints: apr,
  );

  group('interest', () {
    test('a debt without interest is unchanged', () {
      final plan = projectDebt(loan(), DateTime(2026, 12, 28));
      expect(plan.futurePayments, hasLength(12));
      expect(plan.payoffDate, DateTime(2027, 12, 5));
      expect(plan.interestCents, 0);
    });

    test('interest adds payments and matches a hand-worked figure', () {
      // 12% a year on £1,000 for 365 days, paid off in one go.
      final once = Debt(
        name: 'Once',
        originalBalanceCents: 100000,
        defaultPaymentCents: 500000,
        paymentStartDate: DateTime(2027, 1, 1),
        aprBasisPoints: 1200,
      );
      final plan = projectDebt(once, DateTime(2026, 1, 1));
      expect(plan.futurePayments.single.amountCents, 112000);
      expect(plan.interestCents, 12000);

      final slow = projectDebt(loan(apr: 1990), DateTime(2026, 12, 28));
      expect(slow.futurePayments.length, greaterThan(12));
      expect(
        slow.futurePayments.fold<int>(0, (s, p) => s + p.amountCents),
        216000 + slow.interestCents!,
      );
      final fast = projectDebt(
        loan(apr: 1990, payment: 24000),
        DateTime(2026, 12, 28),
      );
      expect(fast.interestCents, lessThan(slow.interestCents!));
    });

    test('payments below the interest never clear it but still go out', () {
      final plan = projectDebt(
        loan(apr: 4000, payment: 1000),
        DateTime(2026, 12, 28),
      );
      expect(plan.payoffDate, isNull);
      expect(plan.interestCents, isNull);
      expect(plan.futurePayments.every((p) => p.amountCents == 1000), isTrue);
    });

    test('rates are read and shown the way people type them', () {
      expect(parseApr(''), 0);
      expect(parseApr('19.9%'), 1990);
      expect(parseApr(' 5 '), 500);
      expect(parseApr('19,9'), 1990);
      for (final bad in ['abc', '-3', '1.234', '9999']) {
        expect(parseApr(bad), isNull, reason: bad);
      }
      expect(aprText(1990), '19.9%');
      expect(aprText(1000), '10%');
      expect(aprText(1995), '19.95%');
    });
  });

  group('one payment', () {
    final rule = RecurringPayment(
      id: 7,
      name: 'Power',
      amountCents: -9600,
      frequency: 'monthly',
      dueDay: 10,
      startDate: DateTime(2026, 1, 1),
    );
    List<(DateTime, int)> run(RecurringPayment r) => [
      for (final e in recurringOccurrences(
        r,
        DateTime(2027, 1, 1),
        DateTime(2027, 3, 31),
        const {},
      ))
        (e.date, e.amountCents),
    ];

    test('can cost something else, be skipped, or both move and change', () {
      final jan = DateTime(2027, 1, 10), feb = DateTime(2027, 2, 10);
      final mar = DateTime(2027, 3, 10);
      expect(run(rule.copyWith(changedAmounts: {jan: -10450, feb: 0})), [
        (jan, -10450),
        (mar, -9600),
      ]);
      expect(
        run(
          rule.copyWith(
            movedDates: {jan: DateTime(2027, 1, 14)},
            changedAmounts: {jan: -10450},
          ),
        ).first,
        (DateTime(2027, 1, 14), -10450),
      );
    });
  });

  group('budgets', () {
    final today = DateTime(2026, 12, 28);
    OneOffTransaction spend(
      int cents,
      String category, {
      DateTime? on,
      int? matched,
    }) => OneOffTransaction(
      date: on ?? today,
      name: 'x',
      amountCents: cents,
      category: category,
      matchedRecurringPaymentId: matched,
    );

    test('count only this month, one-off spending so far', () {
      final result = budgetStatuses(
        limits: {'Food': 10000, 'Transport': 5000},
        oneOffs: [
          spend(-6400, 'food'),
          spend(-1600, 'Food', on: DateTime(2026, 12, 1)),
          spend(-9000, 'Food', on: DateTime(2026, 11, 30)),
          spend(-9000, 'Food', on: DateTime(2026, 12, 29)),
          spend(-9000, 'Food', matched: 3),
          spend(9000, 'Food'),
          spend(-5001, 'Transport'),
        ],
        today: today,
        categoryOf: normalisedCategory,
      );
      expect(result.first.spentCents, 8000);
      expect(result.first.isNearlyGone, isTrue);
      expect(result.last.isOver, isTrue);
      expect(result.last.leftCents, -1);
    });
  });

  test('choices are saved, restored from a backup and cleared', () async {
    final dir = Directory.systemTemp.createTempSync('budgets_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = await LocalDatabase.openAtPath('${dir.path}/a.sqlite');
    final due = DateTime(2027, 1, 10);
    a.addRecurring(
      RecurringPayment(
        name: 'Power',
        amountCents: -9600,
        frequency: 'monthly',
        dueDay: 10,
        startDate: DateTime(2026, 1, 1),
      ),
    );
    final bill = a.recurringPayments().single.id!;
    final debt = a.insertDebt('Card', 50000, 5000, paymentStartDate: start);
    a
      ..setBudget('Food', 15000)
      ..setPaymentAmount(bill, due, 0)
      ..setDebtApr(debt, 1990);
    void check(LocalDatabase s) {
      expect(s.budgets(), {'Food': 15000});
      expect(s.recurringPayments().single.changedAmounts, {due: 0});
      expect(s.debts().single.aprBasisPoints, 1990);
    }

    check(a);
    final copy = '${dir.path}/copy.sqlite';
    a.db.execute('VACUUM INTO ?', [copy]);
    final b = await LocalDatabase.openAtPath('${dir.path}/b.sqlite');
    b
      ..setBudget('Transport', 1)
      ..restoreFromBackup(copy);
    check(b);
    b
      ..setBudget('Food', null)
      ..setPaymentAmount(bill, due, null)
      ..setDebtApr(debt, 0);
    expect(b.budgets(), isEmpty);
    expect(b.recurringPayments().single.changedAmounts, isEmpty);
    expect(b.debts().single.aprBasisPoints, 0);
    a.close();
    b.close();
  });
}
