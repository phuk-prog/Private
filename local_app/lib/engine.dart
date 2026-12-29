import 'dart:math' as math;

import 'models.dart';

DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

void validatePaymentDirection(String direction) {
  if (direction != 'in' && direction != 'out') {
    throw ArgumentError.value(
      direction,
      'direction',
      "must be exactly 'in' or 'out'",
    );
  }
}

void validatePaymentAmountDirection(int amountCents, String direction) {
  validatePaymentDirection(direction);
  if (amountCents == 0) {
    throw ArgumentError.value(amountCents, 'amountCents', 'must be non-zero');
  }
  final signMatches = direction == 'in' ? amountCents > 0 : amountCents < 0;
  if (!signMatches) {
    throw ArgumentError(
      'Payment amount sign must match its declared direction.',
    );
  }
}

String defaultWorkingDayRuleForDirection(String direction) {
  validatePaymentDirection(direction);
  return direction == 'in' ? 'previous_working_day' : 'next_working_day';
}

int signedPaymentAmount(int amountCents, String direction) {
  validatePaymentDirection(direction);
  return direction == 'in' ? amountCents.abs() : -amountCents.abs();
}

DateTime lastDayOfMonth(int year, int month) => DateTime(year, month + 1, 0);

/// Moves by calendar days rather than fixed 24-hour periods, so local dates
/// stay on the intended day when the clocks change.
DateTime addCalendarDays(DateTime from, int days) => from.isUtc
    ? DateTime.utc(from.year, from.month, from.day + days)
    : DateTime(from.year, from.month, from.day + days);

/// Whole calendar days from [from] to [to], unaffected by clock changes.
int calendarDaysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

DateTime addMonths(DateTime d, int months) {
  final first = DateTime(d.year, d.month + months, 1);
  final maxDay = lastDayOfMonth(first.year, first.month).day;
  return DateTime(first.year, first.month, d.day.clamp(1, maxDay).toInt());
}

DateTime advanceFrequency(
  DateTime from,
  String frequency, {
  int? customEvery,
  String? customUnit,
  int? anchorDay,
}) {
  final f = frequency.toLowerCase().replaceAll(' ', '_');
  DateTime addAnchoredMonths(int months) {
    final first = DateTime(from.year, from.month + months, 1);
    final maxDay = lastDayOfMonth(first.year, first.month).day;
    final targetDay = (anchorDay ?? from.day).clamp(1, maxDay).toInt();
    return DateTime(first.year, first.month, targetDay);
  }

  if (f == 'weekly') return addCalendarDays(from, 7);
  if (f == 'every_2_weeks' || f == 'two_weekly' || f == 'fortnightly')
    return addCalendarDays(from, 14);
  if (f == 'every_4_weeks' || f == '4_weeks' || f == 'four_weekly')
    return addCalendarDays(from, 28);
  if (f == 'monthly') return addAnchoredMonths(1);
  if (f == 'quarterly') return addAnchoredMonths(3);
  if (f == 'yearly' || f == 'annually') return addAnchoredMonths(12);
  if (f == 'custom' || f == 'other') {
    final n = customEvery ?? 0;
    if (n <= 0)
      throw ArgumentError('Custom interval must be greater than zero');
    final u = (customUnit ?? '').toLowerCase();
    if (u == 'days' || u == 'day') return addCalendarDays(from, n);
    if (u == 'weeks' || u == 'week') return addCalendarDays(from, n * 7);
    if (u == 'months' || u == 'month') return addAnchoredMonths(n);
  }
  throw ArgumentError('Unsupported frequency: $frequency');
}

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _nthWeekday(int year, int month, int weekday, int n) {
  var d = DateTime(year, month, 1);
  while (d.weekday != weekday) {
    d = addCalendarDays(d, 1);
  }
  return addCalendarDays(d, 7 * (n - 1));
}

DateTime _lastWeekday(int year, int month, int weekday) {
  var d = lastDayOfMonth(year, month);
  while (d.weekday != weekday) {
    d = addCalendarDays(d, -1);
  }
  return d;
}

DateTime _easterSunday(int year) {
  final a = year % 19;
  final b = year ~/ 100;
  final c = year % 100;
  final d = b ~/ 4;
  final e = b % 4;
  final f = (b + 8) ~/ 25;
  final g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4;
  final k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final month = (h + l - 7 * m + 114) ~/ 31;
  final dayOfMonth = ((h + l - 7 * m + 114) % 31) + 1;
  return DateTime(year, month, dayOfMonth);
}

DateTime _substituteIfWeekend(DateTime d, Set<DateTime> used) {
  var x = d;
  while (x.weekday == DateTime.saturday ||
      x.weekday == DateTime.sunday ||
      used.any((u) => sameDay(u, x))) {
    x = addCalendarDays(x, 1);
  }
  return x;
}

