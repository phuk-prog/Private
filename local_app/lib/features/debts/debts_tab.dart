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

class _DebtsPage extends StatelessWidget {
  final _Hub hub;
  const _DebtsPage({required this.hub});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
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
    final single = current.length == 1 ? current.single.value : null;
    return _Page(
      title: 'Debts',
      action: 'Add',
      onAction: () =>
          _openPage<void>(context, 'debts/add', _DebtForm(hub: hub)),
      children: [
        if (current.isEmpty)
          _BlocksCard(
            child: _Note(
              plans.isEmpty
                  ? 'Add a loan or card to see when it will be paid off.'
                  : 'You have nothing left to pay.',
            ),
          ),
        for (final e in current)
          _BlocksDebtCard(
            debt: e.key,
            projection: e.value,
            footer: single != null ? null : _summary(e.value),
            onTap: () => _openDebt(context, hub, e.key.id),
          ),
        if (single != null) _DebtFacts(plan: single),
        if (current.isNotEmpty) const _Note(_autoDebtNote),
        if (current.isNotEmpty)
          _BigButton(
            'Record a payment',
            () => _openPage<void>(
              context,
              'debts/record',
              _RecordPaymentForm(hub: hub),
            ),
          ),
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
      ],
    );
  }

  String _summary(DebtPayoffProjection plan) {
    final next = plan.futurePayments.firstOrNull;
    if (next == null) return 'No payments planned';
    final payoff = plan.payoffDate;
    return 'Next ${_shortMoney(next.amountCents)}, ${_onDay(next.date)}. '
        '${payoff == null ? _neverCleared : 'Paid off ${_monthYear(payoff)}.'}';
  }
}

class _DebtFacts extends StatelessWidget {
  final DebtPayoffProjection plan;
  const _DebtFacts({required this.plan});

  @override
  Widget build(BuildContext context) {
    final next = plan.futurePayments.firstOrNull;
    if (next == null) return const _Note('No payments planned.');
    return _BlocksPair([
      _BlocksFact(
        label: 'Next payment',
        value: _dayName(next.date),
        detail: _shortMoney(next.amountCents),
        size: 21,
      ),
      _BlocksFact(
        label: 'Paid off',
        value: plan.payoffDate == null ? 'Never' : _monthYear(plan.payoffDate!),
        detail: plan.payoffDate == null
            ? _neverCleared
            : '${plan.futurePayments.length} to go',
        size: 21,
      ),
    ]);
  }
}
