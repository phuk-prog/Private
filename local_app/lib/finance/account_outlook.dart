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
