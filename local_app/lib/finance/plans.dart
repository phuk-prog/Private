import 'dart:convert';

import '../engine.dart';
import '../models.dart';
import 'account_outlook.dart';
import 'spending.dart';

/// How often a payment that is added to a plan goes, when it is not repeated.
const planOnce = 'once';

/// A date in a plan: a day, or the day the plan starts. The second kind moves
/// when the plan does.
class PlanDate {
  final DateTime? date;
  const PlanDate.start() : date = null;
  const PlanDate.on(DateTime this.date);

  bool get isStart => date == null;
  DateTime resolve(DateTime start) => day(date ?? start);

  String encode() => date == null ? 'start' : _dateOnly(date!);

  static PlanDate? decode(Object? value) {
    if (value == 'start') return const PlanDate.start();
    final date = value is String ? DateTime.tryParse(value) : null;
    return date == null ? null : PlanDate.on(day(date));
  }

  @override
  bool operator ==(Object other) => other is PlanDate && other.date == date;
  @override
  int get hashCode => date.hashCode;
}

String _dateOnly(DateTime d) => d.toIso8601String().substring(0, 10);

/// What a plan does to a payment the user already has.
class PlanChange {
  final PlanDate? starts;
  final PlanDate? stops;

  /// Always positive. Null keeps the usual amount.
  final int? cents;
  final PlanDate centsFrom;
  const PlanChange({
    this.starts,
    this.stops,
    this.cents,
    this.centsFrom = const PlanDate.start(),
  });

  bool get isNothing => starts == null && stops == null && cents == null;

  /// The same change with another end, or none.
  PlanChange withStop(PlanDate? stop) => PlanChange(
    starts: starts,
    stops: stop,
    cents: cents,
    centsFrom: centsFrom,
  );
}

/// A payment that only exists in a plan.
class PlanPayment {
  final String name;
  final int amountCents;
  final String category;
  final String iconKey;
  final String frequency;

  /// The day of the month a monthly payment goes, whatever day the plan starts.
  /// Null uses the day it starts on.
  final int? dueDay;
  final PlanDate from;
  final DateTime? until;
  const PlanPayment({
    required this.name,
    required this.amountCents,
    this.category = 'Other',
    this.iconKey = 'repeat',
    this.frequency = 'monthly',
    this.dueDay,
    this.from = const PlanDate.start(),
    this.until,
  });

  String get direction => amountCents >= 0 ? 'in' : 'out';
}

/// Marks the payments that only a plan has. Real ones never have negative ids.
int plannedPaymentId(int index) => -index - 1;
int? plannedPaymentIndex(int? id) => id == null || id >= 0 ? null : -id - 1;

String planRecurringKey(int id) => 'recurring:$id';
String planDebtKey(int id) => 'debt:$id';
String planOneOffKey(int id) => 'oneoff:$id';

/// The balance a plan starts from instead of the user's own.
class PlanOpening {
  final int cents;

  /// Counting starts this many days before the plan, so it can include the
  /// payday before the first bills. It moves with the plan.
  final int daysBefore;
  const PlanOpening({this.cents = 0, this.daysBefore = 0});
}

/// A future to try out. It is only ever applied to a copy of the user's data.
class MoneyPlan {
  final int? id;
  final String name;
  final DateTime start;

  /// Null carries on from the user's own balance.
  final PlanOpening? opening;
  final Map<String, PlanChange> changes;
  final List<PlanPayment> added;
  const MoneyPlan({
    this.id,
    required this.name,
    required this.start,
    this.opening,
    this.changes = const {},
    this.added = const [],
  });

  /// The first day the balance is worked out for.
  DateTime countsFrom(DateTime today) {
    final own = opening;
    return own == null
        ? day(today)
        : _later(addCalendarDays(day(start), -own.daysBefore), day(today));
  }

  /// The first day a new monthly payment can go. Days counted before the plan
  /// starts are included, so a payday in them is not missed.
  DateTime firstDayOf(PlanPayment p) => day(
    p.from.date ??
        (p.frequency == 'monthly' && p.dueDay != null
            ? addCalendarDays(start, -(opening?.daysBefore ?? 0))
            : start),
  );

  MoneyPlan copyWith({
    String? name,
    DateTime? start,
    Map<String, PlanChange>? changes,
    List<PlanPayment>? added,
  }) => MoneyPlan(
    id: id,
    name: name ?? this.name,
    start: start ?? this.start,
    opening: opening,
    changes: changes ?? this.changes,
    added: added ?? this.added,
  );

  MoneyPlan withChange(String key, PlanChange change) => copyWith(
    changes: {
      for (final e in changes.entries)
        if (e.key != key) e.key: e.value,
      if (!change.isNothing) key: change,
    },
  );

