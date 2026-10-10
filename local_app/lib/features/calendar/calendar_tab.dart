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

class _CalendarTabState extends State<_CalendarTab>
    with _CalendarActivityModule {
  DateTime? selectedDayDate;
  bool showingForecast = false;
  bool showingActivity = false;
  int forecastMonths = 1;
  int _forecastVisibleUpcomingCount = 80;
  final ScrollController _calendarHorizontalController = ScrollController();
  final ScrollController _calendarWeekdayController = ScrollController();
  bool _syncingCalendarHorizontal = false;

  @override
  void initState() {
    super.initState();
    _calendarHorizontalController.addListener(_syncGridToWeekdays);
    _calendarWeekdayController.addListener(_syncWeekdaysToGrid);
  }

  void _syncGridToWeekdays() => _syncCalendarHorizontal(
    _calendarHorizontalController,
    _calendarWeekdayController,
  );

  void _syncWeekdaysToGrid() => _syncCalendarHorizontal(
    _calendarWeekdayController,
    _calendarHorizontalController,
  );

  void _syncCalendarHorizontal(
    ScrollController source,
    ScrollController target,
  ) {
    if (_syncingCalendarHorizontal ||
        !source.hasClients ||
        !target.hasClients) {
      return;
    }
    final targetOffset = source.offset
        .clamp(0.0, target.position.maxScrollExtent)
        .toDouble();
    if ((target.offset - targetOffset).abs() < 0.5) return;
    _syncingCalendarHorizontal = true;
    try {
      target.jumpTo(targetOffset);
    } finally {
      _syncingCalendarHorizontal = false;
    }
  }

  @override
  void dispose() {
    _calendarHorizontalController.removeListener(_syncGridToWeekdays);
    _calendarWeekdayController.removeListener(_syncWeekdaysToGrid);
    _calendarHorizontalController.dispose();
    _calendarWeekdayController.dispose();
    super.dispose();
  }

  void _scheduleCalendarHorizontalPosition({int? weekday}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_calendarHorizontalController.hasClients) return;
      final position = _calendarHorizontalController.position;
      final max = position.maxScrollExtent;
      if (max <= 0) {
        if (position.pixels != 0) position.jumpTo(0);
        return;
      }
      if (weekday == null) {
        position.jumpTo(0);
        return;
      }
      final fraction = ((weekday - 1) / 6).clamp(0.0, 1.0).toDouble();
      _calendarHorizontalController.animateTo(
        max * fraction,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void didUpdateWidget(covariant _CalendarTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final monthChanged =
        oldWidget.selectedMonth.year != widget.selectedMonth.year ||
        oldWidget.selectedMonth.month != widget.selectedMonth.month;
    if (!monthChanged) return;

    final selected = selectedDayDate;
    final selectedStillVisible =
        selected != null &&
        selected.year == widget.selectedMonth.year &&
        selected.month == widget.selectedMonth.month;
    if (!selectedStillVisible) {
      selectedDayDate = null;
      _scheduleCalendarHorizontalPosition();
      return;
    }
    _scheduleCalendarHorizontalPosition(weekday: selected.weekday);
  }

  void _goToToday() {
    final today = day(DateTime.now());
    setState(() => selectedDayDate = today);
    widget.onMonthChanged(DateTime(today.year, today.month, 1));
    _scheduleCalendarHorizontalPosition(weekday: today.weekday);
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

  ForecastProjection _forecastProjection() {
    final start = day(DateTime.now());
    final end = forecastEndForMonths(start, forecastMonths);
    return projectForecast(
      start: start,
      end: end,
      asOf: start,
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

  /// Lets this state's part-file extensions call [setState].
  void _update(VoidCallback fn) => setState(fn);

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
            width: landscapeWorkspace ? 460 : 320,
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
