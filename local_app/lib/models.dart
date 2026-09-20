class RecurringPayment {
  final int? id;
  final String name;
  final int amountCents;
  final String frequency;
  final int? dueDay;
  final DateTime? startDate;
  final DateTime? endDate;
  final String workingDayRule;
  final bool active;

  const RecurringPayment({
    this.id,
    required this.name,
    required this.amountCents,
    required this.frequency,
    this.dueDay,
    this.startDate,
    this.endDate,
    this.workingDayRule = 'exact',
    this.active = true,
  });
}

class BalanceAnchor {
  final int? id;
  final DateTime date;
  final int totalCents;
  final String? note;

  const BalanceAnchor({this.id, required this.date, required this.totalCents, this.note});
}

class OneOffTransaction {
  final int? id;
  final DateTime date;
  final String name;
  final int amountCents;

  const OneOffTransaction({this.id, required this.date, required this.name, required this.amountCents});
}

class DebtRepayment {
  final int? id;
  final DateTime date;
  final int amountCents;
  final String status;

  const DebtRepayment({this.id, required this.date, required this.amountCents, this.status = 'planned'});
}

class Debt {
  final int? id;
  final String name;
  final int originalBalanceCents;
  final int defaultPaymentCents;
  final bool active;
  final List<DebtRepayment> repayments;

  const Debt({
    this.id,
    required this.name,
    required this.originalBalanceCents,
    required this.defaultPaymentCents,
    this.active = true,
    this.repayments = const [],
  });
}

class MoneyEvent {
  final DateTime date;
  final String name;
  final int amountCents;
  final String kind;

  const MoneyEvent(this.date, this.name, this.amountCents, this.kind);
}

class DayProjection {
  final DateTime date;
  final int? closingBalanceCents;
  final List<MoneyEvent> events;
  final bool lowBalance;

  const DayProjection({
    required this.date,
    required this.closingBalanceCents,
    required this.events,
    required this.lowBalance,
  });
}

class MonthProjection {
  final DateTime month;
  final int? openingBalanceCents;
  final int? closingBalanceCents;
  final int? lowestBalanceCents;
  final DateTime? lowestBalanceDate;
  final int thresholdCents;
  final List<DayProjection> days;

  const MonthProjection({
    required this.month,
    required this.openingBalanceCents,
    required this.closingBalanceCents,
    required this.lowestBalanceCents,
    required this.lowestBalanceDate,
    required this.thresholdCents,
    required this.days,
  });
}