Set<DateTime> regionalBankHolidays(int year, String region) {
  final out = <DateTime>{};
  void addObserved(DateTime d) {
    final observed = _substituteIfWeekend(d, out);
    out.add(day(observed));
  }

  addObserved(DateTime(year, 1, 1));
  if (region == 'scotland') addObserved(DateTime(year, 1, 2));

  final easter = _easterSunday(year);
  out.add(addCalendarDays(easter, -2)); // Good Friday
  out.add(addCalendarDays(easter, 1)); // Easter Monday

  out.add(_nthWeekday(year, 5, DateTime.monday, 1));
  out.add(_lastWeekday(year, 5, DateTime.monday));

  if (region == 'scotland') {
    out.add(_nthWeekday(year, 8, DateTime.monday, 1));
    addObserved(DateTime(year, 11, 30));
  } else {
    out.add(_lastWeekday(year, 8, DateTime.monday));
  }

  if (region == 'northern_ireland') {
    addObserved(DateTime(year, 3, 17));
    addObserved(DateTime(year, 7, 12));
  }

  addObserved(DateTime(year, 12, 25));
  addObserved(DateTime(year, 12, 26));
  return out;
}

Set<DateTime> holidaysForRange(
  DateTime start,
  DateTime end,
  String region,
  Set<DateTime> custom,
) {
  final out = <DateTime>{...custom};
  for (var y = start.year - 1; y <= end.year + 1; y++) {
    out.addAll(regionalBankHolidays(y, region));
  }
  return out;
}

bool isWorkingDay(DateTime d, Set<DateTime> holidays) {
  final normalized = day(d);
  return d.weekday <= DateTime.friday &&
      !holidays.any((h) => sameDay(h, normalized));
}

DateTime nextWorkingDay(DateTime d, Set<DateTime> holidays) {
  var x = day(d);
  while (!isWorkingDay(x, holidays)) {
    x = addCalendarDays(x, 1);
  }
  return x;
}

DateTime previousWorkingDay(DateTime d, Set<DateTime> holidays) {
  var x = day(d);
  while (!isWorkingDay(x, holidays)) {
    x = addCalendarDays(x, -1);
  }
  return x;
}

DateTime applyWorkingDayRule(
  DateTime base,
  String rule,
  Set<DateTime> holidays,
) {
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
      return previousWorkingDay(
        lastDayOfMonth(base.year, base.month),
        holidays,
      );
    default:
      throw ArgumentError('Unknown working-day rule: $rule');
  }
}

/// A rule's payments between two dates, on the days they actually go and for
/// what they actually cost. Skipped payments are left out.
List<MoneyEvent> recurringOccurrences(
  RecurringPayment rule,
  DateTime start,
  DateTime end,
  Set<DateTime> holidays,
) {
  final events = _datedOccurrences(rule, start, end, holidays);
  if (rule.changedAmounts.isEmpty && rule.priceChanges.isEmpty) return events;
  return [
    for (final e in events)
      if (rule.changedAmounts[e.scheduledDate ?? e.date] ??
              rule.amountOn(e.scheduledDate ?? e.date)
          case final int cents)
        if (cents != 0)
          MoneyEvent(
            e.date,
            e.name,
            cents,
            e.kind,
            sourceId: e.sourceId,
            category: e.category,
            iconKey: e.iconKey,
            scheduledDate: e.scheduledDate,
          ),
  ];
}

