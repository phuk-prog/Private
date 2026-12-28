import '../engine.dart';
import '../models.dart';
import 'account_outlook.dart';

/// A bill the user has ticked off.
class BillTick {
  /// 'recurring' or 'one_off'. Debt payments are ticked by recording them.
  final String kind;
  final int sourceId;
  final DateTime dueDate;
  final DateTime paidOn;
  const BillTick({
    required this.kind,
    required this.sourceId,
    required this.dueDate,
    required this.paidOn,
  });

  bool get isEarly => day(paidOn).isBefore(day(dueDate));
}

String billKey(String kind, int id, DateTime due) =>
    '$kind|$id|${due.year}-${due.month}-${due.day}';

class BillItem {
  final String kind;
  final int sourceId;
  final DateTime date;
  final String name;

  /// Always negative: this is money going out.
  final int amountCents;
  final String category;
  final String iconKey;
  final bool paid;
  const BillItem({
    required this.kind,
    required this.sourceId,
    required this.date,
    required this.name,
    required this.amountCents,
    required this.category,
    required this.iconKey,
    required this.paid,
  });

  String get key => billKey(kind, sourceId, date);
}

/// Moves a bill that was paid early to the day it was paid. Without this, a
/// balance check made after paying would have the bill taken off again when it
/// falls due. Late ticks change nothing: the forecast already took the bill
/// off on its due date.
FinanceInputs applyEarlyPayments(FinanceInputs inputs, List<BillTick> ticks) {
  final early = [
    for (final t in ticks)
      if (t.isEarly) t,
  ];
  if (early.isEmpty) return inputs;
  final rules = {for (final r in inputs.recurring) r.id: r};
  final moved = {
    for (final t in early)
      if (t.kind == 'one_off') t.sourceId: t.paidOn,
  };
  return FinanceInputs(
    anchors: inputs.anchors,
    recurring: inputs.recurring,
    debts: inputs.debts,
    occurrences: inputs.occurrences,
    oneOffs: [
      for (final t in inputs.oneOffs)
        moved.containsKey(t.id) ? t.copyWith(date: day(moved[t.id]!)) : t,
      for (final t in early)
        if (t.kind == 'recurring' && rules[t.sourceId] != null)
          // Uses the same matching the app already applies to bank payments:
          // this stands in for the scheduled one.
          OneOffTransaction(
            date: day(t.paidOn),
            name: rules[t.sourceId]!.name,
            amountCents: rules[t.sourceId]!.amountCents,
            category: rules[t.sourceId]!.category,
            iconKey: rules[t.sourceId]!.iconKey,
            accountId: rules[t.sourceId]!.accountId,
            sourceType: 'bank',
            matchState: 'matched',
            matchedRecurringPaymentId: t.sourceId,
            matchedScheduledDate: day(t.dueDate),
          ),
    ],
  );
}

/// Bills between [from] and [to], oldest first, each marked paid or not.
List<BillItem> buildBills({
  required FinanceInputs inputs,
  required List<BillTick> ticks,
  required DateTime today,
  required DateTime from,
  required DateTime to,
  required Set<DateTime> holidays,
}) {
  final now = day(today);
  final ticked = {
    for (final t in ticks) billKey(t.kind, t.sourceId, t.dueDate),
  };
  final items = <BillItem>[];
  for (final e in generateEvents(
    recurring: inputs.recurring,
    oneOffs: inputs.oneOffs,
    debts: const [],
    paymentOccurrences: inputs.occurrences,
    holidays: holidays,
    start: from,
    end: to,
    debtAsOf: now,
  )) {
    final id = e.sourceId;
    if (e.amountCents >= 0 || id == null) continue;
    final kind = e.kind == 'one_off' ? 'one_off' : 'recurring';
    // A one-off dated in the past was entered because it already happened.
    if (kind == 'one_off' && (e.sourceType == 'bank' || e.date.isBefore(now))) {
      continue;
    }
    items.add(
      BillItem(
        kind: kind,
        sourceId: id,
        date: e.date,
        name: e.name,
        amountCents: e.amountCents,
        category: e.category,
        iconKey: e.iconKey,
        paid: ticked.contains(billKey(kind, id, e.date)),
      ),
    );
  }
  for (final debt in inputs.debts) {
    if (debt.id == null) continue;
    BillItem item(DateTime date, int cents, bool paid) => BillItem(
      kind: 'debt',
      sourceId: debt.id!,
      date: day(date),
      name: debt.name,
      amountCents: -cents,
      category: 'Debt',
      iconKey: 'debt',
      paid: paid,
    );
    final recorded = <DateTime>{};
    for (final p in debt.repayments) {
      if (!p.isRecorded || p.isExtra) continue;
      final date = day(p.date);
      recorded.add(date);
      if (!date.isBefore(day(from)) && !date.isAfter(day(to))) {
        items.add(item(date, p.amountCents, true));
      }
    }
    for (final p in plannedDebtPayments(debt, from)) {
      if (p.date.isAfter(day(to))) break;
      if (!recorded.contains(day(p.date))) {
        items.add(item(p.date, p.amountCents, false));
      }
    }
  }
  items.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  });
  return items;
}

