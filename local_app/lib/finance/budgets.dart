import '../engine.dart';
import '../models.dart';

/// How much of one category's monthly limit has gone.
class BudgetStatus {
  final String category;
  final int limitCents;
  final int spentCents;
  const BudgetStatus({
    required this.category,
    required this.limitCents,
    required this.spentCents,
  });

  int get leftCents => limitCents - spentCents;
  bool get isOver => spentCents > limitCents;

  /// Four fifths gone, but not over.
  bool get isNearlyGone => !isOver && spentCents * 5 >= limitCents * 4;
}

/// What has been spent this month against each limit. Only one-off spending
/// counts: recurring bills are already taken off what is safe to spend.
List<BudgetStatus> budgetStatuses({
  required Map<String, int> limits,
  required Iterable<OneOffTransaction> oneOffs,
  required DateTime today,
  required String Function(String category) categoryOf,
}) {
  final now = day(today);
  final spent = <String, int>{};
  for (final t in oneOffs) {
    final date = day(t.date);
    if (t.amountCents >= 0 ||
        t.matchedRecurringPaymentId != null ||
        date.year != now.year ||
        date.month != now.month ||
        date.isAfter(now)) {
      continue;
    }
    final name = categoryOf(t.category);
    spent[name] = (spent[name] ?? 0) + t.amountCents.abs();
  }
  return [
    for (final e in limits.entries)
      BudgetStatus(
        category: e.key,
        limitCents: e.value,
        spentCents: spent[e.key] ?? 0,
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