List<MoneyEvent> _datedOccurrences(
  RecurringPayment rule,
  DateTime start,
  DateTime end,
  Set<DateTime> holidays,
) {
  if (rule.movedDates.isEmpty) {
    return _scheduledOccurrences(rule, start, end, holidays);
  }
  final out = [
    for (final e in _scheduledOccurrences(rule, start, end, holidays))
      if (!rule.movedDates.containsKey(e.date)) e,
  ];
  final unfrozen = rule.copyWith(clearFrozenThrough: true);
  for (final move in rule.movedDates.entries) {
    final date = day(move.value);
    if (date.isBefore(day(start)) || date.isAfter(day(end))) continue;
    final frozen = rule.frozenThrough;
    if (frozen != null && !date.isAfter(day(frozen))) continue;
    // Gives nothing when the rule no longer has a payment on that date.
    for (final e in _scheduledOccurrences(
      unfrozen,
      move.key,
      move.key,
      holidays,
    )) {
      out.add(
        MoneyEvent(
          date,
          e.name,
          e.amountCents,
          e.kind,
          sourceId: e.sourceId,
          category: e.category,
          iconKey: e.iconKey,
          scheduledDate: e.date,
        ),
      );
    }
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

List<MoneyEvent> _scheduledOccurrences(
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
      final base = DateTime(
        cursor.year,
        cursor.month,
        rule.dueDay!.clamp(1, maxDay).toInt(),
      );
      final actual = applyWorkingDayRule(base, rule.workingDayRule, holidays);
      if (!actual.isBefore(day(start)) &&
          !actual.isAfter(day(end)) &&
          (rule.startDate == null || !base.isBefore(day(rule.startDate!))) &&
          (rule.endDate == null || !base.isAfter(day(rule.endDate!))) &&
          (rule.frozenThrough == null ||
              actual.isAfter(day(rule.frozenThrough!)))) {
        out.add(
          MoneyEvent(
            actual,
            rule.name,
            rule.amountCents,
            'recurring',
            sourceId: rule.id,
            category: rule.category,
            iconKey: rule.iconKey,
          ),
        );
      }
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    return out;
  }

  if (rule.startDate == null) return const [];
  var base = day(rule.startDate!);
  var guard = 0;
  while (!base.isAfter(addCalendarDays(day(end), 31)) && guard++ < 20000) {
    final actual = applyWorkingDayRule(base, rule.workingDayRule, holidays);
    if (!actual.isBefore(day(start)) &&
        !actual.isAfter(day(end)) &&
        (rule.endDate == null || !actual.isAfter(day(rule.endDate!))) &&
        (rule.frozenThrough == null ||
            actual.isAfter(day(rule.frozenThrough!)))) {
      out.add(
        MoneyEvent(
          actual,
          rule.name,
          rule.amountCents,
          'recurring',
          sourceId: rule.id,
          category: rule.category,
          iconKey: rule.iconKey,
        ),
      );
    }
    base = advanceFrequency(
      base,
      frequency,
      customEvery: rule.customEvery,
      customUnit: rule.customUnit,
      anchorDay: rule.startDate!.day,
    );
  }
  return out;
}

// Past scheduled debt dates never reduce outstanding unless a repayment was recorded.
bool _isRecordedDebtPayment(DebtRepayment payment, DateTime asOf) {
  if (payment.isRecorded) return !payment.date.isAfter(day(asOf));
  // Legacy "override" rows represented an entered actual amount for a past payment.
  return payment.status == 'override' && !payment.date.isAfter(day(asOf));
}

List<DebtRepayment> recordedDebtPayments(Debt debt, DateTime asOf) {
  final items =
      debt.repayments.where((p) => _isRecordedDebtPayment(p, asOf)).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  return items;
}

DebtBalanceAnchor? latestDebtBalanceAnchor(Debt debt, DateTime asOf) {
  final anchors =
      debt.balanceAnchors.where((a) => !a.date.isAfter(day(asOf))).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  return anchors.isEmpty ? null : anchors.last;
}

///
/// With an interest rate this is an estimate: interest is added from the last
/// figure the user entered, and taken as paid down by each payment since.
int debtOutstandingAt(Debt debt, DateTime asOf) {
  final now = day(asOf);
  final since = interestSince(debt, now);
  if (since == null || since.isAfter(now))
    return _debtWithoutInterest(debt, now);
  var owed = _debtWithoutInterest(debt, since);
  var from = since;
  for (final p in recordedDebtPayments(debt, now)) {
    if (!p.date.isAfter(since)) continue;
    owed = _withInterest(debt, owed, from, day(p.date)) - p.amountCents;
    if (owed <= 0) return 0;
    from = day(p.date);
  }
  return _withInterest(debt, owed, from, now);
}

/// The day interest is counted from, or null when there is none.
DateTime? interestSince(Debt debt, DateTime asOf) {
  final started = debt.interestFrom;
  if (debt.aprBasisPoints <= 0 || started == null) return null;
  final entered = latestDebtBalanceAnchor(debt, day(asOf))?.date;
  return entered != null && entered.isAfter(started)
      ? day(entered)
      : day(started);
}

int _withInterest(Debt debt, int cents, DateTime from, DateTime to) {
  if (debt.aprBasisPoints <= 0 || cents <= 0 || !to.isAfter(from)) return cents;
  final years = calendarDaysBetween(from, to) / 365;
  // The limit stops a debt that is never cleared from growing for ever.
  return (cents * math.pow(1 + debt.aprBasisPoints / 10000, years))
      .clamp(0, 1 << 50)
      .round();
}

int _debtWithoutInterest(Debt debt, DateTime asOf) {
  final effectiveAsOf = day(asOf);
  final anchor = latestDebtBalanceAnchor(debt, effectiveAsOf);
  var outstanding = anchor?.balanceCents ?? debt.originalBalanceCents;
  final after = anchor?.date;
  for (final p in recordedDebtPayments(debt, effectiveAsOf)) {
    if (after != null && !p.date.isAfter(day(after))) continue;
    outstanding = (outstanding - p.amountCents).clamp(0, 1 << 62).toInt();
  }
  return outstanding;
}

int _scheduledDebtPaymentCents(Debt debt, DateTime date, DateTime asOf) {
  var amount = debt.defaultPaymentCents;
  final changes =
      debt.paymentChanges
          .where((c) => !c.effectiveDate.isAfter(day(date)))
          .toList()
        ..sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
  if (changes.isNotEmpty) amount = changes.last.paymentCents;

  // Preserve future one-date overrides created by older app versions.
  for (final p in debt.repayments) {
    if ((p.status == 'override' || p.status == 'planned_override') &&
        p.date.isAfter(day(asOf)) &&
        sameDay(p.date, date)) {
      amount = p.amountCents;
    }
  }
  return amount;
}

bool _hasRecordedScheduledDebtPaymentOn(Debt debt, DateTime date) =>
    debt.repayments.any(
      (payment) =>
          sameDay(payment.date, date) &&
          (payment.status == 'recorded' || payment.status == 'override'),
    );

DateTime _nextDebtScheduleDate(Debt debt, DateTime asOf) {
  var date = day(debt.paymentStartDate);
  final cutoff = day(asOf);
  final anchorDay = debt.paymentStartDate.day;
  var guard = 0;
  while ((date.isBefore(cutoff) ||
          (sameDay(date, cutoff) &&
              _hasRecordedScheduledDebtPaymentOn(debt, date))) &&
      guard++ < 20000) {
    date = advanceFrequency(
      date,
      debt.paymentFrequency,
      customEvery: debt.customEvery,
      customUnit: debt.customUnit,
      anchorDay: anchorDay,
    );
  }
  return date;
}

DateTime _advanceDebtDate(Debt debt, DateTime date) => advanceFrequency(
  date,
  debt.paymentFrequency,
  customEvery: debt.customEvery,
  customUnit: debt.customUnit,
  anchorDay: debt.paymentStartDate.day,
);

/// Usual payment dates still to come, in the order they are actually paid.
Iterable<DateTime> _debtScheduleDates(Debt debt, DateTime asOf) sync* {
  var date = _nextDebtScheduleDate(debt, asOf);
  if (debt.movedDates.isEmpty) {
    while (true) {
      yield date;
      date = _advanceDebtDate(debt, date);
    }
  }
  final cutoff = day(asOf);
  final last = debt.movedDates.keys.reduce((a, b) => a.isAfter(b) ? a : b);
  final moved = <DateTime>[];
  var usual = day(debt.paymentStartDate);
  for (var i = 0; i < 20000 && !usual.isAfter(last); i++) {
    final to = debt.movedDates[usual];
    if (to != null &&
        !to.isBefore(cutoff) &&
        !(sameDay(to, cutoff) &&
            _hasRecordedScheduledDebtPaymentOn(debt, to))) {
      moved.add(usual);
    }
    usual = _advanceDebtDate(debt, usual);
  }
  moved.sort((a, b) => debt.movedDates[a]!.compareTo(debt.movedDates[b]!));
  while (true) {
    while (moved.isNotEmpty && !debt.movedDates[moved.first]!.isAfter(date)) {
      yield moved.removeAt(0);
    }
    if (!debt.movedDates.containsKey(date)) yield date;
    date = _advanceDebtDate(debt, date);
  }
}

List<DebtPaymentProjection> plannedDebtPayments(Debt debt, DateTime asOf) =>
    _planDebt(debt, asOf).payments;

/// Interest is added up to each payment, starting from what is owed at [asOf].
({List<DebtPaymentProjection> payments, bool cleared}) _planDebt(
  Debt debt,
  DateTime asOf,
) {
  const none = (payments: <DebtPaymentProjection>[], cleared: false);
  if (!debt.active) return none;
  var remaining = debtOutstandingAt(debt, asOf);
  if (remaining <= 0) return none;
  final out = <DebtPaymentProjection>[];
  var from = day(asOf);
  var guard = 0;
  for (final date in _debtScheduleDates(debt, asOf)) {
    if (remaining <= 0 || guard++ >= 2000) break;
    final wanted = _scheduledDebtPaymentCents(debt, date, asOf);
    if (wanted <= 0) break;
    final goes = debt.movedDates[date] ?? date;
    remaining = _withInterest(debt, remaining, from, goes);
    if (goes.isAfter(from)) from = goes;
    final amount = wanted.clamp(0, remaining).toInt();
    final changed =
        debt.paymentChanges.any((c) => !c.effectiveDate.isAfter(date)) ||
        debt.repayments.any(
          (p) =>
              (p.status == 'override' || p.status == 'planned_override') &&
              sameDay(p.date, date) &&
              p.date.isAfter(day(asOf)),
        );
    out.add(
      DebtPaymentProjection(
        date: goes,
        amountCents: amount,
        overridden: changed,
        scheduledDate: debt.movedDates.containsKey(date) ? date : null,
      ),
    );
    remaining -= amount;
  }
  return (payments: out, cleared: remaining <= 0);
}

// Compatibility helper: allDebtPayments now means the future plan from the chosen as-of date.
List<DebtPaymentProjection> allDebtPayments(
  Debt debt, {
  required DateTime asOf,
}) => plannedDebtPayments(debt, asOf);

DebtPayoffProjection projectDebt(Debt debt, DateTime asOf) {
  final effectiveAsOf = day(asOf);
  final outstanding = debtOutstandingAt(debt, effectiveAsOf);
  final plan = _planDebt(debt, effectiveAsOf);
  final future = plan.payments;
  final never = outstanding > 0 && debt.aprBasisPoints > 0 && !plan.cleared;
  return DebtPayoffProjection(
    outstandingCents: outstanding,
    futurePayments: future,
    payoffDate: outstanding == 0
        ? day(asOf)
        : (future.isEmpty || never ? null : future.last.date),
    interestCents: never
        ? null
        : debt.aprBasisPoints == 0 || future.isEmpty
        ? 0
        : future.fold<int>(0, (sum, p) => sum + p.amountCents) - outstanding,
  );
}

List<MoneyEvent> debtRepaymentEvents(
  List<Debt> debts,
  DateTime start,
  DateTime end, {
  required DateTime asOf,
}) {
  final out = <MoneyEvent>[];
  final effectiveAsOf = day(asOf);
  for (final debt in debts) {
    for (final p in recordedDebtPayments(debt, effectiveAsOf)) {
      if (!p.date.isBefore(day(start)) &&
          !p.date.isAfter(day(end)) &&
          p.amountCents > 0) {
        out.add(
          MoneyEvent(
            p.date,
            debt.name,
            -p.amountCents,
            p.isExtra ? 'debt_extra' : 'debt_recorded',
            sourceId: debt.id,
            category: 'Debt',
            iconKey: 'debt',
          ),
        );
      }
    }
    if (!debt.active) continue;
    for (final p in plannedDebtPayments(debt, effectiveAsOf)) {
      if (!p.date.isBefore(day(start)) &&
          !p.date.isAfter(day(end)) &&
          p.amountCents > 0) {
        out.add(
          MoneyEvent(
            p.date,
            debt.name,
            -p.amountCents,
            'debt_repayment',
            sourceId: debt.id,
            category: 'Debt',
            iconKey: 'debt',
            scheduledDate: p.scheduledDate,
          ),
        );
      }
    }
  }
  return out;
}

List<MoneyEvent> generateEvents({
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  List<PaymentOccurrence> paymentOccurrences = const [],
  required Set<DateTime> holidays,
  required DateTime start,
  required DateTime end,
  required DateTime debtAsOf,
}) {
  final out = <MoneyEvent>[];
  final matchedRecurringKeys = <String>{
    for (final tx in oneOffs)
      if (tx.suppressesMatchedRecurring)
        '${tx.matchedRecurringPaymentId}|${_key(tx.matchedScheduledDate!)}',
  };
  for (final rule in recurring) {
    for (final event in recurringOccurrences(rule, start, end, holidays)) {
      final matchKey = '${rule.id}|${_key(event.date)}';
      if (!matchedRecurringKeys.contains(matchKey)) out.add(event);
    }
  }
  for (final tx in oneOffs) {
    if (!tx.date.isBefore(day(start)) && !tx.date.isAfter(day(end))) {
      out.add(
        MoneyEvent(
          day(tx.date),
          tx.name,
          tx.amountCents,
          'one_off',
          sourceId: tx.id,
          category: tx.category,
          iconKey: tx.iconKey,
          sourceType: tx.sourceType,
          syncBatchId: tx.syncBatchId,
          providerBookedAt: tx.providerBookedAt,
        ),
      );
    }
  }
  for (final occurrence in paymentOccurrences) {
    if (!occurrence.date.isBefore(day(start)) &&
        !occurrence.date.isAfter(day(end))) {
      final matchKey =
          '${occurrence.recurringPaymentId}|${_key(occurrence.date)}';
      if (matchedRecurringKeys.contains(matchKey)) continue;
      out.add(
        MoneyEvent(
          day(occurrence.date),
          occurrence.name,
          occurrence.amountCents,
          'actual_recurring',
          sourceId: occurrence.recurringPaymentId,
          category: occurrence.category,
          iconKey: occurrence.iconKey,
        ),
      );
    }
  }
  out.addAll(debtRepaymentEvents(debts, start, end, asOf: debtAsOf));
  out.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  });
  return out;
}

