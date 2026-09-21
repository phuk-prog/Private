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
    final debt = Debt(name:'Loan', originalBalanceCents:40000, defaultPaymentCents:70000, paymentStartDate:DateTime(2026,10,1), repayments:[DebtRepayment(date:DateTime(2026,10,1), amountCents:100000)]);
    final events = debtRepaymentEvents([debt], DateTime(2026,10,1), DateTime(2026,10,31));
    expect(events.single.amountCents, -40000);
  });

  test('custom recurring interval works in weeks', () {
    final rule = RecurringPayment(name:'Custom', amountCents:-100, frequency:'custom', startDate:DateTime(2026,1,1), customEvery:3, customUnit:'weeks');
    final events = recurringOccurrences(rule, DateTime(2026,1,1), DateTime(2026,2,28), <DateTime>{});
    expect(events.length, 3);
  });

  test('default debt payments project until the final capped payment', () {
    final debt = Debt(name:'Loan', originalBalanceCents:100000, defaultPaymentCents:30000, paymentStartDate:DateTime(2026,10,1));
    final payments = allDebtPayments(debt);
    expect(payments.map((p)=>p.amountCents).toList(), [30000,30000,30000,10000]);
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

  test('regional holidays include UK bank holidays', () {
    final ew = regionalBankHolidays(2026, 'england_wales');
    expect(ew.any((d)=>d.month==12 && (d.day==25 || d.day==28)), true);
    final ni = regionalBankHolidays(2026, 'northern_ireland');
    expect(ni.any((d)=>d.month==3 && d.day==17), true);
  });

  test('holiday range keeps custom holidays alongside regional ones', () {
    final custom = {DateTime(2026, 9, 21)};
    final all = holidaysForRange(DateTime(2026,9,1), DateTime(2026,9,30), 'england_wales', custom);
    expect(all.any((d)=>sameDay(d,DateTime(2026,9,21))), true);
  });

  test('recurring end date stops future occurrences', () {
    final rule=RecurringPayment(
      name:'Temporary',amountCents:-1000,frequency:'weekly',
      startDate:DateTime(2026,9,1),endDate:DateTime(2026,9,15),
    );
    final events=recurringOccurrences(rule,DateTime(2026,9,1),DateTime(2026,10,1),<DateTime>{});
    expect(events.map((e)=>e.date.day).toList(),[1,8,15]);
  });

  test('larger debt override shortens later schedule and final payment remains capped', () {
    final debt=Debt(
      name:'Loan',originalBalanceCents:100000,defaultPaymentCents:20000,
      paymentStartDate:DateTime(2026,1,1),
      repayments:[DebtRepayment(date:DateTime(2026,1,1),amountCents:50000)],
    );
    final plan=allDebtPayments(debt);
    expect(plan.map((p)=>p.amountCents).toList(),[50000,20000,20000,10000]);
  });

  test('smaller debt override extends schedule', () {
    final debt=Debt(
      name:'Loan',originalBalanceCents:100000,defaultPaymentCents:30000,
      paymentStartDate:DateTime(2026,1,1),
      repayments:[DebtRepayment(date:DateTime(2026,1,1),amountCents:10000)],
    );
    final plan=allDebtPayments(debt);
    expect(plan.map((p)=>p.amountCents).toList(),[10000,30000,30000,30000]);
  });

  test('other recurring interval uses user-defined cadence', () {
    final rule=RecurringPayment(
      name:'Other',amountCents:-500,frequency:'other',
      startDate:DateTime(2026,1,1),customEvery:10,customUnit:'days',
    );
    final events=recurringOccurrences(rule,DateTime(2026,1,1),DateTime(2026,1,31),<DateTime>{});
    expect(events.map((e)=>e.date.day).toList(),[1,11,21,31]);
  });
}
