import '../engine.dart';
import '../models.dart';

/// Everything a projection needs, optionally narrowed to chosen accounts.
class FinanceInputs {
  final List<BalanceAnchor> anchors;
  final List<RecurringPayment> recurring;
  final List<OneOffTransaction> oneOffs;
  final List<Debt> debts;
  final List<PaymentOccurrence> occurrences;

  const FinanceInputs({
    required this.anchors,
    required this.recurring,
    required this.oneOffs,
    required this.debts,
    required this.occurrences,
  });

  /// Only the money that goes into or comes out of [accountIds].
  ///
  /// The starting balance is a balance check that covers every chosen account.
  /// A check that misses one is ignored, because a partial total would look
  /// like money had disappeared.
  FinanceInputs forAccounts(
    Set<int> accountIds,
    List<BalanceAccountEntry> entries,
  ) {
    final byDate = <DateTime, Map<int, int>>{};
    for (final entry in entries) {
      final id = entry.accountId;
      if (id == null || !accountIds.contains(id)) continue;
      byDate.putIfAbsent(day(entry.date), () => <int, int>{})[id] =
          entry.amountCents;
    }
    return FinanceInputs(
      anchors: [
        for (final check in byDate.entries)
          if (check.value.length == accountIds.length)
            BalanceAnchor(
              date: check.key,
              totalCents: check.value.values.fold(0, (sum, v) => sum + v),
            ),
      ]..sort((a, b) => a.date.compareTo(b.date)),
      recurring: [
        for (final r in recurring)
          if (accountIds.contains(r.accountId)) r,
      ],
      oneOffs: [
        for (final t in oneOffs)
          if (accountIds.contains(t.accountId)) t,
      ],
      debts: [
        for (final d in debts)
          if (accountIds.contains(d.paymentAccountId)) d,
      ],
      occurrences: [
        for (final o in occurrences)
          if (accountIds.contains(o.accountId)) o,
      ],
    );
  }

  ForecastProjection forecast({
    required DateTime start,
    required DateTime end,
    required int thresholdCents,
    required Set<DateTime> holidays,
  }) => projectForecast(
    start: start,
    end: end,
    asOf: start,
    thresholdCents: thresholdCents,
    anchors: anchors,
    recurring: recurring,
    oneOffs: oneOffs,
    debts: debts,
    paymentOccurrences: occurrences,
    holidays: holidays,
  );
}

/// A group of accounts that can be viewed together: one person or one account.
class AccountScope {
  final String label;
  final Set<int> accountIds;
  const AccountScope(this.label, this.accountIds);

  bool sameAs(AccountScope? other) =>
      other != null &&
      other.accountIds.length == accountIds.length &&
      other.accountIds.containsAll(accountIds);
}

/// Accounts that money can go into or come out of.
List<FinanceAccount> spendingAccounts(Iterable<FinanceAccount> accounts) => [
  for (final a in accounts)
    if (a.active && !a.isLiability && a.id != null) a,
];

/// One entry per person. A person with several accounts also gets one entry
/// for each of them, and accounts without an owner stand alone.
List<AccountScope> accountScopes(Iterable<FinanceAccount> accounts) {
  final byOwner = <String, List<FinanceAccount>>{};
  final names = <String, String>{};
  final unowned = <FinanceAccount>[];
  for (final account in spendingAccounts(accounts)) {
    final owner = account.owner.trim();
    if (owner.isEmpty) {
      unowned.add(account);
      continue;
    }
    names.putIfAbsent(owner.toLowerCase(), () => owner);
    byOwner.putIfAbsent(owner.toLowerCase(), () => []).add(account);
  }
  return [
    for (final person in byOwner.entries) ...[
      AccountScope(names[person.key]!, {for (final a in person.value) a.id!}),
      if (person.value.length > 1)
        for (final a in person.value) AccountScope(a.label, {a.id!}),
    ],
    for (final a in unowned) AccountScope(a.name, {a.id!}),
  ];
}

/// Whether one account can cover its own payments.
class AccountOutlook {
  final FinanceAccount account;
  final int? balanceTodayCents;
  final int? lowestCents;
  final DateTime? lowestDate;
  final DateTime? firstShortDate;
  final int moneyInCents;
  final int moneyOutCents;
  final DateTime through;

