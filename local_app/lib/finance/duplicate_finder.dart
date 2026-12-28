import '../engine.dart';
import '../models.dart';

/// One saved thing that may repeat another.
class DuplicateEntry {
  /// 'recurring', 'debt' or 'one_off'.
  final String kind;
  final int id;
  final String name;
  final int amountCents;
  final DateTime? date;
  const DuplicateEntry({
    required this.kind,
    required this.id,
    required this.name,
    required this.amountCents,
    this.date,
  });

  String get key => '$kind:$id';
}

class DuplicatePair {
  final DuplicateEntry first;
  final DuplicateEntry second;
  const DuplicatePair(this.first, this.second);

  /// The same whichever way round the two are found.
  String get key {
    final keys = [first.key, second.key]..sort();
    return keys.join('|');
  }

  bool involves(String kind, int id) =>
      (first.kind == kind && first.id == id) ||
      (second.kind == kind && second.id == id);

  DuplicateEntry other(String kind, int id) =>
      first.kind == kind && first.id == id ? second : first;
}

/// Id for something that has not been saved yet.
const int unsavedEntryId = -1;

const _fillerWords = {
  'payment',
  'payments',
  'bill',
  'bills',
  'monthly',
  'weekly',
  'the',
  'my',
  'for',
  'to',
};

Set<String> _words(String name) {
  final all = name
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9\u00c0-\uffff]+'))
      .where((w) => w.isNotEmpty)
      .toSet();
  final useful = all.difference(_fillerWords);
  return useful.isEmpty ? all : useful;
}

/// True when the names mean the same thing, such as "Car loan" and
/// "car loan payment", or one simply adds detail to the other.
bool similarNames(String a, String b) {
  final first = _words(a), second = _words(b);
  if (first.isEmpty || second.isEmpty) return false;
  return first.containsAll(second) || second.containsAll(first);
}

bool _sameWords(String a, String b) {
  final first = _words(a), second = _words(b);
  return first.isNotEmpty &&
      first.length == second.length &&
      first.containsAll(second);
}

bool _differentAccounts(int? a, int? b) => a != null && b != null && a != b;

bool _overlap(RecurringPayment a, RecurringPayment b) {
  bool endsBefore(RecurringPayment x, RecurringPayment y) =>
      x.endDate != null &&
      y.startDate != null &&
      day(x.endDate!).isBefore(day(y.startDate!));
  return !endsBefore(a, b) && !endsBefore(b, a);
}

/// Finds entries that would count the same money twice.
List<DuplicatePair> findDuplicates({
  required List<RecurringPayment> recurring,
  required List<Debt> debts,
  required List<OneOffTransaction> oneOffs,
  required DateTime today,
  Set<String> dismissed = const {},
}) {
  final now = day(today);
  final rules = [
    for (final r in recurring)
      if (r.id != null &&
          r.active &&
          (r.endDate == null || !day(r.endDate!).isBefore(now)))
        r,
  ];
  final openDebts = [
    for (final d in debts)
      if (d.id != null && d.active && debtOutstandingAt(d, now) > 0) d,
  ];
  // Older one-offs are already behind the latest balance check.
  final recent = [
    for (final t in oneOffs)
      if (t.id != null &&
          !t.isBankTransaction &&
          !t.date.isBefore(addCalendarDays(now, -60)))
        t,
  ];

  DuplicateEntry rule(RecurringPayment r) => DuplicateEntry(
    kind: 'recurring',
    id: r.id!,
    name: r.name,
    amountCents: r.amountCents,
  );
  DuplicateEntry debt(Debt d) => DuplicateEntry(
    kind: 'debt',
    id: d.id!,
    name: d.name,
    amountCents: -d.defaultPaymentCents,
  );
  DuplicateEntry single(OneOffTransaction t) => DuplicateEntry(
    kind: 'one_off',
    id: t.id!,
    name: t.name,
    amountCents: t.amountCents,
    date: t.date,
  );

  final pairs = <DuplicatePair>[];
  for (var i = 0; i < rules.length; i++) {
    for (var j = i + 1; j < rules.length; j++) {
      final a = rules[i], b = rules[j];
      if (a.direction != b.direction ||
          _differentAccounts(a.accountId, b.accountId) ||
          !_overlap(a, b)) {
        continue;
      }
      if (_sameWords(a.name, b.name) ||
          (a.amountCents == b.amountCents && similarNames(a.name, b.name))) {
        pairs.add(DuplicatePair(rule(a), rule(b)));
      }
    }
    for (final d in openDebts) {
      final r = rules[i];
      if (r.amountCents >= 0 ||
          _differentAccounts(r.accountId, d.paymentAccountId)) {
        continue;
      }
      if (similarNames(r.name, d.name) ||
          (r.category == 'Debt' && -r.amountCents == d.defaultPaymentCents)) {
        pairs.add(DuplicatePair(rule(r), debt(d)));
      }
    }
    for (final t in recent) {
      final r = rules[i];
      if (r.amountCents != t.amountCents ||
          _differentAccounts(r.accountId, t.accountId) ||
          !similarNames(r.name, t.name)) {
        continue;
      }
      final near = recurringOccurrences(
        r.copyWith(clearFrozenThrough: true),
        addCalendarDays(day(t.date), -3),
        addCalendarDays(day(t.date), 3),
        const {},
      );
      if (near.isNotEmpty) pairs.add(DuplicatePair(rule(r), single(t)));
    }
  }
  for (var i = 0; i < openDebts.length; i++) {
    for (var j = i + 1; j < openDebts.length; j++) {
      if (_sameWords(openDebts[i].name, openDebts[j].name)) {
        pairs.add(DuplicatePair(debt(openDebts[i]), debt(openDebts[j])));
      }
    }
  }
  for (var i = 0; i < recent.length; i++) {
    for (var j = i + 1; j < recent.length; j++) {
      final a = recent[i], b = recent[j];
      if (sameDay(a.date, b.date) &&
          a.amountCents == b.amountCents &&
          !_differentAccounts(a.accountId, b.accountId) &&
          _sameWords(a.name, b.name)) {
        pairs.add(DuplicatePair(single(a), single(b)));
      }
    }
  }
  return [
    for (final pair in pairs)
      if (!dismissed.contains(pair.key)) pair,
  ];
}
