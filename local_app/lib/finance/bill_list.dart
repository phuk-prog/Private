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

/// One payment in the money in and out list.
class BillItem {
  final String kind;
  final int sourceId;

  /// The day it goes, or went.
  final DateTime date;

  /// The usual date. Differs from [date] when this one payment was moved or
  /// paid early.
  final DateTime dueDate;
  final String name;

  /// Negative for money going out.
  final int amountCents;
  final String category;
  final String iconKey;
  final int? accountId;

  /// Ticked off by the user, or a recorded debt payment.
  final bool paid;

  /// Its day has come, so it counts as gone without anyone ticking it.
  final bool automatic;

  /// Waits for the user to tick it off.
  final bool manual;

  /// Kept from before its rule was changed.
  final bool history;
  const BillItem({
    required this.kind,
    required this.sourceId,
    required this.date,
    DateTime? dueDate,
    required this.name,
    required this.amountCents,
    required this.category,
    required this.iconKey,
    this.accountId,
    required this.paid,
    this.automatic = false,
    this.manual = false,
    this.history = false,
  }) : dueDate = dueDate ?? date;

  bool get done => paid || automatic;

  String get key => billKey(kind, sourceId, dueDate);
  bool get isIncome => amountCents > 0;
  bool get isMoved => !sameDay(date, dueDate);

  /// Where it sits in a list. Something ticked off early stays put.
  DateTime get listDate => paid && date.isBefore(dueDate) ? dueDate : date;
}

/// Whether the payment due on [due] waits for the user to tick it off.
bool isManualPayment(
  Map<String, DateTime> manual,
  String kind,
  int id,
  DateTime due,
) {
  final since = manual['$kind|$id'];
  return since != null && !day(due).isBefore(day(since));
}

/// How far back a payment that was never ticked off is still expected.
const manualReachDays = 90;

/// Puts payments on the day the money really goes.
///
/// A one-off counts on the day it was ticked off. Without this, a balance check
/// made after paying early would have it taken off again when it falls due.
/// Recurring payments already carry this in their moved dates.
///
/// A manual payment that is due but not ticked off has not gone yet, so it is
/// expected tomorrow instead of being treated as paid.
FinanceInputs applyTicks(
  FinanceInputs inputs, {
  required List<BillTick> ticks,
  required Map<String, DateTime> manual,
  required DateTime today,
  required Set<DateTime> holidays,
}) {
  final now = day(today);
  final next = addCalendarDays(now, 1);
  final reach = addCalendarDays(now, -manualReachDays);
  final ticked = {
    for (final t in ticks) billKey(t.kind, t.sourceId, t.dueDate),
  };
  bool waiting(String kind, int id, DateTime due) =>
      isManualPayment(manual, kind, id, due) &&
      !ticked.contains(billKey(kind, id, due));
  final paidOn = {
    for (final t in ticks)
      if (t.kind == 'one_off' &&
          (t.isEarly || isManualPayment(manual, t.kind, t.sourceId, t.dueDate)))
        t.sourceId: day(t.paidOn),
  };

  OneOffTransaction oneOff(OneOffTransaction t) {
    final id = t.id;
    if (id == null) return t;
    if (paidOn[id] != null) return t.copyWith(date: paidOn[id]);
    return !t.date.isAfter(now) && waiting('one_off', id, t.date)
        ? t.copyWith(date: next)
        : t;
  }

  RecurringPayment rule(RecurringPayment r) {
    if (r.id == null || manual['recurring|${r.id}'] == null) return r;
    final late = {
      for (final e in recurringOccurrences(r, reach, now, holidays))
        if (waiting('recurring', r.id!, e.scheduledDate ?? e.date))
          e.scheduledDate ?? e.date: next,
    };
    return late.isEmpty
        ? r
        : r.copyWith(movedDates: {...r.movedDates, ...late});
  }

  Debt debt(Debt d) {
    if (d.id == null || manual['debt|${d.id}'] == null) return d;
    final late = {
      for (final p in _unrecorded(d, reach, now))
        if (isManualPayment(manual, 'debt', d.id!, p.scheduledDate ?? p.date))
          p.scheduledDate ?? p.date: next,
    };
    return late.isEmpty ? d : d.withMovedDates({...d.movedDates, ...late});
  }

  return FinanceInputs(
    anchors: inputs.anchors,
    recurring: [for (final r in inputs.recurring) rule(r)],
    debts: [for (final d in inputs.debts) debt(d)],
    occurrences: inputs.occurrences,
    oneOffs: [for (final t in inputs.oneOffs) oneOff(t)],
  );
}

/// Debt payments that fell due between two dates and were not recorded.
List<DebtPaymentProjection> _unrecorded(Debt d, DateTime from, DateTime to) => [
  for (final p in plannedDebtPayments(
    d,
    from,
  ).takeWhile((p) => !p.date.isAfter(to)))
    if (!d.repayments.any(
      (r) => r.isRecorded && !r.isExtra && sameDay(r.date, p.date),
    ))
      p,
];