  String encode() => jsonEncode({
    'name': name,
    'start': _dateOnly(start),
    if (opening case final own?) ...{
      'opening': own.cents,
      'before': own.daysBefore,
    },
    'changes': {
      for (final e in changes.entries)
        e.key: {
          'starts': ?e.value.starts?.encode(),
          'stops': ?e.value.stops?.encode(),
          if (e.value.cents != null) ...{
            'cents': e.value.cents,
            'from': e.value.centsFrom.encode(),
          },
        },
    },
    'added': [
      for (final p in added)
        {
          'name': p.name,
          'cents': p.amountCents,
          'category': p.category,
          'icon': p.iconKey,
          'every': p.frequency,
          'day': ?p.dueDay,
          'from': p.from.encode(),
          if (p.until != null) 'until': _dateOnly(p.until!),
        },
    ],
  });

  /// Null when it cannot be read. Parts that cannot be read are left out.
  static MoneyPlan? decode(int id, String text) {
    try {
      final map = jsonDecode(text);
      if (map is! Map) return null;
      final name = map['name'];
      final start = PlanDate.decode(map['start'])?.date;
      if (name is! String || start == null) return null;
      final changes = map['changes'], added = map['added'];
      return MoneyPlan(
        id: id,
        name: name,
        start: start,
        opening: switch ((map['opening'], map['before'])) {
          (final int cents, final int before) when before >= 0 => PlanOpening(
            cents: cents,
            daysBefore: before,
          ),
          _ => null,
        },
        changes: {
          if (changes is Map)
            for (final e in changes.entries)
              if (e.value case final Map c)
                e.key.toString(): PlanChange(
                  starts: PlanDate.decode(c['starts']),
                  stops: PlanDate.decode(c['stops']),
                  cents: switch (c['cents']) {
                    final int v when v > 0 => v,
                    _ => null,
                  },
                  centsFrom:
                      PlanDate.decode(c['from']) ?? const PlanDate.start(),
                ),
        },
        added: [
          if (added is List)
            for (final p in added)
              if (p is Map)
                if ((p['name'], p['cents'], p['every'])
                    case (
                      final String name,
                      final int cents,
                      final String every,
                    )
                    when cents != 0 && _planFrequencies.contains(every))
                  PlanPayment(
                    name: name,
                    amountCents: cents,
                    category: p['category']?.toString() ?? 'Other',
                    iconKey: p['icon']?.toString() ?? 'repeat',
                    frequency: every,
                    dueDay: switch (p['day']) {
                      final int d when d >= 1 && d <= 31 => d,
                      _ => null,
                    },
                    from: PlanDate.decode(p['from']) ?? const PlanDate.start(),
                    until: PlanDate.decode(p['until'])?.date,
                  ),
        ],
      );
    } on FormatException {
      return null;
    }
  }
}

const _planFrequencies = {
  planOnce,
  'weekly',
  'every_2_weeks',
  'every_4_weeks',
  'monthly',
  'quarterly',
  'yearly',
};

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

/// The user's data as it would be with [plan]. Nothing changes before [today],
/// so a plan whose date has passed does not rewrite what has happened.
FinanceInputs applyPlan(FinanceInputs inputs, MoneyPlan plan, DateTime today) {
  final now = day(today);
  final yesterday = addCalendarDays(now, -1);
  DateTime at(PlanDate date) => _later(date.resolve(plan.start), now);
  return FinanceInputs(
    anchors: switch (plan.opening) {
      // The balance the night before, so that the whole first day counts.
      final own? => [
        BalanceAnchor(
          date: addCalendarDays(plan.countsFrom(now), -1),
          totalCents: own.cents,
        ),
      ],
      null => inputs.anchors,
    },
    occurrences: inputs.occurrences,
    recurring: [
      for (final r in inputs.recurring)
        if (plan.changes[planRecurringKey(r.id ?? -1)] case final change?)
          _changedRecurring(r, change, at)
        else
          r,
      for (final (i, p) in plan.added.indexed)
        if (p.frequency != planOnce)
          RecurringPayment(
            id: plannedPaymentId(i),
            name: p.name,
            amountCents: p.amountCents,
            category: p.category,
            iconKey: p.iconKey,
            frequency: p.frequency,
            dueDay: p.frequency == 'monthly'
                ? p.dueDay ?? plan.firstDayOf(p).day
                : null,
            startDate: plan.firstDayOf(p),
            endDate: p.until,
            workingDayRule: defaultWorkingDayRuleForDirection(p.direction),
            frozenThrough: yesterday,
          ),
    ],
    oneOffs: [
      for (final t in inputs.oneOffs)
        if (t.date.isBefore(now) ||
            plan.changes[planOneOffKey(t.id ?? -1)]?.stops == null)
          t,
      for (final (i, p) in plan.added.indexed)
        if (p.frequency == planOnce)
          if (p.from.resolve(plan.start) case final date
              when !date.isBefore(now))
            OneOffTransaction(
              id: plannedPaymentId(i),
              date: date,
              name: p.name,
              amountCents: p.amountCents,
              category: p.category,
              iconKey: p.iconKey,
            ),
    ],
    debts: [
      for (final d in inputs.debts)
        if (plan.changes[planDebtKey(d.id ?? -1)] case final change?)
          _changedDebt(d, change, at, now)
        else
          d,
    ],
  );
}

