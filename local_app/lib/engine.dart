import 'models.dart';

DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime lastDayOfMonth(int year, int month) => DateTime(year, month + 1, 0);
DateTime addMonths(DateTime d, int months) {
  final first = DateTime(d.year, d.month + months, 1);
  final maxDay = lastDayOfMonth(first.year, first.month).day;
  return DateTime(first.year, first.month, d.day.clamp(1, maxDay).toInt());
}

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

bool isWorkingDay(DateTime d, Set<DateTime> holidays) {
  final normalized = day(d);
  return d.weekday <= DateTime.friday && !holidays.any((h) => sameDay(h, normalized));
}

DateTime nextWorkingDay(DateTime d, Set<DateTime> holidays) {
  var x = day(d);
  while (!isWorkingDay(x, holidays)) {
    x = x.add(const Duration(days: 1));
  }
  return x;
}

DateTime previousWorkingDay(DateTime d, Set<DateTime> holidays) {
  var x = day(d);
  while (!isWorkingDay(x, holidays)) {
    x = x.subtract(const Duration(days: 1));
  }
  return x;
}

DateTime applyWorkingDayRule(DateTime base, String rule, Set<DateTime> holidays) {
  switch (rule.toLowerCase().replaceAll(' ', '_')) {
    case 'exact':
    case 'exact_date':
    case 'none':
      return day(base);
    case 'next_working_day':
      return nextWorkingDay(base, holidays);
    case 'previous_working_day':
      return previousWorkingDay(base, holidays);
    case 'first_working_day':
      return nextWorkingDay(DateTime(base.year, base.month, 1), holidays);
    case 'last_working_day':
      return previousWorkingDay(lastDayOfMonth(base.year, base.month), holidays);
    default:
      throw ArgumentError('Unknown working-day rule: $rule');
  }
}

List<MoneyEvent> recurringOccurrences(
  RecurringPayment rule,
  DateTime start,
  DateTime end,
  Set<DateTime> holidays,
) {
  if (!rule.active) return const [];
  final out = <MoneyEvent>[];
  final frequency = rule.frequency.toLowerCase().replaceAll(' ', '_');

  if (frequency == 'monthly') {
    if (rule.dueDay == null) return const [];
    var cursor = DateTime(start.year, start.month - 1, 1);
    final endMonth = DateTime(end.year, end.month + 1, 1);
    while (!cursor.isAfter(endMonth)) {
      final maxDay = lastDayOfMonth(cursor.year, cursor.month).day;
      final base = DateTime(cursor.year, cursor.month, rule.dueDay!.clamp(1, maxDay).toInt());
      final actual = applyWorkingDayRule(base, rule.workingDayRule, holidays);
      final inWindow = !actual.isBefore(day(start)) && !actual.isAfter(day(end));
      final afterStart = rule.startDate == null || !actual.isBefore(day(rule.startDate!));
      final beforeEnd = rule.endDate == null || !actual.isAfter(day(rule.endDate!));
      if (inWindow && afterStart && beforeEnd) {
        out.add(MoneyEvent(actual, rule.name, rule.amountCents, 'recurring'));
      }
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    return out;
  }

  if (frequency == 'every_4_weeks' || frequency == '4_weeks' || frequency == 'four_weekly') {
    if (rule.startDate == null) return const [];
    final origin = day(rule.startDate!);
    final difference = day(start).difference(origin).inDays;
    var n = (difference ~/ 28) - 2;
    if (n < 0) n = 0;
    var base = origin.add(Duration(days: n * 28));
    final scanEnd = day(end).add(const Duration(days: 31));
    while (!base.isAfter(scanEnd)) {
      final actual = applyWorkingDayRule(base, rule.workingDayRule, holidays);
      final inWindow = !actual.isBefore(day(start)) && !actual.isAfter(day(end));
      final beforeEnd = rule.endDate == null || !actual.isAfter(day(rule.endDate!));
      if (inWindow && beforeEnd) {
        out.add(MoneyEvent(actual, rule.name, rule.amountCents, 'recurring'));
      }
      base = base.add(const Duration(days: 28));
    }
    return out;
  }

  throw ArgumentError('Unsupported frequency: ${rule.frequency}');
}

List<MoneyEvent> debtRepaymentEvents(List<Debt> debts, DateTime start, DateTime end) {
  final out = <MoneyEvent>[];
  for (final debt in debts.where((d) => d.active)) {
    var remaining = debt.originalBalanceCents;
    final payments = [...debt.repayments]..sort((a, b) => a.date.compareTo(b.date));
    for (final payment in payments) {
      if (remaining <= 0) break;
      final effective = payment.amountCents.clamp(0, remaining).toInt();
      if (!payment.date.isBefore(day(start)) && !payment.date.isAfter(day(end)) && effective > 0) {
        out.add(MoneyEvent(day(payment.date), debt.name, -effective, 'debt_repayment'));
      }
      remaining -= effective;
    }
  }
  return out;
}

List<MoneyEvent> generateEvents({
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  required Set<DateTime> holidays,
  required DateTime start,
  required DateTime end,
}) {
  final out = <MoneyEvent>[];
  for (final rule in recurring) {
    out.addAll(recurringOccurrences(rule, start, end, holidays));
  }
  for (final tx in oneOffs) {
    if (!tx.date.isBefore(day(start)) && !tx.date.isAfter(day(end))) {
      out.add(MoneyEvent(day(tx.date), tx.name, tx.amountCents, 'one_off'));
    }
  }
  out.addAll(debtRepaymentEvents(debts, start, end));
  out.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  });
  return out;
}

