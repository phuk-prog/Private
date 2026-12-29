import '../engine.dart';
import '../models.dart';

/// How much of one category's limit has gone.
class BudgetStatus {
  final String category;
  final int limitCents;
  final int spentCents;

  /// Spending already entered for later in the period.
  final int plannedCents;
  const BudgetStatus({
    required this.category,
    required this.limitCents,
    required this.spentCents,
    this.plannedCents = 0,
  });

  int get leftCents => limitCents - spentCents;
  bool get isOver => spentCents > limitCents;

  /// Four fifths gone, but not over.
  bool get isNearlyGone => !isOver && spentCents * 5 >= limitCents * 4;

  /// What to hold back. Planned spending is already in the forecast.
  int get heldCents {
    final held = leftCents - plannedCents;
    return held < 0 ? 0 : held;
  }
}

/// Both days are included.
typedef BudgetPeriod = ({DateTime start, DateTime end});

BudgetPeriod monthPeriod(DateTime today) => (
  start: DateTime(today.year, today.month, 1),
  end: lastDayOfMonth(today.year, today.month),
);

/// From the last payday up to the day before the next one. [paydays] are the
/// days the main income arrives. Null when either end is not known.
BudgetPeriod? paydayPeriod(Iterable<DateTime> paydays, DateTime today) {
  final now = day(today);
  DateTime? last, next;
  for (final date in paydays.map(day)) {
    if (date.isAfter(now)) {
      if (next == null || date.isBefore(next)) next = date;
    } else if (last == null || date.isAfter(last)) {
      last = date;
    }
  }
  return last == null || next == null
      ? null
      : (start: last, end: addCalendarDays(next, -1));
}

/// Whether a one-off counts towards budgets. Recurring bills are already taken
/// off what is safe to spend.
bool countsInBudget(OneOffTransaction t) =>
    t.amountCents < 0 && t.matchedRecurringPaymentId == null;

/// What has been spent in the period against each limit.
List<BudgetStatus> budgetStatuses({
  required Map<String, int> limits,
  required Iterable<OneOffTransaction> oneOffs,
  required BudgetPeriod period,
  required DateTime today,
  required String Function(String category) categoryOf,
}) {
  final spent = <String, int>{}, planned = <String, int>{};
  for (final t in oneOffs) {
    final date = day(t.date);
    if (!countsInBudget(t) ||
        date.isBefore(period.start) ||
        date.isAfter(period.end)) {
      continue;
    }
    final to = date.isAfter(day(today)) ? planned : spent;
    final name = categoryOf(t.category);
    to[name] = (to[name] ?? 0) + t.amountCents.abs();
  }
  return [
    for (final e in limits.entries)
      BudgetStatus(
        category: e.key,
        limitCents: e.value,
        spentCents: spent[e.key] ?? 0,
        plannedCents: planned[e.key] ?? 0,
      ),
  ];
}

/// Reads an interest rate such as "19.9%" as hundredths of a percent. Empty
/// means none. Null when it is not a rate.
int? parseApr(String text) {
  final clean = text.replaceAll('%', '').replaceAll(',', '.').trim();
  if (clean.isEmpty) return 0;
  if (!RegExp(r'^\d{1,4}(\.\d{1,2})?$').hasMatch(clean)) return null;
  final rate = (double.parse(clean) * 100).round();
  return rate > 200000 ? null : rate;
}

String aprText(int basisPoints) {
  final text = (basisPoints / 100).toStringAsFixed(2);
  return '${text.replaceFirst(RegExp(r'\.?0+$'), '')}%';
}