bool activityEventIsPlanned(MoneyEvent event, DateTime asOf) {
  if (event.kind == 'recurring' || event.kind == 'debt_repayment') return true;
  if (event.kind == 'one_off' || event.kind == 'balance_anchor')
    return event.date.isAfter(day(asOf));
  return false;
}

List<MoneyEvent> activityEvents({
  required DateTime start,
  required DateTime end,
  required DateTime asOf,
  required List<BalanceAnchor> anchors,
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  List<PaymentOccurrence> paymentOccurrences = const [],
  required Set<DateTime> holidays,
  bool includePlannedFuture = false,
}) {
  final from = day(start);
  final through = day(end);
  final cutoff = day(asOf);
  final out = <MoneyEvent>[];
  final matchedRecurringKeys = <String>{
    for (final tx in oneOffs)
      if (tx.suppressesMatchedRecurring)
        '${tx.matchedRecurringPaymentId}|${_key(tx.matchedScheduledDate!)}',
  };

  for (final anchor in anchors) {
    if (!anchor.date.isBefore(from) && !anchor.date.isAfter(through)) {
      out.add(
        MoneyEvent(
          day(anchor.date),
          anchor.isBankCorrection ? 'Bank balance correction' : 'Balance check',
          0,
          'balance_anchor',
          sourceId: anchor.id,
          category: 'Balance',
          iconKey: 'savings',
        ),
      );
    }
  }

  for (final tx in oneOffs) {
    if (tx.date.isAfter(cutoff)) continue;
    if (!tx.date.isBefore(from) && !tx.date.isAfter(through)) {
      out.add(
        MoneyEvent(
          day(tx.date),
          tx.name,
          tx.amountCents,
          'one_off',
          sourceId: tx.id,
          category: tx.category,
          iconKey: tx.iconKey,
          sourceType: tx.sourceType,
          syncBatchId: tx.syncBatchId,
          providerBookedAt: tx.providerBookedAt,
        ),
      );
    }
  }

  for (final occurrence in paymentOccurrences) {
    if (occurrence.date.isAfter(cutoff)) continue;
    if (!occurrence.date.isBefore(from) && !occurrence.date.isAfter(through)) {
      final matchKey =
          '${occurrence.recurringPaymentId}|${_key(occurrence.date)}';
      if (matchedRecurringKeys.contains(matchKey)) continue;
      out.add(
        MoneyEvent(
          day(occurrence.date),
          occurrence.name,
          occurrence.amountCents,
          'actual_recurring',
          sourceId: occurrence.recurringPaymentId,
          category: occurrence.category,
          iconKey: occurrence.iconKey,
        ),
      );
    }
  }

  for (final debt in debts) {
    for (final payment in recordedDebtPayments(debt, cutoff)) {
      if (payment.date.isBefore(from) || payment.date.isAfter(through))
        continue;
      out.add(
        MoneyEvent(
          day(payment.date),
          debt.name,
          -payment.amountCents,
          payment.isExtra ? 'debt_extra' : 'debt_recorded',
          sourceId: debt.id,
          category: 'Debt',
          iconKey: 'debt',
        ),
      );
    }
  }

  if (includePlannedFuture && through.isAfter(cutoff)) {
    final futureStart = from.isAfter(cutoff)
        ? from
        : addCalendarDays(cutoff, 1);
    if (!futureStart.isAfter(through)) {
      out.addAll(
        generateEvents(
          recurring: recurring,
          oneOffs: oneOffs,
          debts: debts,
          paymentOccurrences: const [],
          holidays: holidays,
          start: futureStart,
          end: through,
          debtAsOf: cutoff,
        ).where(
          (e) =>
              e.kind == 'recurring' ||
              e.kind == 'one_off' ||
              e.kind == 'debt_repayment',
        ),
      );
    }
  }

  out.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  });
  return out;
}

