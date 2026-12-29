part of '../../main.dart';

typedef _SafeNow = ({
  SafeToSpend? safe,
  ForecastProjection forecast,
  int savingsCents,
});

/// The one place every screen gets its safe to spend figure from.
_SafeNow _safeNow(LocalDatabase store, [AccountScope? scope]) {
  final today = day(DateTime.now());
  final to = forecastEndForMonths(today, 3);
  final all = _allInputs(store);
  final inputs = scope == null
      ? all
      : all.forAccounts(
          scope.accountIds,
          store.financialSnapshot.balanceEntries,
        );
  final forecast = inputs.forecast(
    start: today,
    end: to,
    thresholdCents: store.lowBalanceThresholdCents,
    holidays: _holidays(store, today, to),
  );
  final safe = safeToSpend(
    forecast,
    keepBack: store.lowBalanceThresholdCents,
    budgets: _budgetsHeld(store, scope),
    savings: _savingsForecast(store, inputs, scope, to),
  );
  return (
    safe: safe,
    forecast: forecast,
    savingsCents: safe?.savingsCents ?? 0,
  );
}

List<String> _safeLines(LocalDatabase store, SafeToSpend safe) {
  final keep = store.lowBalanceThresholdCents;
  return [
    if (safe.lowestCents < 0)
      'The bills need ${_shortMoney(-safe.lowestCents)} more than you have '
          'by ${_shortDay(safe.lowestDate)}.'
    else if (safe.cents == 0)
      'The bills take you down to ${_shortMoney(safe.lowestCents)} on '
          '${_shortDay(safe.lowestDate)}.'
    else if (safe.heldForLater > 0)
      'You have ${_shortMoney(safe.beforeCents)} spare before payday, but '
          '${_shortMoney(safe.heldForLater)} of it is needed for bills up to '
          '${_shortDay(safe.lowestDate)}.'
    else if (safe.payday != null)
      'Until money comes in on ${_shortDay(safe.payday!)}, after bills.',
    'Counts every bill up to ${_shortDay(safe.through)}'
        '${keep > 0 ? ', keeping ${_shortMoney(keep)} back' : ''}.',
    if (safe.budgetsCents > 0)
      '${_shortMoney(safe.budgetsCents)} is kept for your budgets.',
    if (safe.savingsCents > 0)
      'Your ${_shortMoney(safe.savingsCents)} in savings is not included.',
  ];
}

/// Shows the sum behind safe to spend, down to each bill.
class _SafePage extends StatelessWidget {
  final _Hub hub;
  final AccountScope? scope;
  const _SafePage({required this.hub, this.scope});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final store = hub.store;
    final now = _safeNow(store, scope);
    final safe = now.safe;
    if (safe == null) {
      return const _Page(
        title: 'Safe to spend',
        children: [_Note('Add your balance to see what is safe to spend.')],
      );
    }
    final palette = _BlocksPalette.of(context);
    final today = day(DateTime.now());
    final keep = store.lowBalanceThresholdCents;
    final balance =
        (now.forecast.days.first.closingBalanceCents ?? 0) - now.savingsCents;
    final until = [
      for (final e in now.forecast.upcoming)
        if (e.kind != 'balance_anchor' &&
            e.amountCents != 0 &&
            e.date.isAfter(today) &&
            !e.date.isAfter(safe.lowestDate))
          e,
    ];
    final income = until
        .where((e) => e.amountCents > 0)
        .fold<int>(0, (sum, e) => sum + e.amountCents);
    final out = balance + income - safe.lowestCents;
    final date = _onDay(safe.lowestDate);
    return _Page(
      title: 'Safe to spend',
      children: [
        _BlocksCard(
          color: palette.hero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                scope?.label ?? 'Safe to spend',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              _FitText(
                _shortMoney(safe.cents),
                _blocksDisplay(48, Colors.white),
              ),
              Text(
                _safeLines(store, safe).first,
                style: const TextStyle(fontSize: 15, color: Colors.white),
              ),
            ],
          ),
        ),
        const _Heading('How it’s worked out'),
        _RowsCard([
          _ValueRow(
            'You have today',
            _shortMoney(balance),
            detail: now.savingsCents > 0
                ? 'Not counting ${_shortMoney(now.savingsCents)} in savings'
                : '',
          ),
          if (income > 0)
            _ValueRow(
              'Money in',
              _shortMoney(income, signed: true),
              detail: 'Up to $date',
            ),
          if (out != 0)
            _ValueRow(
              'Money out',
              _shortMoney(-out, signed: true),
              detail: 'Up to $date',
            ),
          _ValueRow(
            'Lowest you get to',
            _shortMoney(safe.lowestCents),
            detail: sameDay(safe.lowestDate, today) ? 'Today' : 'On $date',
          ),
          _ChoiceRow(
            'Kept back',
            keep == 0 ? 'Nothing' : _shortMoney(-keep, signed: true),
            () => _openPage<void>(
              context,
              'safe/keep-back',
              _LimitForm(
                title: 'Kept back',
                label: 'Always keep this much',
                note:
                    'This is also your low balance limit. Days that end below '
                    'it are marked on your calendar.',
                cents: keep,
                allowNegative: true,
                onSave: (cents) {
                  store.setLowBalanceThresholdCents(cents);
                  hub.changed();
                },
              ),
            ),
          ),
          if (safe.budgetsCents > 0)
            _ChoiceRow(
              'Left in budgets',
              _shortMoney(-safe.budgetsCents, signed: true),
              () => _openPage<void>(context, 'budgets', _BudgetsPage(hub: hub)),
            ),
          _ValueRow('Safe to spend', _shortMoney(safe.cents)),
        ]),
        if (scope != null && _budgetsHeld(store, null) > 0)
          const _Note(
            'Budgets are not split between accounts, so they are only taken off '
            'when you look at all your accounts.',
          ),
        if (safe.lowestCents < keep + safe.budgetsCents)
          const _Note(
            'This would be less than nothing, so it is shown as nothing.',
          ),
        if (until.isNotEmpty)
          _Fold(
            title: 'What goes in and out',
            detail: until.length == 1
                ? '1 payment up to $date'
                : '${until.length} payments up to $date',
            children: [
              _RowsCard([
                for (final e in until)
                  _BlocksPaymentRow(
                    leading: _CategoryChip(
                      category: e.category,
                      icon: _eventIcon(e),
                    ),
                    title: e.name,
                    detail: _dayName(e.date),
                    amount: _shortMoney(e.amountCents, signed: true),
                    positive: e.amountCents > 0,
                    onTap: () => _openEvent(context, hub, e),
                  ),
              ]),
            ],
          ),
        _Note(
          'It looks ahead to ${_onDay(safe.through)} and uses the day you have '
          'the least, so money needed for a later bill is not counted as '
          'spare.',
        ),
      ],
    );
  }
}