int? balanceAtEndOfDay({
  required DateTime target,
  required List<BalanceAnchor> anchors,
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  required Set<DateTime> holidays,
}) {
  final candidates = anchors.where((a) => !a.date.isAfter(day(target))).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  if (candidates.isEmpty) return null;

  final relevantAnchors = [...candidates];
  var balance = relevantAnchors.first.totalCents;
  var segmentStart = relevantAnchors.first.date.add(const Duration(days: 1));

  for (final anchor in relevantAnchors.skip(1)) {
    if (!segmentStart.isAfter(anchor.date)) {
      for (final e in generateEvents(
        recurring: recurring,
        oneOffs: oneOffs,
        debts: debts,
        holidays: holidays,
        start: segmentStart,
        end: anchor.date,
      )) {
        balance += e.amountCents;
      }
    }
    balance = anchor.totalCents;
    segmentStart = anchor.date.add(const Duration(days: 1));
  }

  if (!segmentStart.isAfter(day(target))) {
    for (final e in generateEvents(
      recurring: recurring,
      oneOffs: oneOffs,
      debts: debts,
      holidays: holidays,
      start: segmentStart,
      end: day(target),
    )) {
      balance += e.amountCents;
    }
  }
  return balance;
}

MonthProjection projectMonth({
  required int year,
  required int month,
  required int thresholdCents,
  required List<BalanceAnchor> anchors,
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  required Set<DateTime> holidays,
}) {
  final start = DateTime(year, month, 1);
  final end = lastDayOfMonth(year, month);
  final opening = balanceAtEndOfDay(
    target: start.subtract(const Duration(days: 1)),
    anchors: anchors,
    recurring: recurring,
    oneOffs: oneOffs,
    debts: debts,
    holidays: holidays,
  );
  final events = generateEvents(
    recurring: recurring,
    oneOffs: oneOffs,
    debts: debts,
    holidays: holidays,
    start: start,
    end: end,
  );
  final eventsByDay = <String, List<MoneyEvent>>{};
  for (final event in events) {
    eventsByDay.putIfAbsent(_key(event.date), () => []).add(event);
  }
  final anchorMap = <String, BalanceAnchor>{
    for (final a in anchors.where((a) => !a.date.isBefore(start) && !a.date.isAfter(end)))
      _keyForAnchor(a): a,
  };

  int? balance = opening;
  int? lowest;
  DateTime? lowestDate;
  final days = <DayProjection>[];
  for (var n = 1; n <= end.day; n++) {
    final date = DateTime(year, month, n);
    final dayEvents = [...?eventsByDay[_key(date)]];
    if (balance != null) {
      var current = balance;
      for (final event in dayEvents) {
        current = current! + event.amountCents;
      }
      balance = current;
    }
    final anchor = anchorMap[_key(date)];
    if (anchor != null) {
      if (balance != null) {
        final adjustment = anchor.totalCents - balance;
        if (adjustment != 0) {
          dayEvents.add(MoneyEvent(date, 'Balance reconciliation', adjustment, 'balance_anchor'));
        }
      }
      balance = anchor.totalCents;
    }
    if (balance != null && (lowest == null || balance < lowest)) {
      lowest = balance;
      lowestDate = date;
    }
    days.add(DayProjection(
      date: date,
      closingBalanceCents: balance,
      events: dayEvents,
      lowBalance: balance != null && balance < thresholdCents,
    ));
  }
  return MonthProjection(
    month: start,
    openingBalanceCents: opening,
    closingBalanceCents: balance,
    lowestBalanceCents: lowest,
    lowestBalanceDate: lowestDate,
    thresholdCents: thresholdCents,
    days: days,
  );
}

String _key(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _keyForAnchor(BalanceAnchor a) => _key(a.date);
