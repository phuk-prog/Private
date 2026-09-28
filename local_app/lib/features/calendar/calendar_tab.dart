part of '../../main.dart';

class _CalendarTab extends StatefulWidget {
  final LocalDatabase store;
  final MonthProjection projection;
  final DateTime selectedMonth;
  final ValueChanged<DateTime> onMonthChanged;
  final VoidCallback onChanged;
  final ValueChanged<DateTime> onBalanceCheckRequested;
  final ValueChanged<int?> onRecurringRequested;
  final ValueChanged<int?> onDebtRequested;
  const _CalendarTab({
    required this.store,
    required this.projection,
    required this.selectedMonth,
    required this.onMonthChanged,
    required this.onChanged,
    required this.onBalanceCheckRequested,
    required this.onRecurringRequested,
    required this.onDebtRequested,
  });
  @override
  State<_CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<_CalendarTab> {
  DateTime? selectedDayDate;
  bool showingForecast = false;
  bool showingActivity = false;
  int forecastMonths = 1;
  int _forecastVisibleUpcomingCount = 80;
  DateTime activityMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    1,
  );
  String activitySearch = '';
  String activityFilter = 'all';
  String activityCategory = 'All';
  String activityStatus = 'recorded';
  final TransformationController _calendarTransform =
      TransformationController();
  final Set<int> _calendarPointers = <int>{};
  double _calendarScale = 1.0;
  bool _calendarPageScrollLocked = false;
  bool _flashToday = false;
  static const double _calendarMinScale = 1.0;
  static const double _calendarMaxScale = 2.6;

  @override
  void dispose() {
    _calendarTransform.dispose();
    super.dispose();
  }

  void _syncCalendarPageScrollLock() {
    final locked =
        _calendarPointers.length >= 2 ||
        (_calendarScale > 1.01 && _calendarPointers.isNotEmpty);
    if (locked == _calendarPageScrollLocked || !mounted) return;
    setState(() => _calendarPageScrollLocked = locked);
  }

  void _calendarPointerDown(PointerDownEvent event) {
    _calendarPointers.add(event.pointer);
    _syncCalendarPageScrollLock();
  }

  void _calendarPointerEnd(PointerEvent event) {
    _calendarPointers.remove(event.pointer);
    _syncCalendarPageScrollLock();
  }

  @override
  void didUpdateWidget(covariant _CalendarTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final monthChanged =
        oldWidget.selectedMonth.year != widget.selectedMonth.year ||
        oldWidget.selectedMonth.month != widget.selectedMonth.month;
    final selected = selectedDayDate;
    if (monthChanged &&
        selected != null &&
        (selected.year != widget.selectedMonth.year ||
            selected.month != widget.selectedMonth.month)) {
      selectedDayDate = null;
    }
  }

  void _setCalendarScale(double scale, {bool clearPan = true}) {
    final next = scale.clamp(_calendarMinScale, _calendarMaxScale).toDouble();
    if (clearPan) {
      _calendarTransform.value = Matrix4.diagonal3Values(next, next, 1);
    }
    if ((_calendarScale - next).abs() > 0.001 && mounted) {
      setState(() => _calendarScale = next);
    }
  }

  void _fitCalendar() => _setCalendarScale(1);

  void _resetCalendarView() {
    _calendarTransform.value = Matrix4.identity();
    setState(() {
      _calendarScale = 1;
      selectedDayDate = null;
    });
  }

  void _goToToday() {
    final today = day(DateTime.now());
    _calendarTransform.value = Matrix4.identity();
    setState(() {
      _calendarScale = 1;
      selectedDayDate = today;
      _flashToday = true;
    });
    widget.onMonthChanged(DateTime(today.year, today.month, 1));
    Future<void>.delayed(const Duration(milliseconds: 850), () {
      if (mounted) setState(() => _flashToday = false);
    });
  }

  DayProjection? _selectedDay() {
    if (selectedDayDate != null) {
      for (final d in widget.projection.days)
        if (sameDay(d.date, selectedDayDate!)) return d;
    }
    final now = DateTime.now();
    for (final d in widget.projection.days) if (sameDay(d.date, now)) return d;
    return widget.projection.days.isEmpty ? null : widget.projection.days.first;
  }

  DateTime _defaultAddDate() => calendarDefaultAddDate(
    selectedDay: selectedDayDate,
    visibleMonth: widget.selectedMonth,
    today: DateTime.now(),
  );

  int? _startingBalance(DayProjection d) {
    final i = widget.projection.days.indexWhere((x) => sameDay(x.date, d.date));
    if (i < 0) return null;
    if (i == 0) return widget.projection.openingBalanceCents;
    return widget.projection.days[i - 1].closingBalanceCents;
  }

  BalanceAnchor? _anchorFor(DateTime date) {
    for (final a in widget.store.anchors()) {
      if (sameDay(a.date, date)) return a;
    }
    return null;
  }

  OneOffTransaction? _oneOffForEvent(MoneyEvent e) {
    if (e.kind != 'one_off' || e.sourceId == null) return null;
    for (final tx in widget.store.oneOffs()) {
      if (tx.id == e.sourceId) return tx;
    }
    return null;
  }

  IconData _eventIcon(MoneyEvent e) {
    switch (e.kind) {
      case 'balance_anchor':
        return Icons.tune_rounded;
      case 'debt_repayment':
        return Icons.credit_card_rounded;
      default:
        return _paymentIcon(e.iconKey);
    }
  }

  String _eventStatus(MoneyEvent e) {
    final today = day(DateTime.now());
    switch (e.kind) {
      case 'balance_anchor':
        return e.name == 'Bank balance correction'
            ? 'Bank balance correction • resets the running balance'
            : 'Balance check • resets the running balance';
      case 'debt_repayment':
        return 'Planned debt payment';
      case 'debt_recorded':
        return 'Recorded debt payment';
      case 'debt_extra':
        return 'Recorded extra debt payment';
      case 'one_off':
        final tx = _oneOffForEvent(e);
        if (tx?.isBankTransaction == true)
          return 'Recorded bank transaction • ${e.category}';
        return e.date.isAfter(today)
            ? 'Planned one-off • ${e.category}'
            : 'Recorded one-off • ${e.category}';
      case 'actual_recurring':
        return 'Recorded recurring • ${e.category}';
      default:
        return e.date.isAfter(today)
            ? 'Planned recurring • ${e.category}'
            : 'Scheduled recurring • ${e.category}';
    }
  }