RecurringPayment _changedRecurring(
  RecurringPayment r,
  PlanChange change,
  DateTime Function(PlanDate) at,
) {
  var out = r;
  if (change.cents case final int cents) {
    final from = at(change.centsFrom);
    out = out.copyWith(
      priceChanges: {
        for (final e in r.priceChanges.entries)
          if (e.key.isBefore(from)) e.key: e.value,
        from: cents,
      },
    );
  }
  // Holding payments back keeps the days they fall on, which moving the start
  // date would not.
  if (change.starts case final starts?) {
    final before = addCalendarDays(at(starts), -1);
    final frozen = r.frozenThrough;
    out = out.copyWith(
      frozenThrough: frozen == null ? before : _later(frozen, before),
    );
  }
  if (change.stops case final stops?) {
    final last = addCalendarDays(at(stops), -1);
    final end = r.endDate;
    out = out.copyWith(endDate: end != null && end.isBefore(last) ? end : last);
  }
  return out;
}

Debt _changedDebt(
  Debt d,
  PlanChange change,
  DateTime Function(PlanDate) at,
  DateTime now,
) {
  var changes = d.paymentChanges;
  var repayments = d.repayments;
  void from(DateTime date, int cents) {
    changes = [
      for (final c in changes)
        if (c.effectiveDate.isBefore(date)) c,
      DebtPaymentChange(effectiveDate: date, paymentCents: cents),
    ];
    // Amounts set for single future payments by older versions.
    repayments = [
      for (final p in repayments)
        if (p.isRecorded || !p.date.isAfter(now) || p.date.isBefore(date)) p,
    ];
  }

  final stops = change.stops == null ? null : at(change.stops!);
  if (change.cents case final int cents) {
    final date = at(change.centsFrom);
    if (stops == null || date.isBefore(stops)) from(date, cents);
  }
  if (stops != null) from(stops, 0);
  return d.copyWith(paymentChanges: changes, repayments: repayments);
}

/// What would still be owed on [date] if every payment until then is made.
/// [debt] is the one with the plan applied.
int debtOwedOn(Debt debt, DateTime date, DateTime today) {
  final now = day(today), until = day(date);
  if (!until.isAfter(now)) return debtOutstandingAt(debt, now);
  return debtOutstandingAt(
    debt.copyWith(
      repayments: [
        for (final p in debt.repayments)
          if (!p.date.isAfter(now)) p,
        for (final p in plannedDebtPayments(debt, now))
          if (p.date.isBefore(until))
            DebtRepayment(date: p.date, amountCents: p.amountCents),
      ],
    ),
    until,
  );
}

/// The balance from the first day that counts to [end]. [inputs] already has
/// the plan applied.
ForecastProjection forecastPlan(
  FinanceInputs inputs,
  MoneyPlan plan, {
  required DateTime end,
  required DateTime today,
  required int thresholdCents,
  required Set<DateTime> holidays,
}) => projectForecast(
  start: plan.countsFrom(today),
  end: end,
  // What is owed is still worked out from today, not from a later first day.
  asOf: day(today),
  // A low-balance limit is for real money, and £0 would always be below it.
  thresholdCents: plan.opening == null ? thresholdCents : 0,
  anchors: inputs.anchors,
  recurring: inputs.recurring,
  oneOffs: inputs.oneOffs,
  debts: inputs.debts,
  paymentOccurrences: inputs.occurrences,
  holidays: holidays,
);

/// What could be spent from a day onwards without running short.
class PlanSpend {
  final int cents;

  /// The day the balance is at its lowest, which is what limits it.
  final DateTime lowestDate;
  const PlanSpend(this.cents, this.lowestDate);
}

/// One month of a plan, day by day.
class PlanMonthView {
  final MonthProjection projection;
  final int moneyInCents;
  final int moneyOutCents;

  /// Runs past the end of the month, so bills early in the next one count.
  final ForecastProjection _forecast;
  const PlanMonthView._(
    this.projection,
    this.moneyInCents,
    this.moneyOutCents,
    this._forecast,
  );