/// Payments between [from] and [to], oldest first, each marked paid or not.
/// Money coming in is left out unless [income] is set.
List<BillItem> buildBills({
  required FinanceInputs inputs,
  required List<BillTick> ticks,
  required DateTime today,
  required DateTime from,
  required DateTime to,
  required Set<DateTime> holidays,
  bool income = false,
  Map<String, DateTime> manual = const {},
}) {
  final now = day(today);
  final ticked = {
    for (final t in ticks) billKey(t.kind, t.sourceId, t.dueDate),
  };
  final ruleAccounts = {for (final r in inputs.recurring) r.id: r.accountId};
  final oneOffAccounts = {for (final t in inputs.oneOffs) t.id: t.accountId};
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
    if (id == null || e.amountCents == 0) continue;
    if (e.amountCents > 0 && !income) continue;
    final kind = e.kind == 'one_off' ? 'one_off' : 'recurring';
    final due = e.scheduledDate ?? e.date;
    final paid = ticked.contains(billKey(kind, id, due));
    // Saved history has already been counted as gone.
    final history = e.kind == 'actual_recurring';
    final byHand = !history && isManualPayment(manual, kind, id, due);
    items.add(
      BillItem(
        kind: kind,
        sourceId: id,
        date: e.date,
        dueDate: due,
        name: e.name,
        amountCents: e.amountCents,
        category: e.category,
        iconKey: e.iconKey,
        accountId: kind == 'one_off' ? oneOffAccounts[id] : ruleAccounts[id],
        paid: paid,
        automatic: !paid && !byHand && !e.date.isAfter(now),
        manual: byHand,
        history: history,
      ),
    );
  }
  for (final debt in inputs.debts) {
    if (debt.id == null) continue;
    BillItem item(DateTime date, DateTime? due, int cents, bool paid) =>
        BillItem(
          kind: 'debt',
          sourceId: debt.id!,
          date: day(date),
          dueDate: due,
          name: debt.name,
          amountCents: -cents,
          category: 'Debt',
          iconKey: 'debt',
          accountId: debt.paymentAccountId,
          paid: paid,
          manual: isManualPayment(manual, 'debt', debt.id!, due ?? date),
        );
    final usual = {for (final m in debt.movedDates.entries) m.value: m.key};
    for (final p in debt.repayments) {
      if (!p.isRecorded || p.isExtra) continue;
      final date = day(p.date);
      if (!date.isBefore(day(from)) && !date.isAfter(day(to))) {
        items.add(item(date, usual[date], p.amountCents, true));
      }
    }
    for (final p in [
      if (day(from).isBefore(now))
        ..._unrecorded(debt, from, addCalendarDays(now, -1)),
      ..._unrecorded(debt, now, to),
    ]) {
      if (!p.date.isBefore(day(from))) {
        items.add(item(p.date, p.scheduledDate, p.amountCents, false));
      }
    }
  }
  items.sort((a, b) {
    final byDate = a.listDate.compareTo(b.listDate);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  });
  return items;
}

/// Money that can be spent without missing a bill, before or after payday.
class SafeToSpend {
  /// Never negative.
  final int cents;

  /// The next day a main amount of money comes in, if there is one.
  final DateTime? payday;
  final DateTime through;

  /// What the lowest point leaves spare, on its own, before payday and from
  /// payday onwards. Negative when the bills need more than there is.
  final int beforeCents;
  final int? afterCents;

  /// The lowest the balance gets, and when.
  final int lowestCents;
  final DateTime lowestDate;
  final int savingsCents;
  const SafeToSpend({
    required this.cents,
    required this.payday,
    required this.through,
    required this.beforeCents,
    required this.afterCents,
    required this.lowestCents,
    required this.lowestDate,
    required this.savingsCents,
  });

  /// Money that is there before payday but is needed for bills after it.
  int get heldForLater => beforeCents <= cents ? 0 : beforeCents - cents;
}

/// Looks at every bill in the forecast, not only those before payday: money
/// spent now is not there for a later bill either. [savings] is what the
/// savings accounts will hold, which is not counted as spending money.
/// Null when there is no balance to work from.
SafeToSpend? safeToSpend(
  ForecastProjection forecast, {
  required int keepBack,
  ForecastProjection? savings,
}) {
  final saved = <DateTime, int>{
    for (final d in savings?.days ?? const <DayProjection>[])
      if (d.closingBalanceCents != null) d.date: d.closingBalanceCents!,
  };
  final days = [
    for (final d in forecast.days)
      if (d.closingBalanceCents != null)
        (date: d.date, cents: d.closingBalanceCents! - (saved[d.date] ?? 0)),
  ];
  if (days.isEmpty) return null;
  final today = days.first.date;
  final incoming = [
    for (final e in forecast.upcoming)
      if (e.kind != 'balance_anchor' &&
          e.amountCents > 0 &&
          e.date.isAfter(today))
        e,
  ];
  // The main money of the next few weeks. Small amounts such as interest are
  // not a payday, and a large one-off months away does not hide the wages.
  final soon = [
    for (final e in incoming)
      if (!e.date.isAfter(addCalendarDays(today, 35))) e,
  ];
  final pool = soon.isEmpty ? incoming : soon;
  var largest = 0;
  for (final e in pool) {
    if (e.amountCents > largest) largest = e.amountCents;
  }
  DateTime? payday;
  for (final e in pool) {
    if (e.amountCents * 2 >= largest &&
        (payday == null || e.date.isBefore(payday))) {
      payday = day(e.date);
    }
  }
  var lowest = days.first;
  int? before, after;
  for (final d in days) {
    if (d.cents < lowest.cents) lowest = d;
    if (payday == null || d.date.isBefore(payday)) {
      if (before == null || d.cents < before) before = d.cents;
    } else if (after == null || d.cents < after) {
      after = d.cents;
    }
  }
  final spare = lowest.cents - keepBack;
  return SafeToSpend(
    cents: spare < 0 ? 0 : spare,
    payday: payday,
    through: days.last.date,
    beforeCents: before! - keepBack,
    afterCents: after == null ? null : after - keepBack,
    lowestCents: lowest.cents,
    lowestDate: lowest.date,
    savingsCents: saved[today] ?? 0,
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