bool activityEventCountsAsRecordedMovement(MoneyEvent event, DateTime asOf) {
  if (event.kind == 'balance_anchor' || event.kind == 'actual_recurring')
    return false;
  return !activityEventIsPlanned(event, asOf);
}

int activityRecordedMoneyInCents(List<MoneyEvent> events, DateTime asOf) =>
    events
        .where(
          (e) =>
              activityEventCountsAsRecordedMovement(e, asOf) &&
              e.amountCents > 0,
        )
        .fold<int>(0, (sum, e) => sum + e.amountCents);

int activityRecordedMoneyOutCents(List<MoneyEvent> events, DateTime asOf) =>
    events
        .where(
          (e) =>
              activityEventCountsAsRecordedMovement(e, asOf) &&
              e.amountCents < 0,
        )
        .fold<int>(0, (sum, e) => sum + e.amountCents.abs());

bool _eventIsAfterBankAnchor(MoneyEvent event, BalanceAnchor anchor) {
  if (!anchor.isBankCorrection || !sameDay(event.date, anchor.date)) {
    return false;
  }

  // Recurring and debt-repayment events carry a date but no trustworthy
  // intra-day timestamp. If they are still unmatched/unrecorded when a bank
  // snapshot is applied, keep them due after that snapshot rather than
  // silently erasing them from the day.
  if (event.kind == 'recurring' || event.kind == 'debt_repayment') {
    return true;
  }

  if (event.kind != 'one_off' || event.sourceType != 'bank') {
    return false;
  }
  if (anchor.effectiveAt != null && event.providerBookedAt != null) {
    return event.providerBookedAt!.isAfter(anchor.effectiveAt!);
  }
  if (anchor.sourceSyncBatchId != null && event.syncBatchId != null) {
    return event.syncBatchId! > anchor.sourceSyncBatchId!;
  }
  return false;
}

