part of '../../main.dart';

/// The first page: what is safe to spend and what is due.
class _HomeTab extends StatefulWidget {
  final _Hub hub;
  final FinanceInputs inputs;
  final AccountScope? scope;
  final ValueChanged<AccountScope?> onScope;
  final VoidCallback onAhead;
  final VoidCallback onAccounts;
  final VoidCallback onBackups;
  const _HomeTab({
    required this.hub,
    required this.inputs,
    required this.scope,
    required this.onScope,
    required this.onAhead,
    required this.onAccounts,
    required this.onBackups,
  });

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  bool showAll = false;
  bool showRecent = false;

  /// 'all', 'out' or 'in'.
  String show = 'all';

  LocalDatabase get store => widget.hub.store;

  void _open(String name, Widget page) =>
      _openPage<Object>(context, name, page);

  void _openBalances() =>
      _open('accounts/balances', _BalancesPage(hub: widget.hub));

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    final today = day(DateTime.now());
    final from = addCalendarDays(today, -manualReachDays);
    final to = forecastEndForMonths(today, 3);
    final scope = widget.scope;
    final forecast = widget.inputs.forecast(
      start: today,
      end: to,
      thresholdCents: store.lowBalanceThresholdCents,
      holidays: _holidays(store, today, to),
    );
    final savings = _savingsForecast(store, widget.inputs, scope, to);
    final raw = _allInputs(store, ticks: false);
    final bills = buildBills(
      inputs: scope == null
          ? raw
          : raw.forAccounts(
              scope.accountIds,
              store.financialSnapshot.balanceEntries,
            ),
      ticks: store.billTicks(),
      today: today,
      from: from,
      to: to,
      income: true,
      manual: store.manualPayments(),
      holidays: _holidays(store, from, to),
    );
    final safe = safeToSpend(
      forecast,
      keepBack: store.lowBalanceThresholdCents,
      budgets: _budgetsHeld(store, scope),
      savings: savings,
    );
    final balance = forecast.days.firstOrNull?.closingBalanceCents;
    final outlooks = _accountOutlooks(store);
    final moves = suggestMoves(outlooks, today);
    final scopes = accountScopes(store.balanceAccounts());
    final short = outlooks.where((o) => o.isShort).length;
    final duplicates = _storeDuplicates(store).length;
    return _TabPage(
      scrollKey: const Key('blocks-home'),
      title: _shortDay(today),
      action: 'Add',
      onAction: () => _open(
        'one-off/add',
        _OneOffForm(
          hub: widget.hub,
          date: today,
          accountId: scope?.accountIds.length == 1
              ? scope!.accountIds.single
              : null,
        ),
      ),
      children: [
        if (scopes.length > 1)
          _AccountChips(
            scopes: scopes,
            selected: scope,
            outlooks: outlooks,
            onSelect: widget.onScope,
          ),
        for (final o in outlooks)
          if (o.isShort &&
              (scope == null || scope.accountIds.contains(o.account.id)))
            _ShortAccountBanner(
              outlook: o,
              moves: moves,
              onTap: widget.onAccounts,
            ),
        if (safe == null)
          _BlocksCard(
            color: palette.hero,
            onTap: _openBalances,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add your balance',
                  style: _blocksDisplay(26, Colors.white),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Then you can see what is safe to spend.',
                  style: TextStyle(fontSize: 15, color: Colors.white),
                ),
              ],
            ),
          )
        else ...[
          _BlocksCard(
            color: palette.hero,
            onTap: () =>
                _open('safe', _SafePage(hub: widget.hub, scope: scope)),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Safe to spend',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                _FitText(
                  _shortMoney(safe.cents),
                  _blocksDisplay(54, Colors.white),
                ),
                const SizedBox(height: 4),
                for (final line in _safeLines(store, safe))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      line,
                      style: const TextStyle(fontSize: 15, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          if (safe.payday != null) ...[
            _BlocksPair([
              _BlocksFact(
                label: 'Spare before payday',
                value: _shortMoney(safe.beforeCents),
                onTap: widget.onAhead,
              ),
              _BlocksFact(
                label: 'Spare after payday',
                value: _shortMoney(safe.afterCents),
                onTap: widget.onAhead,
              ),
            ]),
          ],
          _BlocksPair([
            _BlocksFact(
              label: 'Balance today',
              value: _shortMoney(balance),
              onTap: _openBalances,
            ),
            if (outlooks.isNotEmpty)
              _BlocksFact(
                label: 'Accounts',
                value: short > 0
                    ? '$short short'
                    : outlooks.any((o) => !o.isKnown)
                    ? 'Not checked'
                    : 'All fine',
                onTap: widget.onAccounts,
              ),
          ]),
        ],
        // Everything above is only as good as the last check.
        if (safe != null && _balanceAge(store) >= balanceCheckDays)
          _BlocksCard(
            onTap: _openBalances,
            child: _prompt(
              palette,
              Icons.fact_check_rounded,
              'Check your balance',
              'You last checked ${_balanceAge(store)} days ago.',
            ),
          ),
        _bills(
          palette,
          today,
          safe?.payday,
          bills: bills,
          forecast: forecast,
          savings: savings,
        ),
        for (final d in _statementsDue(store))
          _BlocksCard(
            onTap: () => _openDebt(context, widget.hub, d.id),
            child: _prompt(
              palette,
              Icons.receipt_long_rounded,
              'Check what you owe on ${d.name}',
              'It includes estimated interest. Your statement has the real '
                  'figure.',
            ),
          ),
        for (final b in _budgets(store))
          if (b.isOver || b.isNearlyGone)
            _BlocksCard(
              onTap: () => _open('budgets', _BudgetsPage(hub: widget.hub)),
              child: _prompt(
                palette,
                Icons.pie_chart_rounded,
                b.isOver
                    ? '${b.category} is ${_shortMoney(-b.leftCents)} over'
                    : '${b.category} budget is nearly gone',
                '${_shortMoney(b.spentCents)} spent of '
                '${_shortMoney(b.limitCents)}, up to '
                '${_onDay(_budgetPeriod(store).period.end)}.',
              ),
            ),
        if (safe != null && _copyDue(store))
          _BlocksCard(
            onTap: widget.onBackups,
            child: _prompt(
              palette,
              Icons.save_alt_rounded,
              store.lastBackupAt == null
                  ? 'Your data is only on this phone'
                  : 'Time to save a new copy',
              'If you lose the phone, you lose it.',
            ),
          ),
        if (duplicates > 0)
          _BlocksCard(
            onTap: () => _open('duplicates', _DuplicatesPage(hub: widget.hub)),
            child: _prompt(
              palette,
              Icons.copy_all_rounded,
              duplicates == 1
                  ? '1 possible duplicate'
                  : '$duplicates possible duplicates',
              'The same money may be counted twice.',
            ),
          ),
        if (!_reminderOptions(store).any && !_phoneCalendarOn(store))
          _BlocksCard(
            onTap: () => _open('reminders', _RemindersPage(hub: widget.hub)),
            child: _prompt(
              palette,
              Icons.notifications_active_rounded,
              'Turn on bill reminders',
              'You can also show bills in your calendar.',
            ),
          ),
      ],
    );
  }

  Widget _prompt(
    _BlocksPalette palette,
    IconData icon,
    String title,
    String detail,
  ) => Row(
    children: [
      Icon(icon, color: palette.ink),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            Text(detail, style: TextStyle(fontSize: 14, color: palette.soft)),
          ],
        ),
      ),
      Icon(Icons.chevron_right_rounded, color: palette.soft),
    ],
  );

  Widget _bills(
    _BlocksPalette palette,
    DateTime today,
    DateTime? payday, {
    required List<BillItem> bills,
    required ForecastProjection forecast,
    required ForecastProjection? savings,
  }) {
    bool wanted(BillItem b) => show == 'all' || (show == 'in') == b.isIncome;
    final earlier = [
      for (final b in bills)
        if (b.listDate.isBefore(today) && wanted(b)) b,
    ];
    final weekAgo = addCalendarDays(today, -7);
    final recent = [
      for (final b in earlier)
        if (b.done && !b.listDate.isBefore(weekAgo)) b,
    ];
    // Manual payments, and debt payments from before the app recorded them.
    final late = [
      for (final b in earlier)
        if (!b.done && (b.manual || !b.listDate.isBefore(weekAgo))) b,
    ];
    final coming = [
      for (final b in bills)
        if (!b.listDate.isBefore(today)) b,
    ];
    // Up to payday, and never less than two weeks.
    var limit = addCalendarDays(today, 14);
    if (payday != null && payday.isAfter(limit)) limit = payday;
    final near = [
      for (final b in coming)
        if (showAll || !b.listDate.isAfter(limit)) b,
    ];
    final shown = [
      for (final b in near)
        if (wanted(b)) b,
    ];
    int total({required bool income}) => near
        .where((b) => !b.done && b.isIncome == income)
        .fold<int>(0, (sum, b) => sum + b.amountCents.abs());
    final saved = <DateTime, int?>{
      for (final d in savings?.days ?? const <DayProjection>[])
        d.date: d.closingBalanceCents,
    };
    final closing = <DateTime, int?>{
      for (final d in forecast.days)
        d.date: d.closingBalanceCents == null
            ? null
            : d.closingBalanceCents! - (saved[d.date] ?? 0),
    };
    final through = forecast.days.isEmpty ? limit : forecast.days.last.date;
    final end = _shortDay(showAll ? through : limit);
    final rows = <Widget>[];
    if (recent.isNotEmpty) {
      rows.add(
        TextButton.icon(
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.zero,
          ),
          onPressed: () => setState(() => showRecent = !showRecent),
          icon: Icon(showRecent ? Icons.expand_less : Icons.expand_more),
          label: Text('Last 7 days, ${recent.length} done'),
        ),
      );
      if (showRecent) rows.addAll([for (final b in recent) _billRow(b, today)]);
    }
    if (late.isNotEmpty) {
      rows
        ..add(_dayHeading(palette, 'Waiting for you to tick', null))
        ..add(
          Text(
            'Tick these once the money has gone.',
            style: TextStyle(fontSize: 13, color: palette.soft),
          ),
        )
        ..addAll([for (final b in late) _billRow(b, today)]);
    }
    DateTime? last;
    for (final b in shown) {
      if (last == null || !sameDay(b.listDate, last)) {
        last = b.listDate;
        rows.add(
          _dayHeading(
            palette,
            sameDay(last, today) ? 'Today' : _shortDay(last),
            closing[day(last)],
          ),
        );
      }
      rows.add(_billRow(b, today));
    }
    return _BlocksCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        key: const Key('home-bills'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Money in and out',
            style: _blocksDisplay(20, palette.ink, weight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            '${_shortMoney(total(income: false))} out and '
            '${_shortMoney(total(income: true))} in to come, up to $end',
            style: TextStyle(fontSize: 14, color: palette.soft),
          ),
          const SizedBox(height: 12),
          _Segments<String>(
            options: const {'all': 'All', 'out': 'Out', 'in': 'In'},
            selected: show,
            onChanged: (v) => setState(() => show = v),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                'Nothing here up to $end.',
                style: TextStyle(fontSize: 15, color: palette.soft),
              ),
            ),
          ...rows,
          if (showAll || near.length < coming.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => showAll = !showAll),
                child: Text(
                  showAll
                      ? 'Show less'
                      : 'Show everything up to ${_shortDay(through)}',
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dayHeading(_BlocksPalette palette, String text, int? balance) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: palette.ink,
              ),
            ),
            if (balance != null)
              Text(
                '${_shortMoney(balance)} left',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: balance < 0 ? palette.negative : palette.soft,
                ),
              ),
          ],
        ),
      );

  Widget _billRow(BillItem b, DateTime today) => _BlocksPaymentRow(
    leading: _CategoryChip(
      category: b.category,
      icon: _paymentIcon(b.iconKey, category: b.category, name: b.name),
    ),
    title: b.name,
    detail: [
      if (b.done)
        '${b.isIncome ? 'Received' : 'Paid'}'
            '${sameDay(b.date, today) ? '' : ' ${_shortDay(b.date)}'}'
      else if (b.date.isBefore(today))
        'Was due ${_shortDay(b.date)}'
      else if (b.isMoved)
        'Moved from ${_shortDay(b.dueDate)}',
      if (b.manual && !b.done) 'Manual',
      ?_accountLabel(store, b.accountId),
    ].join(', '),
    amount: b.isIncome
        ? _shortMoney(b.amountCents, signed: true)
        : _shortMoney(b.amountCents.abs()),
    struck: b.done,
    onTap: () => _openEvent(context, widget.hub, _eventForBill(b)),
    trailing: Checkbox(
      key: ValueKey('tick-${b.key}'),
      semanticLabel: '${b.name} ${b.isIncome ? 'received' : 'paid'}',
      value: b.done,
      // Something ticked early can be unticked. Once its day has come it is
      // done, so the choices are a different date or, for a debt, not paid.
      onChanged: (_) => b.done && !b.manual && !b.dueDate.isAfter(today)
          ? _openEvent(context, widget.hub, _eventForBill(b))
          : _tickBill(widget.hub, b),
    ),
  );
}