  const AccountOutlook({
    required this.account,
    required this.balanceTodayCents,
    required this.lowestCents,
    required this.lowestDate,
    required this.firstShortDate,
    required this.moneyInCents,
    required this.moneyOutCents,
    required this.through,
  });

  bool get isKnown => lowestCents != null;
  bool get isShort => lowestCents != null && lowestCents! < 0;

  /// How much more the account needs so it never goes below zero.
  int get shortByCents => isShort ? -lowestCents! : 0;
}

/// Money to move so an account can pay its bills.
class AccountMove {
  final FinanceAccount from;
  final FinanceAccount to;
  final int cents;

  /// The last day to do it: the day before the account would run short.
  final DateTime by;
  const AccountMove(this.from, this.to, this.cents, this.by);
}

/// Finds money for each account that will run short, soonest first. An account
/// only gives what it does not need for its own bills. Everyday accounts are
/// used before savings, and one account that can cover it all before several.
List<AccountMove> suggestMoves(List<AccountOutlook> outlooks, DateTime today) {
  final spare = {
    for (final o in outlooks)
      if (o.isKnown && o.lowestCents! > 0) o.account: o.lowestCents!,
  };
  final givers = spare.keys.toList();
  final short = [
    for (final o in outlooks)
      if (o.isShort) o,
  ]..sort((a, b) => _shortDate(a).compareTo(_shortDate(b)));
  final out = <AccountMove>[];
  for (final o in short) {
    var need = o.shortByCents;
    int rank(FinanceAccount a) =>
        (spare[a]! >= o.shortByCents ? 0 : 2) + (a.isSavings ? 1 : 0);
    givers.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : spare[b]!.compareTo(spare[a]!);
    });
    var by = addCalendarDays(_shortDate(o), -1);
    if (by.isBefore(day(today))) by = day(today);
    for (final from in givers) {
      final cents = spare[from]! < need ? spare[from]! : need;
      if (cents <= 0) continue;
      out.add(AccountMove(from, o.account, cents, by));
      spare[from] = spare[from]! - cents;
      need -= cents;
      if (need == 0) break;
    }
  }
  return out;
}

DateTime _shortDate(AccountOutlook o) => day(o.firstShortDate ?? o.lowestDate!);

/// What to do about an account that will run short. Says "today" only when
/// [today] is given.
String moveAdvice(
  AccountOutlook outlook,
  List<AccountMove> moves, {
  DateTime? today,
  required String Function(int cents) money,
  required String Function(DateTime date) dateText,
}) {
  final mine = [
    for (final m in moves)
      if (m.to.id == outlook.account.id) m,
  ];
  if (mine.isEmpty) {
    return 'It needs ${money(outlook.shortByCents)} by '
        '${dateText(_shortDate(outlook))}, and no other account has any spare.';
  }
  final found = mine.fold<int>(0, (sum, m) => sum + m.cents);
  final parts = [
    for (final m in mine) '${money(m.cents)} from ${m.from.label}',
  ];
  final by = today != null && sameDay(mine.first.by, today)
      ? 'today'
      : 'by ${dateText(mine.first.by)}';
  final missing = outlook.shortByCents - found;
  return 'Move ${parts.join(' and ')} $by.'
      '${missing > 0 ? ' That still leaves it ${money(missing)} short.' : ''}';
}

AccountOutlook accountOutlook({
  required FinanceAccount account,
  required FinanceInputs inputs,
  required List<BalanceAccountEntry> entries,
  required DateTime today,
  required DateTime through,
  required Set<DateTime> holidays,
}) {
  // A zero threshold makes "low" mean "below zero".
  final forecast = inputs
      .forAccounts({account.id!}, entries)
      .forecast(
        start: today,
        end: through,
        thresholdCents: 0,
        holidays: holidays,
      );
  return AccountOutlook(
    account: account,
    balanceTodayCents: forecast.days.isEmpty
        ? null
        : forecast.days.first.closingBalanceCents,
    lowestCents: forecast.lowestBalanceCents,
    lowestDate: forecast.lowestBalanceDate,
    firstShortDate: forecast.firstLowBalanceDate,
    moneyInCents: forecast.moneyInCents,
    moneyOutCents: forecast.moneyOutCents,
    through: through,
  );
}
