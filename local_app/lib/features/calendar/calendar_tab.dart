part of '../../main.dart';

/// The month, and a look ahead at where the balance is going.
class _CalendarTab extends StatefulWidget {
  final _Hub hub;
  final MonthProjection projection;
  final DateTime selectedMonth;
  final ValueChanged<DateTime> onMonthChanged;
  final FinanceInputs inputs;
  final AccountScope? scope;
  final ValueChanged<AccountScope?> onScope;
  final VoidCallback onModeChanged;
  const _CalendarTab({
    super.key,
    required this.hub,
    required this.projection,
    required this.selectedMonth,
    required this.onMonthChanged,
    required this.inputs,
    required this.scope,
    required this.onScope,
    required this.onModeChanged,
  });

  @override
  State<_CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<_CalendarTab> {
  bool ahead = false;
  DateTime? _selectedDate;
  int _months = 1;
  int _visible = 20;

  LocalDatabase get store => widget.hub.store;

  void showAhead(bool value) {
    if (ahead == value) return;
    setState(() => ahead = value);
    widget.onModeChanged();
  }

  @override
  void didUpdateWidget(covariant _CalendarTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final month = widget.selectedMonth, date = _selectedDate;
    if (date != null &&
        (date.year != month.year || date.month != month.month)) {
      _selectedDate = null;
    }
  }

  DayProjection? get _selectedDay {
    final days = widget.projection.days;
    final wanted = _selectedDate ?? DateTime.now();
    for (final d in days) {
      if (sameDay(d.date, wanted)) return d;
    }
    return days.firstOrNull;
  }

  Future<void> _add() async {
    final saved = await _openPage<DateTime>(
      context,
      'one-off/add',
      _OneOffForm(
        hub: widget.hub,
        date: ahead
            ? day(DateTime.now())
            : calendarDefaultAddDate(
                selectedDay: _selectedDate,
                visibleMonth: widget.selectedMonth,
                today: DateTime.now(),
              ),
        // Adding while looking at one account almost always means that one.
        accountId: widget.scope?.accountIds.length == 1
            ? widget.scope!.accountIds.single
            : null,
      ),
    );
    if (saved == null || !mounted || ahead) return;
    if (saved.year != widget.selectedMonth.year ||
        saved.month != widget.selectedMonth.month) {
      widget.onMonthChanged(DateTime(saved.year, saved.month, 1));
    }
    setState(() => _selectedDate = saved);
  }

  void _openBalances() => _openPage<void>(
    context,
    'accounts/balances',
    _BalancesPage(hub: widget.hub),
  );

  void _goToday() {
    final today = day(DateTime.now());
    setState(() => _selectedDate = today);
    widget.onMonthChanged(DateTime(today.year, today.month, 1));
  }

  ForecastProjection _forecast() {
    final start = day(DateTime.now());
    final end = forecastEndForMonths(start, _months);
    return widget.inputs.forecast(
      start: start,
      end: end,
      thresholdCents: store.lowBalanceThresholdCents,
      holidays: _holidays(store, start, end),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outlooks = _accountOutlooks(store);
    final scopes = accountScopes(store.balanceAccounts());
    final moves = suggestMoves(outlooks, DateTime.now());
    return _TabPage(
      scrollKey: const Key('calendar-page-scroll'),
      title: 'Calendar',
      action: 'Add',
      onAction: _add,
      children: [
        _Segments<bool>(
          options: const {false: 'Month', true: 'Ahead'},
          selected: ahead,
          onChanged: showAhead,
        ),
        if (scopes.length > 1)
          _AccountChips(
            scopes: scopes,
            selected: widget.scope,
            outlooks: outlooks,
            onSelect: widget.onScope,
          ),
        for (final o in outlooks)
          if (o.isShort &&
              (widget.scope == null ||
                  widget.scope!.accountIds.contains(o.account.id)))
            _ShortAccountBanner(
              outlook: o,
              moves: moves,
              onTap: () => widget.onScope(
                AccountScope(o.account.label, {o.account.id!}),
              ),
            ),
        if (ahead)
          _BlocksForecast(
            forecast: _forecast(),
            months: _months,
            visibleCount: _visible,
            onMonths: (m) => setState(() {
              _months = m;
              _visible = 20;
            }),
            onShowMore: () => setState(() => _visible += 40),
            onOpenEvent: (e) => _openEvent(context, widget.hub, e),
            onBalanceCheck: _openBalances,
          )
        else
          _BlocksCalendar(
            projection: widget.projection,
            selectedMonth: widget.selectedMonth,
            selected: _selectedDay,
            onChooseMonth: () async {
              final picked = await _pickMonth(context, widget.selectedMonth);
              if (picked != null) widget.onMonthChanged(picked);
            },
            onMoveMonth: (step) => widget.onMonthChanged(
              DateTime(
                widget.selectedMonth.year,
                widget.selectedMonth.month + step,
                1,
              ),
            ),
            onToday: _goToday,
            onSelectDay: (d) => setState(() => _selectedDate = d.date),
            onOpenEvent: (e) => _openEvent(context, widget.hub, e),
            onBalanceCheck: _openBalances,
            onAhead: () => showAhead(true),
          ),
      ],
    );
  }
}
