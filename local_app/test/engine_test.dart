import 'package:flutter_test/flutter_test.dart';
import 'package:money_calendar/engine.dart';
import 'package:money_calendar/models.dart';

void main() {
  test('four-week rule can occur twice in a month', () {
    final rule = RecurringPayment(name:'Credits', amountCents:25100, frequency:'every_4_weeks', startDate:DateTime(2026,8,17));
    final events = recurringOccurrences(rule, DateTime(2027,3,1), DateTime(2027,3,31), <DateTime>{});
    expect(events.map((e)=>e.date.day).toList(), [1,29]);
  });

  test('debt repayment is capped at remaining debt', () {
    final debt = Debt(name:'Loan', originalBalanceCents:40000, defaultPaymentCents:70000, repayments:[DebtRepayment(date:DateTime(2026,10,1), amountCents:100000)]);
    final events = debtRepaymentEvents([debt], DateTime(2026,10,1), DateTime(2026,10,31));
    expect(events.single.amountCents, -40000);
  });

  test('working-day shift across month boundary is retained', () {
    final rule = RecurringPayment(name:'Bill', amountCents:-1000, frequency:'monthly', dueDay:31, workingDayRule:'next_working_day');
    final events = recurringOccurrences(rule, DateTime(2027,2,1), DateTime(2027,2,28), <DateTime>{});
    expect(events.any((e)=>e.date.month==2), true);
  });

  test('later anchor resets projected balance', () {
    final result = balanceAtEndOfDay(
      target: DateTime(2026,9,14),
      anchors:[BalanceAnchor(date:DateTime(2026,9,1),totalCents:10000),BalanceAnchor(date:DateTime(2026,9,14),totalCents:34230)],
      recurring:const[], oneOffs:const[], debts:const[], holidays:<DateTime>{},
    );
    expect(result,34230);
  });
}