/// Money that can be spent without missing a bill before the next payday.
class SafeToSpend {
  final int cents;
  final DateTime until;
  final bool untilPayday;
  const SafeToSpend(this.cents, this.until, {required this.untilPayday});
}

/// The lowest the balance gets before payday, less the amount the user likes to
/// keep back. Never negative. Null when there is no balance to work from.
SafeToSpend? safeToSpend(ForecastProjection forecast, {required int keepBack}) {
  final days = [
    for (final d in forecast.days)
      if (d.closingBalanceCents != null) d,
  ];
  if (days.isEmpty) return null;
  final today = days.first.date;
  // Small amounts, such as interest or a refund, are not a payday.
  var largest = 0;
  for (final e in forecast.upcoming) {
    if (e.kind != 'balance_anchor' &&
        e.date.isAfter(today) &&
        e.amountCents > largest) {
      largest = e.amountCents;
    }
  }
  DateTime? payday;
  if (largest > 0) {
    for (final e in forecast.upcoming) {
      if (e.kind != 'balance_anchor' &&
          e.date.isAfter(today) &&
          e.amountCents * 2 >= largest &&
          (payday == null || e.date.isBefore(payday))) {
        payday = day(e.date);
      }
    }
  }
  int? lowest;
  for (final d in days) {
    if (payday != null && !d.date.isBefore(payday)) break;
    final value = d.closingBalanceCents!;
    if (lowest == null || value < lowest) lowest = value;
  }
  final spare = (lowest ?? days.first.closingBalanceCents!) - keepBack;
  return SafeToSpend(
    spare < 0 ? 0 : spare,
    payday ?? days.last.date,
    untilPayday: payday != null,
  );
}

const _guesses = <String, (String, String)>{
  'rent|mortgage|council|housing|landlord': ('Housing', 'home'),
  'broadband|wifi|internet|bt|sky|virgin': ('Utilities', 'wifi'),
  'phone|mobile|o2|ee|vodafone|three|giffgaff|sim': ('Utilities', 'phone'),
  'electric|electricity|energy|gas|water|octopus|edf|ovo|eon': (
    'Utilities',
    'electricity',
  ),
  'food|groceries|grocery|shopping|tesco|asda|aldi|lidl|sainsburys|morrisons': (
    'Food',
    'groceries',
  ),
  'insurance': ('Insurance', 'insurance'),
  'car|fuel|petrol|diesel|bus|train|taxi|parking|mot': ('Transport', 'car'),
  'netflix|spotify|disney|prime|youtube|streaming|tv': (
    'Subscriptions',
    'streaming',
  ),
  'subscription|membership|gym': ('Subscriptions', 'subscription'),
  'savings|saving|isa': ('Savings', 'savings'),
  'loan|credit|klarna|finance|overdraft|debt': ('Debt', 'debt'),
  'dentist|doctor|prescription|optician|health': ('Health', 'health'),
  'school|nursery|college|university|childcare|tuition': (
    'Education',
    'education',
  ),
};

/// Suggests a category and icon from the payment's name.
(String, String) guessCategory(String name, {required bool moneyIn}) {
  if (moneyIn) return ('Income', 'salary');
  final words = name
      .toLowerCase()
      .replaceAll("'", '')
      .split(RegExp('[^a-z0-9]+'))
      .toSet();
  // Insurance and loans say more than what they are for, as in "car loan".
  for (final key in const ['insurance', 'loan']) {
    for (final entry in _guesses.entries) {
      if (entry.key.split('|').contains(key) && words.contains(key)) {
        return entry.value;
      }
    }
  }
  for (final entry in _guesses.entries) {
    if (entry.key.split('|').any(words.contains)) return entry.value;
  }
  return ('Other', 'repeat');
}

/// The icon that goes with a category chosen by hand.
String iconForCategory(String category) => switch (category) {
  'Income' => 'salary',
  'Housing' => 'home',
  'Utilities' => 'electricity',
  'Food' => 'groceries',
  'Transport' => 'car',
  'Insurance' => 'insurance',
  'Subscriptions' => 'subscription',
  'Savings' => 'savings',
  'Debt' => 'debt',
  'Health' => 'health',
  'Education' => 'education',
  _ => 'repeat',
};