  Future<void> _showBankTransactionDetails(
    OneOffTransaction transaction,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bank transaction'),
        content: Text(
          '${transaction.name}\n'
          '${_dateText(transaction.date)} • ${_money(transaction.amountCents)}\n\n'
          'This transaction came from connected/imported bank data and is '
          'kept read-only so provider timestamps, matching and sync history '
          'cannot be rewritten as a manual transaction.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showBankBalanceDetails(BalanceAnchor anchor) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bank balance correction'),
        content: Text(
          '${_dateText(anchor.date)} • ${_money(anchor.totalCents)}\n\n'
          'This balance came from provider data and is kept read-only. '
          'Create a separate manual balance check if you need to record a '
          'different trusted balance without changing the original bank fact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<bool> _showOneOffEditor({
    required DateTime initialDate,
    String initialDirection = 'out',
    OneOffTransaction? existing,
  }) async {
    if (existing != null && !canMutateCalendarTransaction(existing)) {
      await _showBankTransactionDetails(existing);
      return false;
    }
    final name = TextEditingController(text: existing?.name ?? '');
    final amount = TextEditingController(
      text: existing == null
          ? ''
          : formatFinancialAmount(existing.amountCents.abs()),
    );
    var txDate = existing?.date ?? initialDate;
    var direction = existing?.direction ?? initialDirection;
    var category =
        existing?.category ?? (direction == 'in' ? 'Income' : 'Other');
    var iconKey =
        existing?.iconKey ?? (direction == 'in' ? 'salary' : 'repeat');

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setD) => AlertDialog(
          title: Text(
            existing == null
                ? 'Add one-off transaction'
                : 'Edit one-off transaction',
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: direction,
                    decoration: const InputDecoration(labelText: 'Direction'),
                    items: const [
                      DropdownMenuItem(value: 'in', child: Text('Money in')),
                      DropdownMenuItem(value: 'out', child: Text('Money out')),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setD(() {
                        direction = v;
                        if (direction == 'in' && category == 'Other') {
                          category = 'Income';
                          iconKey = 'salary';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Description'),
                    autofocus: existing == null,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: false,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount $_currencySymbol',
                      helperText:
                          'Enter a positive amount. Money Calendar applies ${direction == 'in' ? '+' : '−'} automatically.',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: category,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                          ),
                          items: [
                            for (final c in _paymentCategories)
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) {
                            if (v != null) setD(() => category = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: iconKey,
                          decoration: const InputDecoration(labelText: 'Icon'),
                          items: [
                            for (final e in _paymentIconLabels.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Row(
                                  children: [
                                    Icon(_paymentIcon(e.key), size: 18),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        e.value,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setD(() => iconKey = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final x = await showDatePicker(
                          context: dialogContext,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                          initialDate: txDate,
                        );
                        if (x != null) setD(() => txDate = x);
                      },
                      icon: const Icon(Icons.calendar_today),
                      label: Text(_dateText(txDate)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(content: Text('Enter a description.')),
                  );
                  return;
                }
                final amountResult = parseFinancialAmount(
                  amount.text,
                  allowZero: false,
                );
                if (!amountResult.isValid) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        financialInputErrorText(
                          amountResult.error,
                          fieldName: 'Amount',
                        ),
                      ),
                    ),
                  );
                  return;
                }
                final tx = OneOffTransaction(
                  id: existing?.id,
                  date: txDate,
                  name: name.text.trim(),
                  amountCents: signedPaymentAmount(
                    amountResult.minorUnits!,
                    direction,
                  ),
                  direction: direction,
                  category: category,
                  iconKey: iconKey,
                  sourceType: existing?.sourceType ?? 'manual',
                  accountId: existing?.accountId,
                  externalReference: existing?.externalReference,
                  matchState: existing?.matchState ?? 'not_applicable',
                  matchedRecurringPaymentId:
                      existing?.matchedRecurringPaymentId,
                  matchedScheduledDate: existing?.matchedScheduledDate,
                );
                if (existing == null)
                  widget.store.addOneOff(tx);
                else
                  widget.store.updateOneOff(tx);
                Navigator.pop(dialogContext, true);
              },
              child: Text(existing == null ? 'Add' : 'Save'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    amount.dispose();
    if (saved == true) {
      selectedDayDate = txDate;
      widget.onChanged();
      if (mounted) setState(() {});
      return true;
    }
    return false;
  }

  Future<void> _deleteOneOff(OneOffTransaction tx) async {
    if (!canMutateCalendarTransaction(tx)) {
      await _showBankTransactionDetails(tx);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${tx.name}?'),
        content: const Text(
          'This removes the one-off transaction from the Calendar calculation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || tx.id == null) return;
    widget.store.deleteOneOff(tx.id!);
    widget.onChanged();
    if (mounted) setState(() {});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Transaction deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            widget.store.addOneOff(
              OneOffTransaction(
                date: tx.date,
                name: tx.name,
                amountCents: tx.amountCents,
                direction: tx.direction,
                category: tx.category,
                iconKey: tx.iconKey,
                sourceType: tx.sourceType,
                accountId: tx.accountId,
                externalReference: tx.externalReference,
                matchState: tx.matchState,
                matchedRecurringPaymentId: tx.matchedRecurringPaymentId,
                matchedScheduledDate: tx.matchedScheduledDate,
              ),
            );
            widget.onChanged();
            if (mounted) setState(() {});
          },
        ),
      ),
    );
  }

  ForecastProjection _forecastProjection() {
    final start = day(DateTime.now());
    final end = forecastEndForMonths(start, forecastMonths);
    return projectForecast(
      start: start,
      end: end,
      thresholdCents: widget.store.lowBalanceThresholdCents,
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
    );
  }

  Future<void> _openForecastSource(MoneyEvent e) async {
    if (e.kind == 'balance_anchor') {
      widget.onBalanceCheckRequested(e.date);
      return;
    }
    if (e.kind == 'one_off') {
      final tx = _oneOffForEvent(e);
      if (tx != null) {
        await _showOneOffEditor(initialDate: tx.date, existing: tx);
      }
      return;
    }
    if (e.kind == 'debt_repayment' ||
        e.kind == 'debt_recorded' ||
        e.kind == 'debt_extra') {
      widget.onDebtRequested(e.sourceId);
      return;
    }
    if (e.kind == 'recurring' || e.kind == 'actual_recurring') {
      final sourceId = e.sourceId;
      if (sourceId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'This is preserved recurring history. The original recurring rule is no longer available to edit.',
              ),
            ),
          );
        }
        return;
      }
      widget.onRecurringRequested(sourceId);
      return;
    }
  }

  String _forecastRangeLabel() {
    if (forecastMonths == 1) return 'Next month';
    return 'Next $forecastMonths months';
  }

  Widget _forecastModeSwitch() {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final switchRadius = layout.id == 0
        ? 14.0
        : layout.buttonRadius.clamp(2.0, 24.0).toDouble();

    Widget modeButton({
      required bool selected,
      required VoidCallback onPressed,
      required IconData icon,
      required String label,
    }) {
      final child = selected
          ? FilledButton.tonalIcon(
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
            )
          : OutlinedButton.icon(
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
            );
      return child;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Container(
        padding: EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(switchRadius),
          border: Border.all(color: colors.border),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scaledLabelHeight = MediaQuery.textScalerOf(
              context,
            ).scale(14);
            final stack =
                constraints.maxWidth < 390 || scaledLabelHeight > 17.5;
            final calendarButton = modeButton(
              selected: !showingForecast && !showingActivity,
              onPressed: () => setState(() {
                showingForecast = false;
                showingActivity = false;
              }),
              icon: Icons.calendar_month_rounded,
              label: 'Calendar',
            );
            final forecastButton = modeButton(
              selected: showingForecast,
              onPressed: () => setState(() {
                showingForecast = true;
                showingActivity = false;
              }),
              icon: Icons.show_chart_rounded,
              label: 'Forecast',
            );
            final activityButton = modeButton(
              selected: showingActivity,
              onPressed: () => setState(() {
                showingActivity = true;
                showingForecast = false;
              }),
              icon: Icons.history_rounded,
              label: 'Activity',
            );

            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  calendarButton,
                  const SizedBox(height: 5),
                  forecastButton,
                  const SizedBox(height: 5),
                  activityButton,
                ],
              );
            }

            return Row(
              children: [
                Expanded(child: calendarButton),
                const SizedBox(width: 5),
                Expanded(child: forecastButton),
                const SizedBox(width: 5),
                Expanded(child: activityButton),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _forecast(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);

    final forecast = _forecastProjection();
    final upcoming = forecast.upcoming;
    final visible = upcoming.take(_forecastVisibleUpcomingCount).toList();
    final todayBalance = forecast.days.isEmpty
        ? forecast.openingBalanceCents
        : forecast.days.first.closingBalanceCents;
    final firstLow = forecast.firstLowBalanceDate;
    final projectedBalances = <int>[
      for (final d in forecast.days)
        if (d.closingBalanceCents != null) d.closingBalanceCents!,
    ];
    int? projectedMin;
    int? projectedMax;
    for (final value in projectedBalances) {
      projectedMin = projectedMin == null || value < projectedMin
          ? value
          : projectedMin;
      projectedMax = projectedMax == null || value > projectedMax
          ? value
          : projectedMax;
    }
    final resetCount = forecast.days
        .where((d) => d.events.any((e) => e.kind == 'balance_anchor'))
        .length;
    final hasProjection = projectedBalances.isNotEmpty;
    return ListView(
      padding: EdgeInsets.fromLTRB(10, 10, 10, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _forecastRangeLabel(),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
            Wrap(
              spacing: 5,
              children: [
                for (final m in [1, 3, 6, 12])
                  ChoiceChip(
                    label: Text(m == 1 ? '1M' : '${m}M'),
                    selected: forecastMonths == m,
                    onSelected: (_) => setState(() {
                      forecastMonths = m;
                      _forecastVisibleUpcomingCount = 80;
                    }),
                  ),
              ],
            ),
          ],
        ),
        SizedBox(height: 10),
        Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Today's projected closing balance",
                  style: TextStyle(
                    color: colors.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  _money(todayBalance),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'Projected close ${_dateText(forecast.end)}: ${_money(forecast.closingBalanceCents)}',
                  style: TextStyle(color: colors.muted),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ForecastMetricCard(
              label: 'Money in',
              value: _money(forecast.moneyInCents),
              icon: Icons.south_west_rounded,
              positive: true,
            ),
            _ForecastMetricCard(
              label: 'Money out',
              value: _money(forecast.moneyOutCents),
              icon: Icons.north_east_rounded,
              positive: false,
            ),
            _ForecastMetricCard(
              label: 'Net movement',
              value:
                  '${forecast.netMovementCents >= 0 ? '+' : ''}${_money(forecast.netMovementCents)}',
              icon: Icons.swap_vert_rounded,
              positive: forecast.netMovementCents >= 0,
            ),
            _ForecastMetricCard(
              label: 'Lowest balance',
              value: _money(forecast.lowestBalanceCents),
              icon: Icons.south_rounded,
              positive:
                  forecast.lowestBalanceCents == null ||
                  forecast.lowestBalanceCents! >= forecast.thresholdCents,
              caption: forecast.lowestBalanceDate == null
                  ? null
                  : _dateText(forecast.lowestBalanceDate!),
            ),
          ],
        ),
        SizedBox(height: 10),
        Container(
          padding: EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: !hasProjection
                ? colors.secondary.withValues(alpha: 0.09)
                : (firstLow == null
                      ? colors.positive.withValues(alpha: 0.09)
                      : colors.negative.withValues(alpha: 0.11)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: !hasProjection
                  ? colors.secondary
                  : (firstLow == null ? colors.positive : colors.negative),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                !hasProjection
                    ? Icons.account_balance_wallet_outlined
                    : (firstLow == null
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded),
                color: !hasProjection
                    ? colors.secondary
                    : (firstLow == null ? colors.positive : colors.negative),
              ),
              SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !hasProjection
                          ? 'Balance check needed'
                          : (firstLow == null
                                ? 'No projected low-balance date'
                                : 'Projected low balance'),
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 2),
                    Text(
                      !hasProjection
                          ? 'Add a balance check so Money Calendar has a trusted starting point for the forecast.'
                          : (firstLow == null
                                ? 'Balance stays at or above ${_money(forecast.thresholdCents)} through ${_dateText(forecast.end)}.'
                                : 'First below ${_money(forecast.thresholdCents)}: ${_dateText(firstLow)}.'),
                      style: TextStyle(color: colors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 10),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, 14, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Balance forecast',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 2),
                Text(
                  hasProjection
                      ? 'Projected range ${_money(projectedMin)} to ${_money(projectedMax)} • '
                            'low-balance threshold ${_money(forecast.thresholdCents)} • '
                            '$resetCount balance-check ${resetCount == 1 ? 'reset' : 'resets'}.'
                      : 'Add a balance check to start forecasting.',
                  style: TextStyle(color: colors.muted),
                ),
                SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    const Chip(
                      avatar: Icon(Icons.show_chart_rounded, size: 17),
                      label: Text('Projected closing balance'),
                    ),
                    Chip(
                      avatar: const Icon(
                        Icons.horizontal_rule_rounded,
                        size: 17,
                      ),
                      label: Text(
                        'Threshold ${_money(forecast.thresholdCents)}',
                      ),
                    ),
                    const Chip(
                      avatar: Icon(Icons.tune_rounded, size: 17),
                      label: Text('Balance-check reset marker'),
                    ),
                  ],
                ),
                SizedBox(height: 12),
                SizedBox(
                  height: 220,
                  child: _ForecastBalanceChart(projection: forecast),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Upcoming',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      '${upcoming.length}',
                      style: TextStyle(
                        color: colors.muted,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 3),
                Text(
                  'Tap an item to open its source.',
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
                if (visible.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No scheduled movements in this period.',
                        style: TextStyle(color: colors.muted),
                      ),
                    ),
                  )
                else
                  for (final e in visible)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: () => _openForecastSource(e),
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color:
                              (e.kind == 'balance_anchor'
                                      ? colors.secondary
                                      : (e.amountCents >= 0
                                            ? colors.positive
                                            : colors.negative))
                                  .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          e.kind == 'balance_anchor'
                              ? Icons.tune_rounded
                              : _eventIcon(e),
                          size: 20,
                          color: e.kind == 'balance_anchor'
                              ? colors.secondary
                              : (e.amountCents >= 0
                                    ? colors.positive
                                    : colors.negative),
                        ),
                      ),
                      title: Text(
                        e.name,
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${_dateText(e.date)} • ${_eventStatus(e)}',
                        style: TextStyle(color: colors.muted, fontSize: 11),
                      ),
                      trailing: e.kind == 'balance_anchor'
                          ? Text(
                              'RESET',
                              style: TextStyle(
                                color: colors.secondary,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            )
                          : Text(
                              '${e.amountCents >= 0 ? '+' : ''}${_money(e.amountCents)}',
                              style: TextStyle(
                                color: e.amountCents >= 0
                                    ? colors.positive
                                    : colors.negative,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                    ),
                if (upcoming.length > visible.length)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _forecastVisibleUpcomingCount += 80;
                      }),
                      icon: const Icon(Icons.expand_more),
                      label: Text(
                        'Show next ${(upcoming.length - visible.length) > 80 ? 80 : (upcoming.length - visible.length)} '
                        'of ${upcoming.length - visible.length} remaining',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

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

  Future<void> _showBalanceCorrectionEditor(BalanceAnchor anchor) async {
    if (!canMutateCalendarBalanceAnchor(anchor)) {
      await _showBankBalanceDetails(anchor);
      return;
    }
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final correctionRadius = layout.id == 0
        ? 12.0
        : layout.radius.clamp(4.0, 28.0).toDouble();

    final entries = widget.store.accountEntriesForDate(anchor.date);
    final controllers = <TextEditingController>[
      for (final entry in entries)
        TextEditingController(
          text: formatFinancialAmount(entry.amountCents.abs()),
        ),
    ];
    final legacy = entries.isEmpty
        ? TextEditingController(
            text: formatFinancialAmount(anchor.totalCents.abs()),
          )
        : null;
    var editDate = anchor.date;

    int? centsFor(int index) {
      final result = parseFinancialAmount(controllers[index].text);
      final cents = result.minorUnits;
      if (cents == null) return null;
      return entries[index].isLiability ? -cents : cents;
    }

    int currentCash() {
      if (entries.isEmpty) {
        return parseFinancialAmount(legacy!.text).minorUnits ?? 0;
      }
      var total = 0;
      for (var i = 0; i < entries.length; i++) {
        final value = centsFor(i);
        if (value != null && !entries[i].isLiability) total += value;
      }
      return total;
    }

    int currentLiabilities() {
      var total = 0;
      for (var i = 0; i < entries.length; i++) {
        final value = centsFor(i);
        if (value != null && entries[i].isLiability) total += value.abs();
      }
      return total;
    }

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setD) => AlertDialog(
          title: Text('Balance correction'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: dialogContext,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                        initialDate: editDate,
                      );
                      if (picked != null) setD(() => editDate = picked);
                    },
                    icon: Icon(Icons.calendar_today),
                    label: Text(_dateText(editDate)),
                  ),
                  SizedBox(height: 10),
                  if (entries.isEmpty) ...[
                    Text(
                      'This older correction has no stored account breakdown.',
                      style: TextStyle(color: colors.muted, fontSize: 11),
                    ),
                    SizedBox(height: 8),
                    TextField(
                      controller: legacy,
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: true,
                        signed: false,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Available cash $_currencySymbol',
                      ),
                      onChanged: (_) => setD(() {}),
                    ),
                  ] else ...[
                    for (var i = 0; i < entries.length; i++)
                      Padding(
                        padding: EdgeInsets.only(bottom: 9),
                        child: TextField(
                          controller: controllers[i],
                          keyboardType: TextInputType.numberWithOptions(
                            decimal: true,
                            signed: false,
                          ),
                          decoration: InputDecoration(
                            labelText: entries[i].accountName,
                            helperText: entries[i].isLiability
                                ? 'Liability — enter amount owed as a positive number'
                                : 'Available cash',
                          ),
                          onChanged: (_) => setD(() {}),
                        ),
                      ),
                    Container(
                      padding: EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: colors.surfaceAlt,
                        borderRadius: BorderRadius.circular(correctionRadius),
                        border: Border.all(color: colors.border),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text('Available cash')),
                              Text(
                                _money(currentCash()),
                                style: TextStyle(
                                  color: colors.positive,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(child: Text('Liabilities')),
                              Text(
                                _money(currentLiabilities()),
                                style: TextStyle(
                                  color: colors.negative,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                          Divider(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Net position',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                              _moneyValue(
                                context,
                                currentCash() - currentLiabilities(),
                                positiveGreen: true,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: 10),
                  Text(
                    'Saving or deleting this correction immediately recalculates every later Calendar and Forecast balance.',
                    style: TextStyle(color: colors.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: dialogContext,
                  builder: (confirmContext) => AlertDialog(
                    title: Text('Delete balance correction?'),
                    content: Text(
                      'Delete the correction on ${_dateText(anchor.date)}? Later projections will recalculate from the previous valid balance check.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(confirmContext, false),
                        child: Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(confirmContext, true),
                        child: Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  widget.store.deleteBalanceCheck(anchor.date);
                  if (dialogContext.mounted)
                    Navigator.pop(dialogContext, 'deleted');
                }
              },
              child: Text('Delete'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                int? legacyTotal;
                if (entries.isEmpty) {
                  final result = parseFinancialAmount(legacy!.text);
                  if (!result.isValid) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(
                        content: Text(
                          financialInputErrorText(
                            result.error,
                            fieldName: 'Available cash',
                          ),
                        ),
                      ),
                    );
                    return;
                  }
                  legacyTotal = result.minorUnits;
                } else {
                  for (var i = 0; i < entries.length; i++) {
                    if (centsFor(i) == null) {
                      final result = parseFinancialAmount(controllers[i].text);
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(
                          content: Text(
                            financialInputErrorText(
                              result.error,
                              fieldName: entries[i].accountName,
                            ),
                          ),
                        ),
                      );
                      return;
                    }
                  }
                }

                if (!sameDay(editDate, anchor.date) &&
                    widget.store.hasAnchorOn(editDate)) {
                  final replace = await showDialog<bool>(
                    context: dialogContext,
                    builder: (confirmContext) => AlertDialog(
                      title: Text('Replace balance correction?'),
                      content: Text(
                        'A balance correction already exists on ${_dateText(editDate)}. Replace it with this one?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(confirmContext, false),
                          child: Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(confirmContext, true),
                          child: Text('Replace'),
                        ),
                      ],
                    ),
                  );
                  if (replace != true) return;
                }

                final updated = <BalanceAccountEntry>[
                  for (var i = 0; i < entries.length; i++)
                    BalanceAccountEntry(
                      accountId: entries[i].accountId,
                      date: editDate,
                      accountType: entries[i].accountType,
                      accountName: entries[i].accountName,
                      accountKind: entries[i].accountKind,
                      amountCents: centsFor(i)!,
                    ),
                ];
                widget.store.replaceBalanceCheck(
                  anchor.date,
                  editDate,
                  updated,
                  legacyTotalCents: legacyTotal,
                );
                if (dialogContext.mounted)
                  Navigator.pop(dialogContext, 'saved');
              },
              child: Text('Save'),
            ),
          ],
        ),
      ),
    );

    for (final c in controllers) c.dispose();
    legacy?.dispose();
    if (result == 'saved' || result == 'deleted') {
      widget.onChanged();
      if (mounted) setState(() {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result == 'deleted'
                ? 'Balance correction deleted'
                : 'Balance correction updated',
          ),
        ),
      );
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

  Future<void> _showDayQuickMenu(DayProjection d, {required bool wide}) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.north_east_rounded),
                ),
                title: const Text('Money out'),
                subtitle: Text('One-off expense on ${_dateText(d.date)}'),
                onTap: () => Navigator.pop(sheetContext, 'out'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.south_west_rounded),
                ),
                title: const Text('Money in'),
                subtitle: Text('One-off income on ${_dateText(d.date)}'),
                onTap: () => Navigator.pop(sheetContext, 'in'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.account_balance_wallet_rounded),
                ),
                title: const Text('Balance check'),
                subtitle: Text('Set the real balance for ${_dateText(d.date)}'),
                onTap: () => Navigator.pop(sheetContext, 'balance'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.open_in_full_rounded),
                ),
                title: const Text('Open day'),
                subtitle: const Text('View the full day breakdown'),
                onTap: () => Navigator.pop(sheetContext, 'open'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == 'in' || action == 'out') {
      await _showOneOffEditor(initialDate: d.date, initialDirection: action!);
    } else if (action == 'balance') {
      widget.onBalanceCheckRequested(d.date);
    } else if (action == 'open') {
      setState(() => selectedDayDate = d.date);
      if (!wide) await _showDayDialog(d);
    }
  }

  Future<void> _showAddMenu(DateTime date) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.north_east_rounded),
                ),
                title: const Text('Money out'),
                subtitle: Text('One-off expense on ${_dateText(date)}'),
                onTap: () => Navigator.pop(sheetContext, 'out'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.south_west_rounded),
                ),
                title: const Text('Money in'),
                subtitle: Text('One-off income on ${_dateText(date)}'),
                onTap: () => Navigator.pop(sheetContext, 'in'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.account_balance_wallet_rounded),
                ),
                title: const Text('Balance check'),
                subtitle: Text('Set the real balance for ${_dateText(date)}'),
                onTap: () => Navigator.pop(sheetContext, 'balance'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == 'in' || action == 'out') {
      await _showOneOffEditor(initialDate: date, initialDirection: action!);
    } else if (action == 'balance') {
      widget.onBalanceCheckRequested(date);
    }
  }

  Widget _dayDetails(
    BuildContext context,
    DayProjection d, {
    VoidCallback? onContentChanged,
  }) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final detailRadius = layout.id == 0
        ? 14.0
        : layout.radius.clamp(4.0, 28.0).toDouble();
    final start = _startingBalance(d);
    final end = d.closingBalanceCents;
    final movement = dayAdjustmentCents(d);
    final anchorAdjustment = balanceAnchorAdjustmentCents(d);
    final anchor = _anchorFor(d.date);
    return Padding(
      padding: EdgeInsets.all(4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _dateText(d.date),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(
                tooltip: 'Add transaction',
                onPressed: () async {
                  await _showAddMenu(d.date);
                  onContentChanged?.call();
                },
                icon: Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          SizedBox(height: 8),
          Container(
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceAlt,
              borderRadius: BorderRadius.circular(detailRadius),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Icon(Icons.play_arrow_rounded, color: colors.muted),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Starting balance',
                    style: TextStyle(
                      color: colors.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _money(start),
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 10),
          if (d.events.where((e) => e.kind != 'balance_anchor').isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No payments or one-off adjustments on this day.',
                style: TextStyle(color: colors.muted),
              ),
            )
          else ...[
            Text(
              'Payments & adjustments',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 4),
            for (final e in d.events.where((e) => e.kind != 'balance_anchor'))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color:
                        (e.amountCents >= 0 ? colors.positive : colors.negative)
                            .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _eventIcon(e),
                    size: 20,
                    color: e.amountCents >= 0
                        ? colors.positive
                        : colors.negative,
                  ),
                ),
                title: Text(
                  e.name,
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _eventStatus(e),
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${e.amountCents >= 0 ? '+' : ''}${_money(e.amountCents)}',
                      style: TextStyle(
                        color: e.amountCents >= 0
                            ? colors.positive
                            : colors.negative,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (e.kind == 'one_off') ...[
                      SizedBox(width: 2),
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        tooltip: 'Transaction actions',
                        onSelected: (v) async {
                          final tx = _oneOffForEvent(e);
                          if (tx == null) return;
                          if (v == 'edit') {
                            await _showOneOffEditor(
                              initialDate: tx.date,
                              existing: tx,
                            );
                          }
                          if (v == 'delete') await _deleteOneOff(tx);
                          onContentChanged?.call();
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
          ],
          Divider(height: 22),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total adjustment',
                  style: TextStyle(
                    color: colors.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${movement >= 0 ? '+' : ''}${_money(movement)}',
                style: TextStyle(
                  color: movement >= 0 ? colors.positive : colors.negative,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          if (anchor != null) ...[
            SizedBox(height: 10),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.secondary.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(detailRadius),
                border: Border.all(
                  color: colors.secondary.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        color: colors.secondary,
                        size: 19,
                      ),
                      SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Balance check resets this day',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Payments above are shown for context. The saved balance check is the source of truth for this date, so they are not counted again after the reset.',
                    style: TextStyle(color: colors.muted, fontSize: 11),
                  ),
                  SizedBox(height: 7),
                  Text(
                    'Saved balance',
                    style: TextStyle(
                      color: colors.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      _money(anchor.totalCents),
                      style: TextStyle(
                        color: colors.secondary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (anchorAdjustment != null) ...[
                    Text(
                      'Reconciliation difference',
                      style: TextStyle(color: colors.muted, fontSize: 11),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '${anchorAdjustment >= 0 ? '+' : ''}${_money(anchorAdjustment)}',
                        style: TextStyle(
                          color: anchorAdjustment >= 0
                              ? colors.positive
                              : colors.negative,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          SizedBox(height: 10),
          Container(
            padding: EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: d.lowBalance
                  ? const Color(0xFFF2C94C).withValues(alpha: 0.11)
                  : colors.positive.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(detailRadius),
              border: Border.all(
                color: d.lowBalance ? const Color(0xFFF2C94C) : colors.positive,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      d.lowBalance
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 20,
                      color: d.lowBalance ? colors.negative : colors.positive,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        d.lowBalance
                            ? 'End-of-day balance • Low balance'
                            : 'End-of-day balance • Above threshold',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _money(end),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: d.lowBalance ? colors.negative : colors.positive,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showDayDialog(DayProjection d) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          var current = d;
          for (final item in widget.projection.days) {
            if (sameDay(item.date, d.date)) {
              current = item;
              break;
            }
          }
          return AlertDialog(
            title: const Text('Day breakdown'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: _dayDetails(
                  context,
                  current,
                  onContentChanged: () => setDialogState(() {}),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _editLowBalanceThreshold() async {
    final controller = TextEditingController(
      text: formatFinancialAmount(widget.store.lowBalanceThresholdCents),
    );
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Low balance threshold'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          decoration: InputDecoration(labelText: 'Amount $_currencySymbol'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final result = parseFinancialAmount(
                controller.text,
                allowNegative: true,
              );
              if (!result.isValid) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      financialInputErrorText(
                        result.error,
                        fieldName: 'Low balance threshold',
                      ),
                    ),
                  ),
                );
                return;
              }
              Navigator.pop(dialogContext, result.minorUnits);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    widget.store.setLowBalanceThresholdCents(value);
    widget.onChanged();
    setState(() {});
  }

  Widget _calendar(BuildContext context, {required bool wide}) {
    final projection = widget.projection, selectedMonth = widget.selectedMonth;
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final panelRadius = (layout.radius + 2).clamp(3.0, 32.0).toDouble();
    var cellRadius = (layout.radius * 0.72).clamp(1.0, 20.0).toDouble();
    if (layout.calendarStructure == MoneyCalendarStructure.ledger)
      cellRadius = 1;
    if (layout.calendarStructure == MoneyCalendarStructure.planner)
      cellRadius = 5;
    if (layout.calendarStructure == MoneyCalendarStructure.minimal)
      cellRadius = 7;
    final totalRadius = (layout.buttonRadius * 0.5).clamp(1.0, 15.0).toDouble();
    final panelColor = layout.glassSurface
        ? colors.surface.withValues(alpha: 0.86)
        : colors.surface;
    final lowWarning = moneyReadableHighlight(
      const Color(0xFFF2C94C),
      colors.surface,
      alternateBackground: colors.surfaceAlt,
    );
    final firstWeekday = DateTime(
      selectedMonth.year,
      selectedMonth.month,
      1,
    ).weekday;
    final now = DateTime.now();
    final todayDate = day(now);
    final currentMonth =
        selectedMonth.year == now.year && selectedMonth.month == now.month;
    final gridItemCount = (firstWeekday - 1) + projection.days.length;
    final gridRows = (gridItemCount / 7).ceil();
    final compactGridAspectRatio =
        layout.calendarStructure == MoneyCalendarStructure.bento
        ? 0.52
        : layout.calendarStructure == MoneyCalendarStructure.planner
        ? 0.55
        : 0.53;
    final gridAspectRatio = wide ? 0.84 : compactGridAspectRatio;
    final content = ListView(
      physics: _calendarPageScrollLocked
          ? const NeverScrollableScrollPhysics()
          : null,
      padding: EdgeInsets.fromLTRB(10, 10, 10, 86),
      children: [
        Container(
          padding: EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: panelColor,
            borderRadius: BorderRadius.circular(panelRadius),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color.lerp(colors.surface, colors.secondary, 0.28)!,
                      Color.lerp(colors.canvas, colors.primary, 0.18)!,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(
                    (layout.buttonRadius + 1).clamp(2.0, 31.0).toDouble(),
                  ),
                  border: Border.all(
                    color: colors.secondary.withValues(alpha: 0.65),
                  ),
                ),
                child: Icon(
                  Icons.account_balance_wallet_rounded,
                  color: colors.positive,
                  size: 28,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Opening balance',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _money(projection.openingBalanceCents),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (projection.openingBalanceCents == null)
                      Text(
                        'No balance entered yet',
                        style: TextStyle(color: colors.muted, fontSize: 10.5),
                      ),
                  ],
                ),
              ),
              if (layout.addPlacement == MoneyAddPlacement.openingCard) ...[
                SizedBox(width: 8),
                Tooltip(
                  message: 'Add',
                  child: IconButton.filled(
                    onPressed: () => _showAddMenu(_defaultAddDate()),
                    icon: Icon(Icons.add_rounded),
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: 9),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            color: panelColor,
            borderRadius: BorderRadius.circular(
              layout.radius.clamp(3.0, 30.0).toDouble(),
            ),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: () => widget.onMonthChanged(
                  DateTime(selectedMonth.year, selectedMonth.month - 1, 1),
                ),
                icon: Icon(Icons.chevron_left, color: colors.muted),
                tooltip: 'Previous month',
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        _monthName(selectedMonth),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    if (currentMonth) ...[
                      SizedBox(width: 7),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.secondary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: colors.secondary.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          'CURRENT',
                          style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w900,
                            color: colors.secondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                onPressed: () => widget.onMonthChanged(
                  DateTime(selectedMonth.year, selectedMonth.month + 1, 1),
                ),
                icon: Icon(Icons.chevron_right, color: colors.muted),
                tooltip: 'Next month',
              ),
              IconButton(
                onPressed: _goToToday,
                icon: Icon(Icons.my_location_rounded, color: colors.secondary),
                tooltip: 'Today',
              ),
              if (layout.addPlacement == MoneyAddPlacement.monthBar)
                IconButton.filledTonal(
                  onPressed: () => _showAddMenu(_defaultAddDate()),
                  icon: Icon(Icons.add_rounded),
                  tooltip: 'Add',
                ),
            ],
          ),
        ),
        SizedBox(height: 8),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: panelColor,
            borderRadius: BorderRadius.circular(
              layout.radius.clamp(3.0, 30.0).toDouble(),
            ),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Zoom out',
                    onPressed: _calendarScale <= _calendarMinScale + 0.01
                        ? null
                        : () => _setCalendarScale(_calendarScale - 0.25),
                    icon: Icon(Icons.remove_rounded),
                  ),
                  SizedBox(
                    width: 54,
                    child: Text(
                      '${(_calendarScale * 100).round()}%',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Zoom in',
                    onPressed: _calendarScale >= _calendarMaxScale - 0.01
                        ? null
                        : () => _setCalendarScale(_calendarScale + 0.25),
                    icon: Icon(Icons.add_rounded),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onSurface,
                    ),
                    onPressed: _fitCalendar,
                    icon: Icon(Icons.fit_screen_rounded, size: 18),
                    label: Text('Fit'),
                  ),
                  SizedBox(width: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onSurface,
                    ),
                    onPressed: _resetCalendarView,
                    icon: Icon(Icons.restart_alt_rounded, size: 18),
                    label: Text('Reset'),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final scaledCellText = MediaQuery.textScalerOf(context).scale(10);
            final largeCalendarText = scaledCellText > 13.5;
            final available = (constraints.maxWidth - (6 * 4))
                .clamp(1.0, double.infinity)
                .toDouble();
            final cellWidth = available / 7;
            final paneAdjustedGridAspectRatio = wide
                ? (cellWidth / 96.0)
                      .clamp(0.50, gridAspectRatio)
                      .toDouble()
                : gridAspectRatio;
            final effectiveGridAspectRatio = largeCalendarText
                ? paneAdjustedGridAspectRatio * 0.68
                : paneAdjustedGridAspectRatio;
            final gridHeight =
                (gridRows * (cellWidth / effectiveGridAspectRatio)) +
                ((gridRows - 1) * 4);
            final weekdayHeight = largeCalendarText ? 42.0 : 34.0;
            final viewportHeight = weekdayHeight + gridHeight;
            return SizedBox(
              height: viewportHeight,
              child: ClipRect(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _calendarPointerDown,
                  onPointerUp: _calendarPointerEnd,
                  onPointerCancel: _calendarPointerEnd,
                  child: InteractiveViewer(
                    transformationController: _calendarTransform,
                    minScale: _calendarMinScale,
                    maxScale: _calendarMaxScale,
                    panEnabled: _calendarScale > 1.01,
                    scaleEnabled: true,
                    constrained: false,
                    boundaryMargin: EdgeInsets.all(70),
                    onInteractionUpdate: (_) {
                      final next = _calendarTransform.value
                          .getMaxScaleOnAxis()
                          .clamp(_calendarMinScale, _calendarMaxScale)
                          .toDouble();
                      if ((next - _calendarScale).abs() > 0.02)
                        setState(() => _calendarScale = next);
                    },
                    onInteractionEnd: (_) {
                      final next = _calendarTransform.value
                          .getMaxScaleOnAxis()
                          .clamp(_calendarMinScale, _calendarMaxScale)
                          .toDouble();
                      if ((next - _calendarScale).abs() > 0.001)
                        setState(() => _calendarScale = next);
                    },
                    child: SizedBox(
                      width: constraints.maxWidth,
                      height: viewportHeight,
                      child: Column(
                        children: [
                          SizedBox(
                            height: weekdayHeight,
                            child: Row(
                              children: [
                                for (final x in [
                                  'Mon',
                                  'Tue',
                                  'Wed',
                                  'Thu',
                                  'Fri',
                                  'Sat',
                                  'Sun',
                                ])
                                  Expanded(
                                    child: Center(
                                      child: Text(
                                        x,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: colors.muted,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: gridHeight,
                            child: GridView.builder(
                              padding: EdgeInsets.zero,
                              physics: NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 7,
                                    childAspectRatio: effectiveGridAspectRatio,
                                    crossAxisSpacing: 4,
                                    mainAxisSpacing: 4,
                                  ),
                              itemCount: gridItemCount,
                              itemBuilder: (context, index) {
                                if (index < firstWeekday - 1)
                                  return SizedBox.shrink();
                                final d =
                                    projection.days[index - (firstWeekday - 1)];
                                final today = sameDay(d.date, todayDate);
                                final future = d.date.isAfter(todayDate);
                                final selected =
                                    selectedDayDate != null &&
                                    sameDay(d.date, selectedDayDate!);
                                final low = d.lowBalance;
                                final movement = dayAdjustmentCents(d);
                                final hasAnchor = _anchorFor(d.date) != null;
                                final events = d.events
                                    .where((e) => e.kind != 'balance_anchor')
                                    .toList();
                                final detailLimit = largeCalendarText
                                    ? 0
                                    : _calendarScale >= 2.0
                                    ? 3
                                    : _calendarScale >= 1.35
                                    ? 1
                                    : 0;
                                final shown = detailLimit == 0
                                    ? const <MoneyEvent>[]
                                    : events.take(detailLimit).toList();
                                final remaining = events.length - shown.length;
                                var plannedCount = 0;
                                var recordedCount = 0;
                                var scheduledCount = 0;
                                for (final event in events) {
                                  final status = _eventStatus(event);
                                  if (status.startsWith('Recorded')) {
                                    recordedCount++;
                                  } else if (status.startsWith('Planned')) {
                                    plannedCount++;
                                  } else {
                                    scheduledCount++;
                                  }
                                }
                                final semantics = StringBuffer()
                                  ..write('${_dateText(d.date)}. ')
                                  ..write(
                                    d.closingBalanceCents == null
                                        ? 'End-of-day balance unknown.'
                                        : 'End-of-day balance ${_money(d.closingBalanceCents)}.',
                                  )
                                  ..write(
                                    ' ${events.length} ${events.length == 1 ? 'event' : 'events'}.',
                                  );
                                if (recordedCount > 0)
                                  semantics.write(' $recordedCount recorded.');
                                if (plannedCount > 0)
                                  semantics.write(' $plannedCount planned.');
                                if (scheduledCount > 0)
                                  semantics.write(
                                    ' $scheduledCount scheduled.',
                                  );
                                if (hasAnchor) {
                                  semantics.write(
                                    ' Balance check recorded; running balance resets here.',
                                  );
                                } else {
                                  semantics.write(
                                    ' Net movement ${movement >= 0 ? '+' : ''}${_money(movement)}.',
                                  );
                                }
                                if (low)
                                  semantics.write(
                                    ' Low balance: below threshold.',
                                  );
                                return Semantics(
                                  container: true,
                                  button: true,
                                  selected: selected,
                                  label: semantics.toString(),
                                  hint:
                                      'Tap to open day details. Long press for quick actions.',
                                  child: InkWell(
                                    key: ValueKey(
                                      'calendar-day-${d.date.year}-${d.date.month}-${d.date.day}',
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      cellRadius,
                                    ),
                                    onTap: () {
                                      setState(() => selectedDayDate = d.date);
                                      if (!wide) _showDayDialog(d);
                                    },
                                    onLongPress: () =>
                                        _showDayQuickMenu(d, wide: wide),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: wide ? 4 : 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: low
                                            ? lowWarning.withValues(alpha: 0.10)
                                            : today && _flashToday
                                            ? colors.secondary.withValues(
                                                alpha: 0.22,
                                              )
                                            : selected
                                            ? colors.secondary.withValues(
                                                alpha: 0.12,
                                              )
                                            : future
                                            ? colors.surfaceAlt.withValues(
                                                alpha: 0.78,
                                              )
                                            : panelColor,
                                        borderRadius: BorderRadius.circular(
                                          cellRadius,
                                        ),
                                        border: Border.all(
                                          color: today || selected
                                              ? colors.secondary
                                              : (low
                                                    ? lowWarning
                                                    : colors.border),
                                          width: today || selected ? 1.8 : 1,
                                        ),
                                        boxShadow: (today || selected)
                                            ? [
                                                BoxShadow(
                                                  color: colors.secondary
                                                      .withValues(alpha: 0.18),
                                                  blurRadius: 7,
                                                ),
                                              ]
                                            : null,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                '${d.date.day}',
                                                style: TextStyle(
                                                  fontSize: wide ? 13 : 11,
                                                  fontWeight: FontWeight.w900,
                                                  color: future && !today
                                                      ? colors.muted
                                                      : colors.onSurface,
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              Expanded(
                                                child: Align(
                                                  alignment:
                                                      Alignment.centerRight,
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    alignment:
                                                        Alignment.centerRight,
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        if (events.isNotEmpty)
                                                          Container(
                                                            padding:
                                                                EdgeInsets.symmetric(
                                                                  horizontal: 4,
                                                                  vertical: 1,
                                                                ),
                                                            decoration: BoxDecoration(
                                                              color: colors
                                                                  .primary
                                                                  .withValues(
                                                                    alpha: 0.12,
                                                                  ),
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    10,
                                                                  ),
                                                            ),
                                                            child: Text(
                                                              '${events.length}',
                                                              style: TextStyle(
                                                                fontSize: 9,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w900,
                                                                color: colors
                                                                    .primary,
                                                              ),
                                                            ),
                                                          ),
                                                        if (hasAnchor) ...[
                                                          SizedBox(width: 3),
                                                          Icon(
                                                            Icons.tune_rounded,
                                                            size: 10,
                                                            color: colors
                                                                .secondary,
                                                          ),
                                                        ],
                                                        if (low) ...[
                                                          SizedBox(width: 3),
                                                          Icon(
                                                            Icons.circle,
                                                            size: 7,
                                                            color: lowWarning,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (shown.isEmpty) ...[
                                            Spacer(),
                                            if (wide)
                                              Text(
                                                'Change',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  color: colors.muted,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            Text(
                                              '${movement >= 0 ? '+' : ''}${_money(movement)}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: wide ? 10.5 : 9,
                                                fontWeight: FontWeight.w900,
                                                color: movement >= 0
                                                    ? colors.positive
                                                    : colors.negative,
                                              ),
                                            ),
                                          ] else ...[
                                            SizedBox(height: 3),
                                            for (final e in shown)
                                              Padding(
                                                padding: EdgeInsets.only(
                                                  bottom: 2,
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      e.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: colors.onSurface,
                                                      ),
                                                    ),
                                                    Text(
                                                      '${e.amountCents >= 0 ? '+' : ''}${_money(e.amountCents)}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color:
                                                            e.amountCents >= 0
                                                            ? colors.positive
                                                            : colors.negative,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            if (remaining > 0)
                                              Text(
                                                '+$remaining more',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  color: colors.muted,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            Spacer(),
                                          ],
                                          SizedBox(height: wide ? 4 : 2),
                                          Container(
                                            width: double.infinity,
                                            padding: EdgeInsets.symmetric(
                                              horizontal: wide ? 5 : 3,
                                              vertical: wide ? 3 : 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.dayTotal,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    totalRadius,
                                                  ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  'EOD',
                                                  style: TextStyle(
                                                    fontSize: wide ? 9.5 : 9,
                                                    height: 1,
                                                    color: colors.onDayTotal,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                SizedBox(height: 2),
                                                Text(
                                                  _money(d.closingBalanceCents),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: wide ? 10.5 : 9,
                                                    height: 1,
                                                    fontWeight: FontWeight.w900,
                                                    color: colors.onDayTotal,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        SizedBox(height: 10),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: lowWarning.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(panelRadius),
            border: Border.all(color: lowWarning.withValues(alpha: 0.75)),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: lowWarning, size: 22),
              SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Low balance threshold',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      'Highlight days below ${_money(widget.store.lowBalanceThresholdCents)}',
                      style: TextStyle(fontSize: 10.5, color: colors.muted),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _editLowBalanceThreshold,
                child: Text('Change'),
              ),
            ],
          ),
        ),
        SizedBox(height: 10),
        Container(
          padding: EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(panelRadius),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: colors.secondary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.stacked_bar_chart_rounded,
                  color: colors.secondary,
                  size: 26,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Closing balance',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface,
                      ),
                    ),
                    if (projection.closingBalanceCents != null)
                      Text(
                        'At ${_dateText(DateTime(selectedMonth.year, selectedMonth.month + 1, 0))}',
                        style: TextStyle(fontSize: 10.5, color: colors.muted),
                      ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 260 : 150),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _money(projection.closingBalanceCents),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color:
                          projection.closingBalanceCents != null &&
                              projection.closingBalanceCents! <
                                  projection.thresholdCents
                          ? colors.negative
                          : colors.positive,
                    ),
                  ),
                ),
              ),
              if (layout.addPlacement == MoneyAddPlacement.closingCard) ...[
                SizedBox(width: 8),
                Tooltip(
                  message: 'Add',
                  child: IconButton.filled(
                    onPressed: () => _showAddMenu(_defaultAddDate()),
                    icon: Icon(Icons.add_rounded),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final floating =
        layout.addPlacement == MoneyAddPlacement.floatingRight ||
        layout.addPlacement == MoneyAddPlacement.floatingCenter;
    return Stack(
      children: [
        Positioned.fill(child: content),
        if (floating)
          Positioned(
            left: layout.addPlacement == MoneyAddPlacement.floatingCenter
                ? 0
                : null,
            right: layout.addPlacement == MoneyAddPlacement.floatingCenter
                ? 0
                : 18,
            bottom: 18,
            child: layout.addPlacement == MoneyAddPlacement.floatingCenter
                ? Center(
                    child: FloatingActionButton(
                      heroTag: wide ? 'calendar_add_wide' : 'calendar_add',
                      tooltip: 'Add',
                      onPressed: () => _showAddMenu(_defaultAddDate()),
                      child: Icon(Icons.add_rounded),
                    ),
                  )
                : FloatingActionButton(
                    heroTag: wide ? 'calendar_add_wide' : 'calendar_add',
                    tooltip: 'Add',
                    onPressed: () => _showAddMenu(_defaultAddDate()),
                    child: Icon(Icons.add_rounded),
                  ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final layout = moneyLayout(widget.store.layoutStyle);
    final landscapeWorkspace = wide && layout.wideFocused;
    Widget body;
    if (showingActivity) {
      body = _activity(context);
    } else if (showingForecast) {
      body = _forecast(context);
    } else if (!wide) {
      body = _calendar(context, wide: false);
    } else {
      final selected = _selectedDay();
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: landscapeWorkspace ? 2 : 3,
            child: _calendar(context, wide: true),
          ),
          SizedBox(
            width: landscapeWorkspace ? 460 : 380,
            child: Card(
              margin: const EdgeInsets.fromLTRB(4, 10, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (landscapeWorkspace)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Pinned day details',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  Expanded(
                    child: selected == null
                        ? Center(
                            child: Text(
                              landscapeWorkspace
                                  ? 'Select a day to keep its details beside the calendar'
                                  : 'Select a day',
                              textAlign: TextAlign.center,
                            ),
                          )
                        : SingleChildScrollView(
                            padding: const EdgeInsets.all(12),
                            child: _dayDetails(context, selected),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        _forecastModeSwitch(),
        Expanded(child: body),
      ],
    );
  }
}
