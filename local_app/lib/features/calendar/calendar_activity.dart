part of '../../main.dart';

/// Activity browsing is isolated from Calendar orchestration so activity
/// filtering, summaries and source navigation can evolve independently.
mixin _CalendarActivityModule on State<_CalendarTab> {
  DateTime activityMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    1,
  );
  String activitySearch = '';
  String activityFilter = 'all';
  String activityCategory = 'All';
  String activityStatus = 'recorded';

  IconData _eventIcon(MoneyEvent e);

  OneOffTransaction? _oneOffForEvent(MoneyEvent e);

  Future<bool> _showOneOffEditor({
    required DateTime initialDate,
    OneOffTransaction? existing,
  });

  Future<void> _showBalanceCorrectionEditor(BalanceAnchor anchor);

  List<MoneyEvent> _activityMonthEvents() {
    final start = DateTime(activityMonth.year, activityMonth.month, 1);
    final end = DateTime(activityMonth.year, activityMonth.month + 1, 0);
    return activityEvents(
      start: start,
      end: end,
      asOf: DateTime.now(),
      anchors: widget.store.anchors(),
      recurring: widget.store.recurringPayments(),
      oneOffs: widget.store.oneOffs(),
      debts: widget.store.debts(),
      paymentOccurrences: widget.store.paymentOccurrences(),
      holidays: holidaysForRange(
        start,
        end,
        widget.store.region,
        widget.store.holidays(),
      ),
      includePlannedFuture: activityStatus != 'recorded',
    );
  }

  BalanceAnchor? _activityAnchor(MoneyEvent event) {
    for (final anchor in widget.store.anchors()) {
      if (event.sourceId != null && anchor.id == event.sourceId) return anchor;
      if (sameDay(anchor.date, event.date)) return anchor;
    }
    return null;
  }

  String _activityStatusText(MoneyEvent event) {
    final planned = activityEventIsPlanned(event, DateTime.now());
    switch (event.kind) {
      case 'balance_anchor':
        return planned ? 'Planned balance correction' : 'Balance correction';
      case 'debt_recorded':
        return 'Recorded debt payment';
      case 'debt_extra':
        return 'Recorded extra debt payment';
      case 'debt_repayment':
        return 'Planned debt payment';
      case 'actual_recurring':
        return 'Preserved recurring occurrence';
      case 'recurring':
        return 'Planned recurring • ${event.category}';
      case 'one_off':
        return planned
            ? 'Planned one-off • ${event.category}'
            : 'Entered one-off • ${event.category}';
      default:
        return event.category;
    }
  }

  bool _activityMatches(MoneyEvent event) {
    final planned = activityEventIsPlanned(event, DateTime.now());
    if (activityStatus == 'recorded' && planned) return false;
    if (activityStatus == 'planned' && !planned) return false;
    if (activityCategory != 'All' && event.category != activityCategory)
      return false;

    switch (activityFilter) {
      case 'money_in':
        if (event.kind == 'balance_anchor' || event.amountCents <= 0)
          return false;
        break;
      case 'money_out':
        if (event.kind == 'balance_anchor' || event.amountCents >= 0)
          return false;
        break;
      case 'recurring':
        if (event.kind != 'recurring' && event.kind != 'actual_recurring')
          return false;
        break;
      case 'one_off':
        if (event.kind != 'one_off') return false;
        break;
      case 'debt':
        if (event.kind != 'debt_repayment' &&
            event.kind != 'debt_recorded' &&
            event.kind != 'debt_extra')
          return false;
        break;
      case 'balance':
        if (event.kind != 'balance_anchor') return false;
        break;
    }

    final q = activitySearch.trim().toLowerCase();
    if (q.isEmpty) return true;
    final hay =
        '${event.name} ${event.category} ${_activityStatusText(event)} ${_dateText(event.date)}'
            .toLowerCase();
    return hay.contains(q);
  }

  Future<void> _openActivitySource(MoneyEvent event) async {
    if (event.kind == 'balance_anchor') {
      final anchor = _activityAnchor(event);
      if (anchor != null) await _showBalanceCorrectionEditor(anchor);
      return;
    }
    if (event.kind == 'one_off') {
      final tx = _oneOffForEvent(event);
      if (tx != null)
        await _showOneOffEditor(initialDate: tx.date, existing: tx);
      return;
    }
    if (event.kind == 'debt_repayment' ||
        event.kind == 'debt_recorded' ||
        event.kind == 'debt_extra') {
      widget.onDebtRequested(event.sourceId);
      return;
    }
    if (event.kind == 'recurring' || event.kind == 'actual_recurring') {
      if (event.sourceId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The original recurring rule no longer exists; this historical occurrence is preserved.',
            ),
          ),
        );
        return;
      }
      widget.onRecurringRequested(event.sourceId);
    }
  }

  Widget _activity(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);

    final all = _activityMonthEvents();
    final start = DateTime(activityMonth.year, activityMonth.month, 1);
    final end = DateTime(activityMonth.year, activityMonth.month + 1, 0);
    final recorded = activityEvents(
      start: start,
      end: end,
      asOf: DateTime.now(),
      anchors: widget.store.anchors(),
      recurring: widget.store.recurringPayments(),
      oneOffs: widget.store.oneOffs(),
      debts: widget.store.debts(),
      paymentOccurrences: widget.store.paymentOccurrences(),
      holidays: holidaysForRange(
        start,
        end,
        widget.store.region,
        widget.store.holidays(),
      ),
      includePlannedFuture: false,
    );
    final moneyIn = activityRecordedMoneyInCents(recorded, DateTime.now());
    final moneyOut = activityRecordedMoneyOutCents(recorded, DateTime.now());
    final net = moneyIn - moneyOut;
    final filtered = all.where(_activityMatches).toList()
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : a.name.compareTo(b.name);
      });
    final categoryNames = {
      for (final e in all) e.category,
    }.where((x) => x.trim().isNotEmpty).toList()..sort();
    final categoryOptions = <String>['All', ...categoryNames];
    final selectedCategory = categoryOptions.contains(activityCategory)
        ? activityCategory
        : 'All';

    return ListView(
      padding: EdgeInsets.fromLTRB(10, 10, 10, 28),
      children: [
        if (layout.isColourBlocks)
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 6, 6, 4),
            child: _BlocksHeader('Activity'),
          ),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: () => setState(
                () => activityMonth = DateTime(
                  activityMonth.year,
                  activityMonth.month - 1,
                  1,
                ),
              ),
              icon: Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                _monthName(activityMonth),
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: () => setState(
                () => activityMonth = DateTime(
                  activityMonth.year,
                  activityMonth.month + 1,
                  1,
                ),
              ),
              icon: Icon(Icons.chevron_right),
            ),
          ],
        ),
        SizedBox(height: 8),
        Card(
          child: Padding(
            padding: EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Recorded movement',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 2),
                Text(
                  'Balance corrections and preserved recurring schedule history are shown below but are not counted as recorded income or spending.',
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
                SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ForecastMetricCard(
                      label: 'Money in',
                      value: _money(moneyIn),
                      icon: Icons.south_west_rounded,
                      positive: true,
                    ),
                    _ForecastMetricCard(
                      label: 'Money out',
                      value: _money(moneyOut),
                      icon: Icons.north_east_rounded,
                      positive: false,
                    ),
                    _ForecastMetricCard(
                      label: 'Net movement',
                      value: '${net >= 0 ? '+' : ''}${_money(net)}',
                      icon: Icons.swap_vert_rounded,
                      positive: net >= 0,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 10),
        Card(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Search Activity',
                    hintText: 'Description, category or date',
                  ),
                  onChanged: (v) => setState(() => activitySearch = v),
                ),
                SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: activityStatus,
                        decoration: InputDecoration(labelText: 'Status'),
                        items: const [
                          DropdownMenuItem(
                            value: 'recorded',
                            child: Text('Recorded'),
                          ),
                          DropdownMenuItem(
                            value: 'planned',
                            child: Text('Planned'),
                          ),
                          DropdownMenuItem(
                            value: 'all',
                            child: Text('Recorded + planned'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => activityStatus = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: activityFilter,
                        decoration: InputDecoration(labelText: 'Type'),
                        items: const [
                          DropdownMenuItem(
                            value: 'all',
                            child: Text('All types'),
                          ),
                          DropdownMenuItem(
                            value: 'money_in',
                            child: Text('Money in'),
                          ),
                          DropdownMenuItem(
                            value: 'money_out',
                            child: Text('Money out'),
                          ),
                          DropdownMenuItem(
                            value: 'recurring',
                            child: Text('Recurring'),
                          ),
                          DropdownMenuItem(
                            value: 'one_off',
                            child: Text('One-off'),
                          ),
                          DropdownMenuItem(
                            value: 'debt',
                            child: Text('Debt payments'),
                          ),
                          DropdownMenuItem(
                            value: 'balance',
                            child: Text('Balance corrections'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => activityFilter = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: selectedCategory,
                        decoration: InputDecoration(labelText: 'Category'),
                        items: [
                          for (final c in categoryOptions)
                            DropdownMenuItem(value: c, child: Text(c)),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => activityCategory = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                'Timeline',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
            ),
            Text(
              '${filtered.length} items',
              style: TextStyle(
                color: colors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SizedBox(height: 5),
        if (filtered.isEmpty)
          Card(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 24, horizontal: 14),
              child: Center(
                child: Text(
                  'No Activity items match these filters.',
                  style: TextStyle(color: colors.muted),
                ),
              ),
            ),
          )
        else
          for (final event in filtered)
            Card(
              margin: EdgeInsets.only(bottom: 7),
              child: ListTile(
                onTap: () => _openActivitySource(event),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color:
                        (event.kind == 'balance_anchor'
                                ? colors.secondary
                                : (event.amountCents >= 0
                                      ? colors.positive
                                      : colors.negative))
                            .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    event.kind == 'balance_anchor'
                        ? Icons.tune_rounded
                        : _eventIcon(event),
                    size: 20,
                    color: event.kind == 'balance_anchor'
                        ? colors.secondary
                        : (event.amountCents >= 0
                              ? colors.positive
                              : colors.negative),
                  ),
                ),
                title: Text(
                  event.name,
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${_dateText(event.date)} • ${_activityStatusText(event)}',
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
                trailing: event.kind == 'balance_anchor'
                    ? Builder(
                        builder: (context) {
                          final anchor = _activityAnchor(event);
                          return Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _money(anchor?.totalCents),
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                'AVAILABLE CASH',
                                style: TextStyle(
                                  color: colors.muted,
                                  fontSize: 8,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          );
                        },
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${event.amountCents >= 0 ? '+' : ''}${_money(event.amountCents)}',
                            style: TextStyle(
                              color: event.amountCents >= 0
                                  ? colors.positive
                                  : colors.negative,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            activityEventIsPlanned(event, DateTime.now())
                                ? 'PLANNED'
                                : 'RECORDED',
                            style: TextStyle(
                              color:
                                  activityEventIsPlanned(event, DateTime.now())
                                  ? colors.secondary
                                  : colors.muted,
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
      ],
    );
  }
}
