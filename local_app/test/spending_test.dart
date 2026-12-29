import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/finance/reminders.dart';
import 'package:money_calendar/finance/spending.dart';
import 'package:money_calendar/models.dart';

void main() {
  final today = DateTime(2026, 12, 28);

  test('totals split bills, debts and everyday spending', () {
    final totals = moneyTotals([
      MoneyEvent(today, 'Wages', 200000, 'recurring'),
      MoneyEvent(today, 'Rent', -85000, 'recurring'),
      MoneyEvent(today, 'Old rent', -1000, 'actual_recurring'),
      MoneyEvent(today, 'Loan', -10000, 'debt_recorded'),
      MoneyEvent(today, 'Loan', -5000, 'debt_extra'),
      MoneyEvent(today, 'Food', -2500, 'one_off'),
      MoneyEvent(today, 'Balance', 0, 'balance_anchor'),
    ]);
    expect(totals.incomeCents, 200000);
    expect(totals.billsCents, 86000);
    expect(totals.debtsCents, 15000);
    expect(totals.everydayCents, 2500);
    expect(totals.outCents, 103500);
  });

  test('recent entries are the ones used most, once each', () {
    OneOffTransaction t(String name, int daysAgo, {String category = 'Food'}) =>
        OneOffTransaction(
          date: today.subtract(Duration(days: daysAgo)),
          name: name,
          amountCents: -100,
          category: category,
        );
    final recent = recentEntries(
      [
        t('Tesco', 40),
        t('tesco ', 2, category: 'Other'),
        t('Boots', 1),
        t('Old', 200),
        t('Later', -3),
      ],
      direction: 'out',
      today: today,
    );
    expect([for (final e in recent) e.name.trim()], ['tesco', 'Boots']);
    expect(recent.first.category, 'Other');
  });

  test('goals work out a monthly amount and survive being saved', () {
    final goal = SavingsGoal(
      name: 'Holiday',
      targetCents: 120000,
      by: DateTime(2027, 6, 28),
      accountId: 4,
      savedCents: 500,
    );
    expect(goal.monthlyCents(0, today), 20000);
    expect(goal.monthlyCents(119999, today), 100);
    expect(goal.monthlyCents(120000, today), isNull);
    expect(goal.monthlyCents(0, DateTime(2027, 7, 1)), isNull);
    expect(goal.monthlyCents(0, DateTime(2027, 6, 20)), 120000);
    final read = SavingsGoal.decode(2, goal.encode())!;
    expect(
      (read.id, read.name, read.targetCents, read.by, read.accountId),
      (2, 'Holiday', 120000, DateTime(2027, 6, 28), 4),
    );
    expect(read.savedCents, 500);
    for (final bad in ['', '[]', '{"name":1}', 'null']) {
      expect(SavingsGoal.decode(1, bad), isNull, reason: bad);
    }
  });

  test('the balance nudge comes a week after the last check', () {
    List<DateTime> plan(DateTime? last) => [
      for (final r in planReminders(
        options: const ReminderOptions(balance: true),
        bills: const [],
        income: const [],
        outlooks: const [],
        now: DateTime(2026, 12, 28, 10),
        money: (c) => '$c',
        dateText: (d) => '$d',
        lastBalanceCheck: last,
      ))
        if (r.title == 'Check your balance') r.at,
    ];
    expect(plan(DateTime(2026, 12, 26)).first, DateTime(2027, 1, 2, 9));
    expect(plan(DateTime(2026, 11, 1)).first, DateTime(2026, 12, 29, 9));
    expect(plan(DateTime(2026, 12, 26)), hasLength(4));
    expect(plan(null), isEmpty);
  });
}