  /// Looks as far as the end of the month, and on to the day before the next
  /// main money in. Spending more would leave a bill in that time unpaid.
  /// Negative when the payments alone already take it too low.
  PlanSpend? spendableFrom(DateTime date) {
    final from = day(date);
    final monthEnd = lastDayOfMonth(
      projection.month.year,
      projection.month.month,
    );
    final later = [
      for (final d in _forecast.days)
        if (d.date.isAfter(monthEnd))
          for (final e in d.events)
            if (e.kind != 'balance_anchor' && e.amountCents > 0) e,
    ];
    final largest = later.fold(
      0,
      (most, e) => e.amountCents > most ? e.amountCents : most,
    );
    // Without any more money in, only this month can be answered for.
    var until = monthEnd;
    for (final e in later) {
      if (e.amountCents * 2 < largest) continue;
      until = addCalendarDays(e.date, -1);
      break;
    }
    DayProjection? lowest;
    for (final d in _forecast.days) {
      if (d.closingBalanceCents == null ||
          d.date.isBefore(from) ||
          d.date.isAfter(until)) {
        continue;
      }
      if (lowest == null ||
          d.closingBalanceCents! < lowest.closingBalanceCents!) {
        lowest = d;
      }
    }
    if (lowest == null) return null;
    return PlanSpend(
      lowest.closingBalanceCents! - projection.thresholdCents,
      lowest.date,
    );
  }
}

/// Works out [month] of a plan. Days before the plan counts are left empty.
PlanMonthView planMonthView(
  FinanceInputs inputs,
  MoneyPlan plan, {
  required DateTime month,
  required DateTime today,
  required int thresholdCents,
  required Set<DateTime> holidays,
}) {
  final first = DateTime(month.year, month.month, 1);
  final last = lastDayOfMonth(month.year, month.month);
  final forecast = forecastPlan(
    inputs,
    plan,
    end: addCalendarDays(last, 35),
    today: today,
    thresholdCents: thresholdCents,
    holidays: holidays,
  );
  final byDate = {for (final d in forecast.days) d.date: d};
  final days = [
    for (var d = first; !d.isAfter(last); d = addCalendarDays(d, 1))
      byDate[d] ??
          DayProjection(
            date: d,
            closingBalanceCents: null,
            events: const [],
            lowBalance: false,
          ),
  ];
  DayProjection? lowest;
  var moneyIn = 0, moneyOut = 0;
  for (final d in days) {
    final cents = d.closingBalanceCents;
    if (cents != null &&
        (lowest == null || cents < lowest.closingBalanceCents!)) {
      lowest = d;
    }
    for (final e in d.events) {
      if (e.kind == 'balance_anchor') continue;
      if (e.amountCents > 0) {
        moneyIn += e.amountCents;
      } else {
        moneyOut -= e.amountCents;
      }
    }
  }
  return PlanMonthView._(
    MonthProjection(
      month: first,
      openingBalanceCents:
          byDate[addCalendarDays(first, -1)]?.closingBalanceCents,
      closingBalanceCents: days.last.closingBalanceCents,
      lowestBalanceCents: lowest?.closingBalanceCents,
      lowestBalanceDate: lowest?.date,
      thresholdCents: forecast.thresholdCents,
      days: days,
    ),
    moneyIn,
    moneyOut,
    forecast,
  );
}

/// An average month: what comes in, what goes out and what is left.
class PlanMonth {
  final int incomeCents;
  final int billsCents;
  final int debtsCents;
  const PlanMonth(this.incomeCents, this.billsCents, this.debtsCents);

  int get leftCents => incomeCents - billsCents - debtsCents;
}

/// The first day an average month is worked out from.
DateTime planAverageFrom(MoneyPlan plan, DateTime today) =>
    _later(day(plan.start), addCalendarDays(day(today), 1));

/// Averages a full year, so weekly and yearly payments count for what they
/// really cost. Payments made once are left out.
PlanMonth averageMonth(FinanceInputs inputs, DateTime from, DateTime today) {
  final totals = moneyTotals(
    generateEvents(
      recurring: [
        for (final r in inputs.recurring)
          // The usual dates, because a weekend could push a payment into or out
          // of the year.
          r.copyWith(
            workingDayRule: 'exact',
            movedDates: const {},
            changedAmounts: const {},
          ),
      ],
      oneOffs: const [],
      debts: inputs.debts,
      holidays: const {},
      start: from,
      end: forecastEndForMonths(from, 12),
      debtAsOf: day(today),
    ),
  );
  return PlanMonth(
    (totals.incomeCents / 12).round(),
    (totals.billsCents / 12).round(),
    (totals.debtsCents / 12).round(),
  );
}
