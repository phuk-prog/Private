import 'dart:convert';

import '../engine.dart';
import 'bill_list.dart';

/// What the phone's home screen widgets are given. They live outside the
/// app's PIN, so amounts are left out entirely unless [showAmounts] is on.
/// Upcoming payments cover a month, so the list stays right between visits.
String homeWidgetData({
  required SafeToSpend? safe,
  required List<BillItem> bills,
  required DateTime today,
  required bool showAmounts,
  required String Function(int cents) money,
  required String Function(DateTime date) dateText,
  required ({int colour, int ink}) Function(String category) colours,
}) {
  String iso(DateTime d) =>
      '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  final now = day(today);
  final coming = [
    for (final b in bills)
      if (!b.paid && !b.date.isBefore(now)) b,
  ]..sort((a, b) => a.date.compareTo(b.date));
  return jsonEncode({
    'day': iso(now),
    'hasBalance': safe != null,
    if (showAmounts && safe != null) ...{
      'safe': money(safe.cents),
      'safeNote': safe.lowestCents < 0
          ? 'Bills need ${money(-safe.lowestCents)} more'
          : safe.payday != null
          ? 'Until ${dateText(safe.payday!)}, after bills'
          : 'After every bill to ${dateText(safe.through)}',
    },
    'bills': [
      for (final b in coming.take(20))
        {
          'day': iso(b.date),
          'name': b.name,
          if (showAmounts)
            'amount': '${b.isIncome ? '+' : ''}${money(b.amountCents.abs())}',
          'colour': colours(b.category).colour,
          'ink': colours(b.category).ink,
        },
    ],
  });
}
