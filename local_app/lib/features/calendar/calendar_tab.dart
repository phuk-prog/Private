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
  final ValueChanged<String>? onModeChanged;
  final FinanceInputs inputs;
  final AccountScope? scope;

  /// Opens 'duplicates' or 'reminders'.
  final ValueChanged<String>? onOpenPage;
  final ValueChanged<AccountScope?>? onScope;
  const _CalendarTab({
    super.key,
    required this.store,
    required this.projection,
    required this.selectedMonth,
    required this.onMonthChanged,
    required this.onChanged,
    required this.onBalanceCheckRequested,
    required this.onRecurringRequested,
    required this.onDebtRequested,
    this.onModeChanged,
    required this.inputs,
    this.scope,
    this.onOpenPage,
    this.onScope,
  });
  @override
  State<_CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<_CalendarTab>
    with _CalendarActivityModule {
  DateTime? selectedDayDate;
  bool showingHome = true;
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

  /// Shows 'home', 'calendar', 'forecast' or 'activity'.
  void showMode(String mode) {
    if (!mounted) return;
    setState(() {
      showingHome = mode == 'home';
      showingForecast = mode == 'forecast';
      showingActivity = mode == 'activity';
    });
    widget.onModeChanged?.call(mode);
  }

  void _moveMonth(int step) => widget.onMonthChanged(
    DateTime(widget.selectedMonth.year, widget.selectedMonth.month + step, 1),
  );

  Widget _blocksCalendar() => _BlocksCalendar(
    projection: widget.projection,
    selectedMonth: widget.selectedMonth,
    selected: _selectedDay(),
    eventIcon: _eventIcon,
    eventStatus: _eventStatus,
    onChooseMonth: _showMonthPicker,
    onMoveMonth: _moveMonth,
    onToday: _goToToday,
    onAdd: (date) => _quickAdd(date ?? _defaultAddDate()),
    onSelectDay: (d) => setState(() => selectedDayDate = d.date),
    onDayMenu: (d) => _showDayQuickMenu(d, wide: false),
    onOpenDay: _showDayDialog,
    onOpenEvent: _openPaymentEvent,
    onBalanceCheck: widget.onBalanceCheckRequested,
    onForecast: () => showMode('forecast'),
    accounts: _accountsView(),
  );

  Future<void> _quickAdd(DateTime date) async {
    final only = widget.scope?.accountIds.length == 1
        ? widget.scope!.accountIds.single
        : null;
    if (await _showQuickAdd(
      context,
      widget.store,
      date: date,
      accountId: only,
    )) {
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Saved')));
      }
    }
  }

  Widget _blocksHome() {
    final today = day(DateTime.now());
    final from = addCalendarDays(today, -manualReachDays);
    final to = forecastEndForMonths(today, 3);
    final raw = _allInputs(widget.store, ticks: false);
    final scope = widget.scope;
    return _BlocksHome(
      forecast: _projectForecastFor(3),
      savings: _savingsForecast(widget.store, widget.inputs, scope, to),
      keepBackCents: widget.store.lowBalanceThresholdCents,
      bills: buildBills(
        inputs: scope == null
            ? raw
            : raw.forAccounts(
                scope.accountIds,
                widget.store.financialSnapshot.balanceEntries,
              ),
        ticks: widget.store.billTicks(),
        today: today,
        from: from,
        to: to,
        income: true,
        manual: widget.store.manualPayments(),
        holidays: holidaysForRange(
          from,
          to,
          widget.store.region,
          widget.store.holidays(),
        ),
      ),
      duplicates: _storeDuplicates(widget.store).length,
      remindersOff:
          !_reminderOptions(widget.store).any &&
          !_phoneCalendarOn(widget.store),
      accounts: _accountsView(),
      accountLabel: (id) => _accountLabel(widget.store, id),
      onTick: _tickBill,
      onOpen: (b) => _openPaymentEvent(_eventForBill(b)),
      onAdd: () => _quickAdd(today),
      onCalendar: () => showMode('calendar'),
      onForecast: () => showMode('forecast'),
      onBalanceCheck: () => widget.onBalanceCheckRequested(today),
      onDuplicates: () => widget.onOpenPage?.call('duplicates'),
      onReminders: () => widget.onOpenPage?.call('reminders'),
    );
  }

  void _tickBill(BillItem bill) {
    final today = day(DateTime.now());
    if (bill.kind == 'debt') {
      if (bill.paid) {
        _removeDebtPayment(_debt(bill.sourceId), bill.date);
        // Ticked on another day than it was due, so it goes back.
        if (bill.manual || bill.dueDate.isAfter(today)) {
          widget.store.movePayment('debt', bill.sourceId, bill.dueDate, null);
        }
      } else {
        final debt = _debt(bill.sourceId);
        if (debt == null) return;
        widget.store.moveDebtPayment(
          debt,
          due: bill.dueDate,
          from: bill.date,
          to: bill.manual || bill.date.isAfter(today) ? today : bill.date,
          amountCents: bill.amountCents.abs(),
          now: today,
        );
      }
    } else if (bill.paid) {
      widget.store.untickBill(bill.kind, bill.sourceId, bill.dueDate);
    } else {
      widget.store.tickBill(
        BillTick(
          kind: bill.kind,
          sourceId: bill.sourceId,
          dueDate: bill.dueDate,
          paidOn: today,
        ),
      );
    }
    widget.onChanged();
  }

  MoneyEvent _eventForBill(BillItem b) => MoneyEvent(
    b.date,
    b.name,
    b.amountCents,
    b.kind == 'debt'
        ? (b.paid ? 'debt_recorded' : 'debt_repayment')
        : b.history
        ? 'actual_recurring'
        : b.kind,
    sourceId: b.sourceId,
    scheduledDate: b.isMoved ? b.dueDate : null,
  );

  Future<void> _openPaymentEvent(MoneyEvent e) =>
      e.sourceId != null &&
          const {
            'recurring',
            'actual_recurring',
            'debt_repayment',
            'debt_recorded',
          }.contains(e.kind)
      ? _openPayment(e)
      : _openForecastSource(e);

  Debt? _debt(int? id) {
    for (final d in widget.store.debts()) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Offers to change just this payment's date, or the payment itself.
  Future<void> _openPayment(MoneyEvent e) async {
    final id = e.sourceId!;
    final current = day(e.date);
    final debt = e.kind.startsWith('debt') ? _debt(id) : null;
    var due = e.scheduledDate ?? current;
    if (debt != null && e.scheduledDate == null) {
      for (final m in debt.movedDates.entries) {
        if (sameDay(m.value, current)) due = m.key;
      }
    }
    final moved = !sameDay(due, current);
    final kind = debt != null ? 'debt' : 'recurring';
    final live = e.kind != 'actual_recurring';
    final manual = widget.store.manualPayments();
    final byHand = live && isManualPayment(manual, kind, id, due);
    final isManual = manual.containsKey('$kind|$id');
    final ticked = widget.store.billTicks().any(
      (t) => t.kind == kind && t.sourceId == id && sameDay(t.dueDate, due),
    );
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        Widget option(
          String value,
          IconData icon,
          String title,
          String detail,
        ) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(detail),
          onTap: () => Navigator.pop(sheetContext, value),
        );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    '${e.name}, ${_shortMoney(e.amountCents.abs())}',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  subtitle: Text(
                    moved
                        ? '${_shortDay(current)}, moved from ${_shortDay(due)}'
                        : _shortDay(current),
                  ),
                ),
                option(
                  'move',
                  Icons.edit_calendar_rounded,
                  'Change this date only',
                  'Later payments stay on their usual dates',
                ),
                if (moved && !(byHand && ticked))
                  option(
                    'reset',
                    Icons.undo_rounded,
                    'Put back to ${_shortDay(due)}',
                    'The usual date',
                  ),
                if (e.kind == 'debt_recorded')
                  option(
                    'remove',
                    Icons.money_off_rounded,
                    'It was not paid',
                    'Adds the ${_shortMoney(e.amountCents.abs())} back to the debt',
                  ),
                if (live)
                  option(
                    'mode',
                    isManual
                        ? Icons.event_repeat_rounded
                        : Icons.touch_app_rounded,
                    isManual ? 'Make it automatic' : 'Make it manual',
                    isManual
                        ? 'It is ticked off for you on the day'
                        : 'It waits for you to tick it off each time',
                  ),
                option(
                  'edit',
                  Icons.edit_rounded,
                  debt != null ? 'Open the debt' : 'Edit every payment',
                  'Amount, dates and account',
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    if (choice == 'edit') return _openForecastSource(e);
    void done(String message) {
      widget.onChanged();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }

    if (choice == 'mode') {
      widget.store.setManualPayment(kind, id, !isManual, DateTime.now());
      return done(
        isManual
            ? '${e.name} is now ticked off automatically'
            : '${e.name} now waits for you to tick it off',
      );
    }
    if (choice == 'remove') {
      _removeDebtPayment(debt, current);
      return done('${e.name} payment removed');
    }
    var to = due;
    if (choice == 'move') {
      final first = addCalendarDays(due, -60);
      final last = addCalendarDays(due, 60);
      final picked = await showDatePicker(
        context: context,
        helpText: 'New date for this payment',
        initialDate: current,
        firstDate: current.isBefore(first) ? current : first,
        lastDate: current.isAfter(last) ? current : last,
      );
      if (picked == null || !mounted) return;
      to = day(picked);
    }
    if (debt != null) {
      widget.store.moveDebtPayment(
        debt,
        due: due,
        from: current,
        to: to,
        amountCents: e.amountCents.abs(),
        now: DateTime.now(),
      );
    } else if (e.kind == 'actual_recurring') {
      widget.store.movePastPayment(id, current, to);
    } else if (byHand && choice == 'move' && !to.isAfter(day(DateTime.now()))) {
      // Giving a day that has been means it was paid then.
      widget.store.tickBill(
        BillTick(kind: 'recurring', sourceId: id, dueDate: due, paidOn: to),
      );
    } else {
      // The chosen date replaces the day it was ticked off.
      widget.store
        ..untickBill('recurring', id, due)
        ..movePayment('recurring', id, due, to);
    }
    done('${e.name} is now on ${_shortDay(to)}');
  }

  void _removeDebtPayment(Debt? debt, DateTime date) {
    for (final p in debt?.repayments ?? const <DebtRepayment>[]) {
      if (p.id != null && p.isRecorded && !p.isExtra && sameDay(p.date, date)) {
        widget.store.deleteRepaymentById(p.id!);
        return;
      }
    }
  }

  Widget _blocksForecast() => _BlocksForecast(
    forecast: _forecastProjection(),
    months: forecastMonths,
    visibleCount: _forecastVisibleUpcomingCount,
    eventIcon: _eventIcon,
    onMonths: (m) => setState(() {
      forecastMonths = m;
      _forecastVisibleUpcomingCount = 80;
    }),
    onShowMore: () => setState(() => _forecastVisibleUpcomingCount += 80),
    onOpenEvent: _openPaymentEvent,
    onBalanceCheck: () => widget.onBalanceCheckRequested(day(DateTime.now())),
    accounts: _accountsView(),
  );

  _AccountsView _accountsView() {
    final outlooks = _accountOutlooks(widget.store);
    final moves = suggestMoves(outlooks, DateTime.now());
    final unassigned = _unassignedPayments(widget.store);
    void open(AccountOutlook o) =>
        widget.onScope?.call(AccountScope(o.account.label, {o.account.id!}));
    return _AccountsView(
      chips: outlooks.isEmpty
          ? null
          : _AccountChips(
              scopes: accountScopes(widget.store.balanceAccounts()),
              selected: widget.scope,
              outlooks: outlooks,
              onSelect: (scope) => widget.onScope?.call(scope),
            ),
      banners: [
        for (final o in outlooks)
          if (o.isShort &&
              (widget.scope == null ||
                  widget.scope!.accountIds.contains(o.account.id)))
            _ShortAccountBanner(outlook: o, moves: moves, onTap: () => open(o)),
      ],
      card: _AccountOutlookCard(
        outlooks: outlooks,
        moves: moves,
        unassigned: unassigned.payments.length + unassigned.debts.length,
        onOpen: open,
        onAssign: _chooseAccounts,
        onBalance: () => widget.onBalanceCheckRequested(day(DateTime.now())),
      ),
    );
  }

  Future<void> _chooseAccounts() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AssignAccountsDialog(store: widget.store),
    );
    if (saved == true) widget.onChanged();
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
    for (final a in widget.inputs.anchors) {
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
    // Adding while looking at one account almost always means that account.
    var accountId = existing == null
        ? (widget.scope?.accountIds.length == 1
              ? widget.scope!.accountIds.single
              : null)
        : existing.accountId;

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
                  _AccountField(
                    store: widget.store,
                    label: _accountFieldLabel(direction),
                    value: accountId,
                    onChanged: (v) => setD(() => accountId = v),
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
                  accountId: accountId,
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

  ForecastProjection _forecastProjection() =>
      _projectForecastFor(forecastMonths);

  ForecastProjection _projectForecastFor(int months) {
    final start = day(DateTime.now());
    final end = forecastEndForMonths(start, months);
    return projectForecast(
      start: start,
      end: end,
      asOf: start,
      thresholdCents: widget.store.lowBalanceThresholdCents,
      anchors: widget.inputs.anchors,
      recurring: widget.inputs.recurring,
      oneOffs: widget.inputs.oneOffs,
      debts: widget.inputs.debts,
      paymentOccurrences: widget.inputs.occurrences,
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

  Future<void> _showMonthPicker() async {
    var year = widget.selectedMonth.year;
    const monthLabels = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Choose month'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous year',
                      onPressed: year <= 2000
                          ? null
                          : () => setDialogState(() => year--),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Text(
                        '$year',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next year',
                      onPressed: year >= 2100
                          ? null
                          : () => setDialogState(() => year++),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    childAspectRatio: 2.1,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                  ),
                  itemCount: 12,
                  itemBuilder: (context, index) {
                    final month = index + 1;
                    final selected =
                        year == widget.selectedMonth.year &&
                        month == widget.selectedMonth.month;
                    final child = Text(monthLabels[index]);
                    return selected
                        ? FilledButton.tonal(
                            onPressed: () => Navigator.pop(
                              dialogContext,
                              DateTime(year, month, 1),
                            ),
                            child: child,
                          )
                        : TextButton(
                            onPressed: () => Navigator.pop(
                              dialogContext,
                              DateTime(year, month, 1),
                            ),
                            child: child,
                          );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
    if (picked != null) widget.onMonthChanged(picked);
  }

  Widget _forecastModeSwitch() {
    final selected = showingActivity
        ? 'activity'
        : showingForecast
        ? 'forecast'
        : 'calendar';
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: SegmentedButton<String>(
              key: const Key('calendar-mode-switch'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'calendar', label: Text('Calendar')),
                ButtonSegment(value: 'forecast', label: Text('Forecast')),
                ButtonSegment(value: 'activity', label: Text('Activity')),
              ],
              selected: {selected},
              onSelectionChanged: (selection) {
                final next = selection.first;
                setState(() {
                  showingForecast = next == 'forecast';
                  showingActivity = next == 'activity';
                });
              },
            ),
          ),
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
          text: formatFinancialAmount(
            entry.isLiability ? entry.amountCents.abs() : entry.amountCents,
          ),
        ),
    ];
    final legacy = entries.isEmpty
        ? TextEditingController(text: formatFinancialAmount(anchor.totalCents))
        : null;
    var editDate = anchor.date;

    int? centsFor(int index) {
      final result = parseFinancialAmount(
        controllers[index].text,
        allowNegative: !entries[index].isLiability,
      );
      final cents = result.minorUnits;
      if (cents == null) return null;
      return entries[index].isLiability ? -cents : cents;
    }

    int currentCash() {
      if (entries.isEmpty) {
        return parseFinancialAmount(
              legacy!.text,
              allowNegative: true,
            ).minorUnits ??
            0;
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
                            signed: !entries[i].isLiability,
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
                  final result = parseFinancialAmount(
                    legacy!.text,
                    allowNegative: true,
                  );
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
          Text(
            _dateText(d.date),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await _showOneOffEditor(
                    initialDate: d.date,
                    initialDirection: 'out',
                  );
                  onContentChanged?.call();
                },
                icon: const Icon(Icons.north_east_rounded),
                label: const Text('Money out'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await _showOneOffEditor(
                    initialDate: d.date,
                    initialDirection: 'in',
                  );
                  onContentChanged?.call();
                },
                icon: const Icon(Icons.south_west_rounded),
                label: const Text('Money in'),
              ),
              OutlinedButton.icon(
                onPressed: () => widget.onBalanceCheckRequested(d.date),
                icon: const Icon(Icons.account_balance_wallet_rounded),
                label: const Text('Balance check'),
              ),
            ],
          ),
          const SizedBox(height: 10),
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

  Widget _calendar(BuildContext context, {required bool wide}) {
    final projection = widget.projection;
    final selectedMonth = widget.selectedMonth;
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final panelRadius = (layout.radius + 2).clamp(3.0, 32.0).toDouble();
    var cellRadius = (layout.radius * 0.72).clamp(1.0, 20.0).toDouble();
    if (layout.calendarStructure == MoneyCalendarStructure.ledger) {
      cellRadius = 1;
    }
    if (layout.calendarStructure == MoneyCalendarStructure.planner) {
      cellRadius = 5;
    }
    if (layout.calendarStructure == MoneyCalendarStructure.minimal) {
      cellRadius = 7;
    }
    final totalRadius = (layout.buttonRadius * 0.5).clamp(1.0, 15.0).toDouble();
    final panelColor = layout.glassSurface
        ? colors.surface.withValues(alpha: 0.86)
        : colors.surface;
    final lowWarning = moneyReadableHighlight(
      const Color(0xFFF2C94C),
      panelColor,
      alternateBackground: colors.surfaceAlt,
      minimumRatio: 3,
    );
    const todayFill = Color(0xFFDDF3E1);
    final todayBorder = moneyReadableHighlight(
      const Color(0xFF4A9B5B),
      panelColor,
      alternateBackground: colors.surfaceAlt,
      minimumRatio: 3,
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
    final showMonthBarAdd =
        layout.addPlacement == MoneyAddPlacement.monthBar ||
        layout.addPlacement == MoneyAddPlacement.openingCard ||
        layout.addPlacement == MoneyAddPlacement.closingCard;

    final monthSelector = Container(
      key: const Key('calendar-month-selector'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: 'Choose month',
                  child: TextButton(
                    onPressed: _showMonthPicker,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _monthName(selectedMonth),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  color: colors.onSurface,
                                ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          color: colors.muted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (currentMonth)
                  Text(
                    'CURRENT MONTH',
                    style: TextStyle(
                      fontSize: 8,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      color: colors.secondary,
                    ),
                  ),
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
          if (showMonthBarAdd)
            IconButton.filledTonal(
              onPressed: () => _showAddMenu(_defaultAddDate()),
              icon: const Icon(Icons.add_rounded),
              tooltip: 'Add',
            ),
        ],
      ),
    );

    Widget monthlyBalance(String label, int? amount, {bool opening = false}) {
      return Container(
        padding: EdgeInsets.all(wide ? 14 : 10),
        decoration: BoxDecoration(
          color: panelColor,
          borderRadius: BorderRadius.circular(panelRadius),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: colors.muted,
                fontSize: wide ? 12 : 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _money(amount),
                  style: TextStyle(
                    color:
                        amount != null &&
                            amount < (opening ? 0 : projection.thresholdCents)
                        ? colors.negative
                        : opening
                        ? colors.onSurface
                        : colors.positive,
                    fontSize: wide ? 24 : 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            if (opening && amount == null) ...[
              Text(
                'No balance entered yet',
                style: TextStyle(color: colors.muted, fontSize: 10.5),
              ),
              TextButton(
                onPressed: () =>
                    widget.onBalanceCheckRequested(_defaultAddDate()),
                child: const Text('Add balance check'),
              ),
            ],
          ],
        ),
      );
    }

    final textScaler = MediaQuery.textScalerOf(context);
    Size measureCellText(String text, double fontSize, {double? height}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(
            TextStyle(
              fontSize: fontSize,
              height: height,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        textDirection: Directionality.of(context),
        textScaler: textScaler,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final dateSize = measureCellText('31', wide ? 13 : 11);
    final balanceSize = measureCellText('Balance', wide ? 9.5 : 9, height: 1);
    final amountSize = measureCellText('£0.00', wide ? 11 : 10, height: 1);
    final badgeHeight = wide ? 24.0 : 20.0;
    final outerWidth = (wide ? 14.0 : 10.0) + 4.4;
    final headerWidth = dateSize.width + badgeHeight + 4 + 11;
    final balanceWidth = balanceSize.width + (wide ? 12 : 8);
    final readableWidth =
        (headerWidth > balanceWidth ? headerWidth : balanceWidth) + outerWidth;
    final scaledCellText = textScaler.scale(10);
    final largeCalendarText = scaledCellText > 13.5;
    final presetMinDayWidth = largeCalendarText
        ? 84.0
        : wide
        ? 76.0
        : 72.0;
    final minDayWidth = readableWidth > presetMinDayWidth
        ? readableWidth
        : presetMinDayWidth;
    const spacing = 4.0;

    final content = ListView(
      key: const Key('calendar-page-scroll'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 86),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final naturalWidth = (minDayWidth * 7) + (spacing * 6);
            final calendarWidth = constraints.maxWidth < naturalWidth
                ? naturalWidth
                : constraints.maxWidth;
            final cellWidth = (calendarWidth - (spacing * 6)) / 7;
            final compactAspectRatio =
                layout.calendarStructure == MoneyCalendarStructure.bento
                ? 0.72
                : layout.calendarStructure == MoneyCalendarStructure.planner
                ? 0.74
                : layout.calendarStructure == MoneyCalendarStructure.minimal
                ? 0.80
                : 0.76;
            final baseAspectRatio = wide ? 0.94 : compactAspectRatio;
            // Size the summary from rendered font metrics and text scaling.
            // Long amounts fit horizontally; date and Balance stay readable.
            final headerHeight = dateSize.height > badgeHeight
                ? dateSize.height
                : badgeHeight;
            final summaryHeight =
                headerHeight +
                amountSize.height * 2 +
                balanceSize.height +
                (wide ? 32 : 28);
            final presetHeight = cellWidth / baseAspectRatio;
            final preferredHeight = largeCalendarText
                ? presetHeight
                : presetHeight.clamp(48.0, 119.0).toDouble();
            final cellHeight = summaryHeight > preferredHeight
                ? summaryHeight
                : preferredHeight;
            final effectiveGridAspectRatio = cellWidth / cellHeight;
            final gridHeight =
                (gridRows * (cellWidth / effectiveGridAspectRatio)) +
                ((gridRows - 1) * spacing);
            final viewportHeight = gridHeight;

            return Semantics(
              container: true,
              label:
                  'Calendar grid. Swipe left or right to see more weekdays when needed.',
              child: SingleChildScrollView(
                key: const Key('calendar-horizontal-scroll'),
                controller: _calendarHorizontalController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: calendarWidth,
                  height: viewportHeight,
                  child: GridView.builder(
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      childAspectRatio: effectiveGridAspectRatio,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing,
                    ),
                    itemCount: gridItemCount,
                    itemBuilder: (context, index) {
                      if (index < firstWeekday - 1) {
                        return const SizedBox.shrink();
                      }
                      final d = projection.days[index - (firstWeekday - 1)];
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
                          ' Total adjustment ${movement >= 0 ? '+' : ''}${_money(movement)}.',
                        )
                        ..write(
                          ' ${events.length} ${events.length == 1 ? 'payment' : 'payments'}.',
                        );
                      if (recordedCount > 0) {
                        semantics.write(' $recordedCount recorded.');
                      }
                      if (plannedCount > 0) {
                        semantics.write(' $plannedCount planned.');
                      }
                      if (scheduledCount > 0) {
                        semantics.write(' $scheduledCount scheduled.');
                      }
                      if (hasAnchor) {
                        semantics.write(
                          ' Balance check recorded; running balance resets here.',
                        );
                      } else {
                        semantics.write(
                          ' Net movement ${movement >= 0 ? '+' : ''}${_money(movement)}.',
                        );
                      }
                      if (low) {
                        semantics.write(' Low balance: below threshold.');
                      }

                      final cellBackground = today
                          ? todayFill
                          : future
                          ? colors.surfaceAlt.withValues(alpha: 0.78)
                          : panelColor;
                      final cellForeground = today
                          ? moneyReadableForeground(todayFill)
                          : (future ? colors.muted : colors.onSurface);
                      final borderColor = low
                          ? lowWarning
                          : today
                          ? todayBorder
                          : colors.border;

                      return Semantics(
                        container: true,
                        button: true,
                        selected: wide && selected,
                        label: semantics.toString(),
                        hint:
                            'Tap to open day details. Long press for quick actions.',
                        child: InkWell(
                          key: ValueKey(
                            'calendar-day-${d.date.year}-${d.date.month}-${d.date.day}',
                          ),
                          borderRadius: BorderRadius.circular(cellRadius),
                          onTap: () {
                            setState(() => selectedDayDate = d.date);
                            if (!wide) _showDayDialog(d);
                          },
                          onLongPress: () => _showDayQuickMenu(d, wide: wide),
                          child: Container(
                            key: ValueKey(
                              'calendar-day-surface-${d.date.year}-${d.date.month}-${d.date.day}',
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: wide ? 7 : 5,
                              vertical: wide ? 5 : 4,
                            ),
                            decoration: BoxDecoration(
                              color: cellBackground,
                              borderRadius: BorderRadius.circular(cellRadius),
                              border: Border.all(
                                color: borderColor,
                                width: low ? 2.2 : (today ? 1.6 : 1),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '${d.date.day}',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: wide ? 13 : 11,
                                        fontWeight: FontWeight.w900,
                                        color: cellForeground,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    ExcludeSemantics(
                                      child: Container(
                                        key: ValueKey(
                                          'calendar-payment-count-${d.date.year}-${d.date.month}-${d.date.day}',
                                        ),
                                        width: wide ? 24 : 20,
                                        height: wide ? 24 : 20,
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: colors.dayTotal,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            '${events.length}',
                                            style: TextStyle(
                                              color: colors.onDayTotal,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    if (hasAnchor)
                                      Icon(
                                        Icons.tune_rounded,
                                        size: 11,
                                        color: today
                                            ? cellForeground
                                            : colors.secondary,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                SizedBox(
                                  width: double.infinity,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'Adj ${movement >= 0 ? '+' : ''}${_money(movement)}',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: wide ? 11 : 10,
                                        height: 1,
                                        color: movement > 0
                                            ? colors.positive
                                            : movement < 0
                                            ? colors.negative
                                            : cellForeground,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  width: double.infinity,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: wide ? 6 : 4,
                                    vertical: wide ? 4 : 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.dayTotal,
                                    borderRadius: BorderRadius.circular(
                                      totalRadius,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Balance',
                                        style: TextStyle(
                                          fontSize: wide ? 9.5 : 9,
                                          height: 1,
                                          color: colors.onDayTotal,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          _money(d.closingBalanceCents),
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: wide ? 11 : 10,
                                            height: 1,
                                            fontWeight: FontWeight.w900,
                                            color: colors.onDayTotal,
                                          ),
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
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: monthlyBalance(
                'Monthly opening balance',
                projection.openingBalanceCents,
                opening: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: monthlyBalance(
                'Monthly closing balance',
                projection.closingBalanceCents,
              ),
            ),
          ],
        ),
      ],
    );

    final floating =
        layout.addPlacement == MoneyAddPlacement.floatingRight ||
        layout.addPlacement == MoneyAddPlacement.floatingCenter;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = (constraints.maxWidth - 20)
            .clamp(0.0, double.infinity)
            .toDouble();
        final naturalWidth = (minDayWidth * 7) + (spacing * 6);
        final calendarWidth = availableWidth < naturalWidth
            ? naturalWidth
            : availableWidth;
        final weekdayHeight = largeCalendarText ? 42.0 : 34.0;

        final weekdayHeader = Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(cellRadius.clamp(1.0, 10.0)),
            child: SingleChildScrollView(
              key: const Key('calendar-weekday-scroll'),
              controller: _calendarWeekdayController,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: calendarWidth,
                height: weekdayHeight,
                child: Container(
                  key: const Key('calendar-weekday-header'),
                  decoration: BoxDecoration(
                    color: colors.dayTotal,
                    borderRadius: BorderRadius.circular(
                      cellRadius.clamp(1.0, 10.0),
                    ),
                  ),
                  child: Row(
                    children: [
                      for (final weekday in const [
                        'Mon',
                        'Tue',
                        'Wed',
                        'Thu',
                        'Fri',
                        'Sat',
                        'Sun',
                      ]) ...[
                        if (weekday != 'Mon') const SizedBox(width: spacing),
                        SizedBox(
                          width: (calendarWidth - (spacing * 6)) / 7,
                          child: Center(
                            child: Text(
                              weekday,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors.onDayTotal,
                                fontSize: largeCalendarText ? 11 : 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              child: monthSelector,
            ),
            weekdayHeader,
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: content),
                  if (floating)
                    Positioned(
                      left:
                          layout.addPlacement ==
                              MoneyAddPlacement.floatingCenter
                          ? 0
                          : null,
                      right:
                          layout.addPlacement ==
                              MoneyAddPlacement.floatingCenter
                          ? 0
                          : 18,
                      bottom: 18,
                      child:
                          layout.addPlacement ==
                              MoneyAddPlacement.floatingCenter
                          ? Center(
                              child: FloatingActionButton(
                                heroTag: wide
                                    ? 'calendar_add_wide'
                                    : 'calendar_add',
                                tooltip: 'Add',
                                onPressed: () =>
                                    _showAddMenu(_defaultAddDate()),
                                child: const Icon(Icons.add_rounded),
                              ),
                            )
                          : FloatingActionButton(
                              heroTag: wide
                                  ? 'calendar_add_wide'
                                  : 'calendar_add',
                              tooltip: 'Add',
                              onPressed: () => _showAddMenu(_defaultAddDate()),
                              child: const Icon(Icons.add_rounded),
                            ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final layout = moneyLayout(widget.store.layoutStyle);
    final landscapeWorkspace = wide && layout.wideFocused;
    Widget body;
    if (layout.isColourBlocks && showingHome) {
      body = _blocksHome();
    } else if (showingActivity) {
      body = _activity(context);
    } else if (showingForecast) {
      body = layout.isColourBlocks ? _blocksForecast() : _forecast(context);
    } else if (!wide) {
      body = layout.isColourBlocks
          ? _blocksCalendar()
          : _calendar(context, wide: false);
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
        if (!layout.isColourBlocks) _forecastModeSwitch(),
        Expanded(child: body),
      ],
    );
  }
}
