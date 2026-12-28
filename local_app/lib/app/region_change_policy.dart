import '../engine.dart';
import '../models.dart';

Map<int, List<PaymentOccurrence>> buildRegionHistoryFreeze({
  required List<RecurringPayment> recurring,
  required String oldRegion,
  required Set<DateTime> customHolidays,
  required DateTime through,
}) {
  final cutoff = day(through);
  final result = <int, List<PaymentOccurrence>>{};

  for (final rule in recurring) {
    final id = rule.id;
    if (id == null) continue;
    final start = rule.frozenThrough == null
        ? day(rule.startDate ?? DateTime(2000, 1, 1))
        : addCalendarDays(day(rule.frozenThrough!), 1);
    if (start.isAfter(cutoff)) {
      result[id] = const <PaymentOccurrence>[];
      continue;
    }
    // Working-day adjustment can move an occurrence across a month
    // boundary. Generate one month either side of the freeze interval, then
    // keep only occurrences that actually happened by the cutoff. The rule's
    // nominal start/end dates are still enforced by recurringOccurrences.
    final generationStart = DateTime(start.year, start.month - 1, 1);
    final generationEnd = DateTime(cutoff.year, cutoff.month + 2, 0);
    final holidays = holidaysForRange(
      generationStart,
      generationEnd,
      oldRegion,
      customHolidays,
    );
    final generated = recurringOccurrences(
      rule,
      generationStart,
      generationEnd,
      holidays,
    ).where((event) => !event.date.isAfter(cutoff));
    result[id] = [
      for (final event in generated)
        PaymentOccurrence(
          recurringPaymentId: id,
          date: event.date,
          name: event.name,
          amountCents: event.amountCents,
          direction: rule.direction,
          category: rule.category,
          iconKey: rule.iconKey,
          accountId: rule.accountId,
        ),
    ];
  }

  return result;
}
