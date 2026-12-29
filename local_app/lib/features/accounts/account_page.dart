part of '../../main.dart';

/// One account: whether it covers its bills, and what each one leaves.
class _AccountPage extends StatelessWidget {
  final _Hub hub;
  final int id;
  const _AccountPage({required this.hub, required this.id});

  LocalDatabase get store => hub.store;

  FinanceAccount? get _account {
    for (final a in store.balanceAccounts()) {
      if (a.id == id && a.active) return a;
    }
    return null;
  }

  Future<void> _edit(BuildContext context, FinanceAccount account) async {
    await _openPage<void>(
      context,
      'accounts/edit',
      _AccountForm(hub: hub, existing: account),
    );
    if (context.mounted && _account == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final account = _account;
      if (account == null) {
        return const _Page(title: 'Account', children: []);
      }
      final palette = _BlocksPalette.of(context);
      final today = day(DateTime.now());
      final outlooks = _accountOutlooks(store);
      final o = outlooks.where((o) => o.account.id == id).firstOrNull;
      final through = o?.through ?? forecastEndForMonths(today, 1);
      final events = [
        for (final e
            in _allInputs(store)
                .forAccounts({id}, store.financialSnapshot.balanceEntries)
                .forecast(
                  start: today,
                  end: through,
                  thresholdCents: 0,
                  holidays: _holidays(store, today, through),
                )
                .upcoming)
          if (e.kind != 'balance_anchor' &&
              e.amountCents != 0 &&
              e.date.isAfter(today))
            e,
      ];
      var left = o?.balanceTodayCents;
      final rows = <Widget>[];
      for (final e in events) {
        left = left == null ? null : left + e.amountCents;
        rows.add(
          _BlocksPaymentRow(
            leading: _CategoryChip(category: e.category, icon: _eventIcon(e)),
            title: e.name,
            detail: [
              _dayName(e.date),
              if (left != null) 'leaves ${_shortMoney(left)}',
            ].join(', '),
            amount: _shortMoney(e.amountCents, signed: true),
            positive: e.amountCents > 0,
            onTap: () => _openEvent(context, hub, e),
          ),
        );
      }
      return _Page(
        title: account.label,
        bottom: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BigButton(
              'Update balances',
              () => _openPage<void>(
                context,
                'accounts/balances',
                _BalancesPage(hub: hub),
              ),
            ),
            const SizedBox(height: 8),
            _SoftButton('Edit account', () => _edit(context, account)),
          ],
        ),
        children: [
          _BlocksFact(
            label: 'Balance today',
            value: _shortMoney(o?.balanceTodayCents),
            color: palette.hero,
            size: 44,
          ),
          if (o != null && o.isKnown)
            _status(palette, o, suggestMoves(outlooks, today), today)
          else
            const _Note('Enter its balance to see if it covers its bills.'),
          const _Heading('Coming up'),
          if (rows.isEmpty)
            _Note('Nothing in or out up to ${_onDay(through)}.')
          else
            _RowsCard(rows),
        ],
      );
    },
  );

  Widget _status(
    _BlocksPalette palette,
    AccountOutlook o,
    List<AccountMove> moves,
    DateTime today,
  ) {
    final color = o.isShort ? palette.warning : palette.good;
    final ink = moneyReadableForeground(color);
    return _BlocksCard(
      color: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            o.isShort
                ? '${_shortMoney(o.shortByCents)} short from '
                      '${_onDay(o.firstShortDate ?? o.lowestDate!)}'
                : 'Enough for its bills',
            style: _blocksDisplay(20, ink),
          ),
          const SizedBox(height: 4),
          Text(
            o.isShort
                ? moveAdvice(
                    o,
                    moves,
                    today: today,
                    money: _shortMoney,
                    dateText: _shortDay,
                  )
                : 'The lowest it gets is ${_shortMoney(o.lowestCents)}, '
                      '${sameDay(o.lowestDate!, today) ? 'today' : 'on ${_onDay(o.lowestDate!)}'}.',
            style: TextStyle(fontSize: 15, color: ink),
          ),
        ],
      ),
    );
  }
}
