part of '../../main.dart';

const _debtFrequencies = {
  'weekly': 'Every week',
  'every_2_weeks': 'Every 2 weeks',
  'every_4_weeks': 'Every 4 weeks',
  'monthly': 'Every month',
  'quarterly': 'Every 3 months',
  'yearly': 'Every year',
};

String _monthYear(DateTime d) => '${_monthOnly(d).substring(0, 3)} ${d.year}';

const _autoDebtNote =
    'Your usual payments are recorded for you on the day they are due.';

/// Debts whose balance has been an estimate for over a month.
List<Debt> _statementsDue(LocalDatabase store) {
  final now = DateTime.now();
  return [
    for (final d in store.debts())
      if (d.active && debtOutstandingAt(d, now) > 0)
        if (interestSince(d, now) case final DateTime since
            when calendarDaysBetween(since, day(now)) >= 31)
          d,
  ];
}

const _neverCleared = 'Your payments don’t cover the interest.';

/// A debt linked to an account has its balance entered with the accounts.
bool _debtIsLinked(LocalDatabase store, Debt d) =>
    d.id != null && store.balanceAccounts().any((a) => a.linkedDebtId == d.id);

void _openDebt(BuildContext context, _Hub hub, int? id) {
  if (_debtById(hub.store, id) == null) {
    _say(context, 'This debt has been deleted.');
    return;
  }
  _openPage<void>(context, 'debts/debt', _DebtPage(hub: hub, id: id!));
}

const _debtColour = Color(0xFF8A1C3A);

/// The debts part of the Payments page.
List<Widget> _debtSection(BuildContext context, _Hub hub) {
  final now = DateTime.now();
  final plans = {for (final d in hub.store.debts()) d: projectDebt(d, now)};
  final current = [
    for (final e in plans.entries)
      if (e.key.active && e.value.outstandingCents > 0) e,
  ];
  final paid = plans.keys
      .where((d) => d.active && plans[d]!.outstandingCents == 0)
      .toList();
  final archived = plans.keys.where((d) => !d.active).toList();
  return [
    const _Heading('Debts'),
    if (current.isEmpty) const _Note('You have nothing left to pay.'),
    for (final e in current)
      _BlocksDebtCard(
        debt: e.key,
        projection: e.value,
        footer: _debtSummary(e.value),
        onTap: () => _openDebt(context, hub, e.key.id),
      ),
    if (current.isNotEmpty) ...[
      _SoftButton(
        'Record a debt payment',
        () => _openPage<void>(
          context,
          'debts/record',
          _RecordPaymentForm(hub: hub),
        ),
      ),
      const _Note(_autoDebtNote),
    ],
    if (paid.isNotEmpty || archived.isNotEmpty)
      _Fold(
        title: 'Finished debts',
        detail: [
          if (paid.isNotEmpty) '${paid.length} paid off',
          if (archived.isNotEmpty) '${archived.length} archived',
        ].join(', '),
        children: [
          _RowsCard([
            for (final d in [...paid, ...archived])
              _LinkRow(
                d.name,
                detail: d.active
                    ? 'Paid off, ${_shortMoney(d.originalBalanceCents)}'
                    : 'Archived, ${_shortMoney(plans[d]!.outstandingCents)} left',
                onTap: () => _openDebt(context, hub, d.id),
              ),
          ]),
        ],
      ),
  ];
}

String _debtSummary(DebtPayoffProjection plan) {
  final next = plan.futurePayments.firstOrNull;
  if (next == null) return 'No payments planned';
  final payoff = plan.payoffDate;
  return 'Next ${_shortMoney(next.amountCents)}, ${_onDay(next.date)}. '
      '${payoff == null ? _neverCleared : 'Paid off ${_monthYear(payoff)}.'}';
}
