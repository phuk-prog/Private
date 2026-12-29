import 'dart:convert';

import '../engine.dart';
import '../models.dart';

/// Everything in and out over a period, split the same way on every page.
class MoneyTotals {
  final int incomeCents;
  final int billsCents;
  final int debtsCents;
  final int everydayCents;
  const MoneyTotals({
    this.incomeCents = 0,
    this.billsCents = 0,
    this.debtsCents = 0,
    this.everydayCents = 0,
  });

  int get outCents => billsCents + debtsCents + everydayCents;
}

bool _isRegular(MoneyEvent e) =>
    e.kind == 'recurring' || e.kind == 'actual_recurring';

/// Adds up the events that [where] keeps. Outgoings are counted as positive.
MoneyTotals moneyTotals(
  Iterable<MoneyEvent> events, {
  bool Function(MoneyEvent e)? where,
}) {
  var income = 0, bills = 0, debts = 0, everyday = 0;
  for (final e in events) {
    if (e.kind == 'balance_anchor' || (where != null && !where(e))) continue;
    if (e.amountCents > 0) {
      income += e.amountCents;
    } else if (_isRegular(e)) {
      bills -= e.amountCents;
    } else if (e.kind.startsWith('debt_')) {
      debts -= e.amountCents;
    } else {
      everyday -= e.amountCents;
    }
  }
  return MoneyTotals(
    incomeCents: income,
    billsCents: bills,
    debtsCents: debts,
    everydayCents: everyday,
  );
}

/// Something the user has bought or been paid for before.
class RecentEntry {
  final String name;
  final String category;
  final String iconKey;
  const RecentEntry(this.name, this.category, this.iconKey);
}

/// The names used most in the last four months, newest first when equal.
List<RecentEntry> recentEntries(
  Iterable<OneOffTransaction> oneOffs, {
  required String direction,
  required DateTime today,
  int limit = 6,
}) {
  final from = addCalendarDays(day(today), -120);
  final found = <String, ({int times, OneOffTransaction last})>{};
  for (final t in oneOffs) {
    if (t.sourceType != 'manual' ||
        t.direction != direction ||
        t.date.isBefore(from) ||
        t.date.isAfter(day(today))) {
      continue;
    }
    final key = t.name.trim().toLowerCase();
    final before = found[key];
    found[key] = (
      times: (before?.times ?? 0) + 1,
      last: before == null || !t.date.isBefore(before.last.date)
          ? t
          : before.last,
    );
  }
  final ordered = found.values.toList()
    ..sort((a, b) {
      final byTimes = b.times.compareTo(a.times);
      return byTimes != 0 ? byTimes : b.last.date.compareTo(a.last.date);
    });
  return [
    for (final e in ordered.take(limit))
      RecentEntry(e.last.name, e.last.category, e.last.iconKey),
  ];
}

/// Something to save up for.
class SavingsGoal {
  final int? id;
  final String name;
  final int targetCents;
  final DateTime? by;

  /// The account the savings are in. Without one, [savedCents] is typed in.
  final int? accountId;
  final int savedCents;
  const SavingsGoal({
    this.id,
    required this.name,
    required this.targetCents,
    this.by,
    this.accountId,
    this.savedCents = 0,
  });

  String encode() => jsonEncode({
    'name': name,
    'target': targetCents,
    'by': by?.toIso8601String().substring(0, 10),
    'account': accountId,
    'saved': savedCents,
  });

  /// Null when it cannot be read.
  static SavingsGoal? decode(int id, String text) {
    try {
      final map = jsonDecode(text);
      if (map is! Map) return null;
      final name = map['name'], target = map['target'], saved = map['saved'];
      final by = map['by'], account = map['account'];
      if (name is! String || target is! int || target <= 0) return null;
      return SavingsGoal(
        id: id,
        name: name,
        targetCents: target,
        by: by is String ? DateTime.tryParse(by) : null,
        accountId: account is int ? account : null,
        savedCents: saved is int ? saved : 0,
      );
    } on FormatException {
      return null;
    }
  }

  /// What to put away each month to get there in time, in whole pounds. Null
  /// without a date, or when the date has passed or the goal is met.
  int? monthlyCents(int saved, DateTime today) {
    final date = by;
    final left = targetCents - saved;
    if (date == null || left <= 0 || !date.isAfter(day(today))) return null;
    var months = (date.year - today.year) * 12 + date.month - today.month;
    if (date.day < today.day) months--;
    if (months < 1) months = 1;
    return (left / months / 100).ceil() * 100;
  }
}