List<MoneyEvent> _eventsForAnchorDay(
  List<MoneyEvent> events,
  BalanceAnchor anchor,
  List<Debt> debts,
) {
  if (!anchor.isBankCorrection) return events;

  // Debt planning normally uses the projection's as-of boundary. A bank
  // snapshot is different: an unrecorded date-only debt payment due on the
  // snapshot date must remain due after that snapshot even when the Calendar
  // is viewed on a later day. Recompute only that day's planned debt events
  // at the anchor-date boundary; recorded repayments remain historical actuals.
  final sameDayDebtPlans = debtRepaymentEvents(
    debts,
    anchor.date,
    anchor.date,
    asOf: anchor.date,
  ).where((event) => event.kind == 'debt_repayment');

  final normalized = <MoneyEvent>[
    ...events.where((event) => event.kind != 'debt_repayment'),
    ...sameDayDebtPlans,
  ];
  normalized.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  });
  return normalized;
}

int? balanceAtEndOfDay({
  required DateTime target,
  required List<BalanceAnchor> anchors,
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  List<PaymentOccurrence> paymentOccurrences = const [],
  required Set<DateTime> holidays,
  DateTime? asOf,
}) {
  final through = day(target);
  // Scheduled debt payments start at the as-of date. Using a future target as
  // that date would drop every payment planned between today and the target.
  final debtAsOf = day(asOf ?? target);
  final candidates =
      anchors.where((anchor) => !anchor.date.isAfter(through)).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  if (candidates.isEmpty) return null;

  // A balance anchor is a full reset. Starting from the latest applicable
  // anchor is financially equivalent to replaying every earlier segment and
  // then resetting again, but keeps startup/month projection bounded as
  // financial history grows over years.
  final anchor = candidates.last;
  var balance = anchor.totalCents;

  if (anchor.isBankCorrection) {
    final sameDayEvents = generateEvents(
      recurring: recurring,
      oneOffs: oneOffs,
      debts: debts,
      paymentOccurrences: paymentOccurrences,
      holidays: holidays,
      start: anchor.date,
      end: anchor.date,
      debtAsOf: debtAsOf,
    );
    for (final event in _eventsForAnchorDay(
      sameDayEvents,
      anchor,
      debts,
    ).where((event) => _eventIsAfterBankAnchor(event, anchor))) {
      balance += event.amountCents;
    }
  }

  final afterAnchor = addCalendarDays(anchor.date, 1);
  if (!afterAnchor.isAfter(through)) {
    for (final event in generateEvents(
      recurring: recurring,
      oneOffs: oneOffs,
      debts: debts,
      paymentOccurrences: paymentOccurrences,
      holidays: holidays,
      start: afterAnchor,
      end: through,
      debtAsOf: debtAsOf,
    )) {
      balance += event.amountCents;
    }
  }
  return balance;
}

MonthProjection projectMonth({
  required int year,
  required int month,
  required DateTime asOf,
  required int thresholdCents,
  required List<BalanceAnchor> anchors,
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  List<PaymentOccurrence> paymentOccurrences = const [],
  required Set<DateTime> holidays,
}) {
  final start = DateTime(year, month, 1);
  final end = lastDayOfMonth(year, month);
  final opening = balanceAtEndOfDay(
    target: addCalendarDays(start, -1),
    asOf: asOf,
    anchors: anchors,
    recurring: recurring,
    oneOffs: oneOffs,
    debts: debts,
    paymentOccurrences: paymentOccurrences,
    holidays: holidays,
  );
  final events = generateEvents(
    recurring: recurring,
    oneOffs: oneOffs,
    debts: debts,
    paymentOccurrences: paymentOccurrences,
    holidays: holidays,
    start: start,
    end: end,
    debtAsOf: asOf,
  );
  final eventsByDay = <String, List<MoneyEvent>>{};
  for (final event in events) {
    eventsByDay.putIfAbsent(_key(event.date), () => []).add(event);
  }
  final anchorMap = <String, BalanceAnchor>{
    for (final a in anchors.where(
      (a) => !a.date.isBefore(start) && !a.date.isAfter(end),
    ))
      _keyForAnchor(a): a,
  };

  int? balance = opening;
  int? lowest;
  DateTime? lowestDate;
  final days = <DayProjection>[];
  for (var n = 1; n <= end.day; n++) {
    final date = DateTime(year, month, n);
    final anchor = anchorMap[_key(date)];
    final rawDayEvents = [...?eventsByDay[_key(date)]];
    final dayEvents = anchor == null
        ? rawDayEvents
        : _eventsForAnchorDay(rawDayEvents, anchor, debts);
    if (anchor == null) {
      if (balance != null) {
        for (final event in dayEvents) {
          balance = balance! + event.amountCents;
        }
      }
    } else {
      final afterAnchor = anchor.isBankCorrection
          ? dayEvents
                .where((event) => _eventIsAfterBankAnchor(event, anchor))
                .toList()
          : const <MoneyEvent>[];
      final beforeAnchor = anchor.isBankCorrection
          ? dayEvents
                .where((event) => !_eventIsAfterBankAnchor(event, anchor))
                .toList()
          : dayEvents;
      if (balance != null) {
        for (final event in beforeAnchor) {
          balance = balance! + event.amountCents;
        }
        final adjustment = anchor.totalCents - balance!;
        if (adjustment != 0) {
          dayEvents.add(
            MoneyEvent(
              date,
              anchor.isBankCorrection
                  ? 'Bank balance correction'
                  : 'Balance reconciliation',
              adjustment,
              'balance_anchor',
              sourceId: anchor.id,
            ),
          );
        }
      }
      balance = anchor.totalCents;
      for (final event in afterAnchor) {
        balance = balance! + event.amountCents;
      }
    }
    if (balance != null && (lowest == null || balance < lowest)) {
      lowest = balance;
      lowestDate = date;
    }
    days.add(
      DayProjection(
        date: date,
        closingBalanceCents: balance,
        events: dayEvents,
        lowBalance: balance != null && balance < thresholdCents,
      ),
    );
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

DateTime forecastEndForMonths(DateTime start, int months) {
  final firstOfTarget = DateTime(start.year, start.month + months, 1);
  final targetLast = lastDayOfMonth(firstOfTarget.year, firstOfTarget.month);
  final targetDay = start.day.clamp(1, targetLast.day).toInt();
  return DateTime(firstOfTarget.year, firstOfTarget.month, targetDay - 1);
}

ForecastProjection projectForecast({
  required DateTime start,
  required DateTime end,
  required DateTime asOf,
  required int thresholdCents,
  required List<BalanceAnchor> anchors,
  required List<RecurringPayment> recurring,
  required List<OneOffTransaction> oneOffs,
  required List<Debt> debts,
  List<PaymentOccurrence> paymentOccurrences = const [],
  required Set<DateTime> holidays,
}) {
  final from = day(start);
  final through = day(end);
  final opening = balanceAtEndOfDay(
    target: addCalendarDays(from, -1),
    asOf: asOf,
    anchors: anchors,
    recurring: recurring,
    oneOffs: oneOffs,
    debts: debts,
    paymentOccurrences: paymentOccurrences,
    holidays: holidays,
  );
  final events = generateEvents(
    recurring: recurring,
    oneOffs: oneOffs,
    debts: debts,
    paymentOccurrences: paymentOccurrences,
    holidays: holidays,
    start: from,
    end: through,
    debtAsOf: asOf,
  );
  final byDay = <String, List<MoneyEvent>>{};
  for (final e in events) {
    byDay.putIfAbsent(_key(e.date), () => []).add(e);
  }
  final anchorMap = <String, BalanceAnchor>{
    for (final a in anchors.where(
      (a) => !a.date.isBefore(from) && !a.date.isAfter(through),
    ))
      _keyForAnchor(a): a,
  };

  int moneyIn = 0, moneyOut = 0;
  for (final e in events) {
    if (e.amountCents >= 0)
      moneyIn += e.amountCents;
    else
      moneyOut += e.amountCents.abs();
  }

  int? balance = opening;
  int? lowest;
  DateTime? lowestDate;
  DateTime? firstLow;
  final days = <DayProjection>[];
  for (
    var date = from;
    !date.isAfter(through);
    date = addCalendarDays(date, 1)
  ) {
    final anchor = anchorMap[_key(date)];
    final rawDayEvents = [...?byDay[_key(date)]];
    final dayEvents = anchor == null
        ? rawDayEvents
        : _eventsForAnchorDay(rawDayEvents, anchor, debts);
    if (anchor == null) {
      if (balance != null) {
        for (final event in dayEvents) {
          balance = balance! + event.amountCents;
        }
      }
    } else {
      final afterAnchor = anchor.isBankCorrection
          ? dayEvents
                .where((event) => _eventIsAfterBankAnchor(event, anchor))
                .toList()
          : const <MoneyEvent>[];
      final beforeAnchor = anchor.isBankCorrection
          ? dayEvents
                .where((event) => !_eventIsAfterBankAnchor(event, anchor))
                .toList()
          : dayEvents;
      if (balance != null) {
        for (final event in beforeAnchor) {
          balance = balance! + event.amountCents;
        }
      }
      final adjustment = balance == null ? 0 : anchor.totalCents - balance;
      dayEvents.add(
        MoneyEvent(
          date,
          anchor.isBankCorrection ? 'Bank balance correction' : 'Balance check',
          adjustment,
          'balance_anchor',
          sourceId: anchor.id,
        ),
      );
      balance = anchor.totalCents;
      for (final event in afterAnchor) {
        balance = balance! + event.amountCents;
      }
    }
    final low = balance != null && balance < thresholdCents;
    if (low && firstLow == null) firstLow = date;
    if (balance != null && (lowest == null || balance < lowest)) {
      lowest = balance;
      lowestDate = date;
    }
    days.add(
      DayProjection(
        date: date,
        closingBalanceCents: balance,
        events: dayEvents,
        lowBalance: low,
      ),
    );
  }

  final upcoming = <MoneyEvent>[];
  for (final d in days) upcoming.addAll(d.events);
  upcoming.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  });

  return ForecastProjection(
    start: from,
    end: through,
    openingBalanceCents: opening,
    closingBalanceCents: balance,
    lowestBalanceCents: lowest,
    lowestBalanceDate: lowestDate,
    firstLowBalanceDate: firstLow,
    thresholdCents: thresholdCents,
    moneyInCents: moneyIn,
    moneyOutCents: moneyOut,
    netMovementCents: moneyIn - moneyOut,
    days: days,
    upcoming: upcoming,
  );
}

int dayAdjustmentCents(DayProjection d) => d.events
    .where((e) => e.kind != 'balance_anchor')
    .fold<int>(0, (sum, e) => sum + e.amountCents);

int? balanceAnchorAdjustmentCents(DayProjection d) {
  final anchors = d.events.where((e) => e.kind == 'balance_anchor').toList();
  if (anchors.isEmpty) return null;
  return anchors.fold<int>(0, (sum, e) => sum + e.amountCents);
}

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _keyForAnchor(BalanceAnchor a) => _key(a.date);
