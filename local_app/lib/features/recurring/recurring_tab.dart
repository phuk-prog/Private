part of '../../main.dart';

class _RecurringTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  final VoidCallback onDraftStateChanged;
  const _RecurringTab({
    super.key,
    required this.store,
    required this.onChanged,
    required this.onDraftStateChanged,
  });
  @override
  State<_RecurringTab> createState() => _RecurringTabState();
}

class _RecurringTabState extends State<_RecurringTab> {
  void beginEditById(int id) {
    for (final r in widget.store.recurringPayments()) {
      if (r.id == id) {
        edit(r);
        return;
      }
    }
  }

  final name = TextEditingController(),
      amount = TextEditingController(),
      customEvery = TextEditingController(text: '1'),
      search = TextEditingController();
  final nameFocus = FocusNode(),
      amountFocus = FocusNode(),
      startDateFocus = FocusNode(),
      customEveryFocus = FocusNode();
  String? nameError, amountError, startDateError, customEveryError;

  String? get _validationSummary {
    final errors = <String?>[
      nameError,
      amountError,
      startDateError,
      customEveryError,
    ].whereType<String>().toList();
    return errors.isEmpty ? null : 'Form needs attention. ${errors.first}';
  }

  void _clearValidation() {
    nameError = null;
    amountError = null;
    startDateError = null;
    customEveryError = null;
  }

  int dueDay = 1;
  String frequency = 'monthly',
      rule = 'next_working_day',
      customUnit = 'days',
      sortBy = 'next';
  String direction = 'out', category = 'Other', iconKey = 'repeat';
  DateTime? startDate, endDate;
  int? accountId;
  int? editingId;
  bool editingActive = true;

  bool get hasUnsavedDraft =>
      editingId != null ||
      name.text.trim().isNotEmpty ||
      amount.text.trim().isNotEmpty ||
      startDate != null ||
      endDate != null ||
      accountId != null ||
      frequency != 'monthly' ||
      direction != 'out' ||
      category != 'Other' ||
      iconKey != 'repeat' ||
      rule != 'next_working_day' ||
      customUnit != 'days' ||
      customEvery.text.trim() != '1';

  void _notifyDraftState() {
    if (mounted) widget.onDraftStateChanged();
  }

  static const freqs = {
    'weekly': 'Weekly',
    'every_2_weeks': 'Every 2 weeks',
    'monthly': 'Monthly',
    'every_4_weeks': 'Every 4 weeks',
    'quarterly': 'Quarterly',
    'yearly': 'Yearly',
    'custom': 'Custom',
    'other': 'Other',
  };
  static const categories = _paymentCategories;
  static const icons = _paymentIconLabels;

  @override
  void initState() {
    super.initState();
    name.addListener(_notifyDraftState);
    amount.addListener(_notifyDraftState);
    customEvery.addListener(_notifyDraftState);
  }

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    customEvery.dispose();
    search.dispose();
    nameFocus.dispose();
    amountFocus.dispose();
    startDateFocus.dispose();
    customEveryFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void edit(RecurringPayment r) {
    name.text = r.name;
    amount.text = formatFinancialAmount(r.amountCents.abs());
    customEvery.text = (r.customEvery ?? 1).toString();
    setState(() {
      _clearValidation();
      editingId = r.id;
      editingActive = r.active;
      dueDay = r.dueDay ?? 1;
      frequency = r.frequency;
      rule = r.workingDayRule;
      customUnit = r.customUnit ?? 'days';
      startDate = r.startDate;
      endDate = r.endDate;
      accountId = r.accountId;
      direction = r.direction;
      category = r.category;
      iconKey = r.iconKey;
    });
    if (_blocks) _openForm();
    _notifyDraftState();
  }

  void duplicate(RecurringPayment r) {
    name.text = '${r.name} copy';
    amount.text = formatFinancialAmount(r.amountCents.abs());
    customEvery.text = (r.customEvery ?? 1).toString();
    setState(() {
      _clearValidation();
      editingId = null;
      editingActive = true;
      dueDay = r.dueDay ?? 1;
      frequency = r.frequency;
      direction = r.direction;
      category = r.category;
      iconKey = r.iconKey;
      rule = r.workingDayRule;
      customUnit = r.customUnit ?? 'days';
      startDate = r.startDate;
      endDate = r.endDate;
      accountId = r.accountId;
    });
    if (_blocks) _openForm();
    _notifyDraftState();
  }

  void reset() {
    name.clear();
    amount.clear();
    customEvery.text = '1';
    setState(() {
      _clearValidation();
      editingId = null;
      editingActive = true;
      dueDay = 1;
      frequency = 'monthly';
      direction = 'out';
      category = 'Other';
      iconKey = 'repeat';
      rule = 'next_working_day';
      customUnit = 'days';
      startDate = null;
      endDate = null;
      accountId = null;
      _adding = false;
    });
    _notifyDraftState();
  }

  Future<bool> confirmDiscardDraftForBack() async {
    if (!hasUnsavedDraft) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text(
          'Changes made to this recurring payment have not been saved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true) reset();
    return ok == true;
  }

  Future<void> cancelEdit() async {
    if (await confirmDiscardDraftForBack() && mounted) {
      setState(() => _adding = false);
    }
  }

  Future<void> pickStart() async {
    final x = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDate: startDate ?? DateTime.now(),
    );
    if (x != null) {
      setState(() {
        // One date is enough for a new monthly payment.
        if (editingId == null && frequency == 'monthly') dueDay = x.day;
        startDate = x;
        startDateError = null;
      });
      _notifyDraftState();
    }
  }

  Future<void> pickEnd() async {
    final x = await showDatePicker(
      context: context,
      firstDate: startDate ?? DateTime.now(),
      lastDate: DateTime(2100),
      initialDate: endDate ?? startDate ?? DateTime.now(),
    );
    if (x != null) setState(() => endDate = x);
  }

  RecurringPayment? draftRule() {
    final amountResult = parseFinancialAmount(amount.text);
    final p = amountResult.minorUnits,
        ce = int.tryParse(customEvery.text.trim());
    if (name.text.trim().isEmpty || p == null) return null;
    if (startDate == null) return null;
    if ((frequency == 'custom' || frequency == 'other') &&
        (ce == null || ce <= 0))
      return null;
    return RecurringPayment(
      id: editingId,
      name: name.text.trim(),
      amountCents: signedPaymentAmount(p, direction),
      direction: direction,
      category: category,
      iconKey: iconKey,
      frequency: frequency,
      dueDay: frequency == 'monthly' ? dueDay : null,
      startDate: startDate,
      endDate: endDate,
      workingDayRule: rule,
      customEvery: (frequency == 'custom' || frequency == 'other') ? ce : null,
      customUnit: (frequency == 'custom' || frequency == 'other')
          ? customUnit
          : null,
      active: editingActive,
      accountId: accountId,
    );
  }

  ({DateTime through, List<PaymentOccurrence> occurrences}) historySnapshot(
    RecurringPayment r,
  ) {
    final through = addCalendarDays(day(DateTime.now()), -1);
    final start = r.frozenThrough == null
        ? r.startDate ?? DateTime(2000, 1, 1)
        : addCalendarDays(r.frozenThrough!, 1);
    if (start.isAfter(through)) {
      return (through: through, occurrences: <PaymentOccurrence>[]);
    }
    final holidays = holidaysForRange(
      start,
      through,
      widget.store.region,
      widget.store.holidays(),
    );
    final events = recurringOccurrences(r, start, through, holidays);
    return (
      through: through,
      occurrences: [
        for (final e in events)
          PaymentOccurrence(
            recurringPaymentId: r.id,
            date: e.date,
            name: r.name,
            amountCents: e.amountCents,
            direction: r.direction,
            category: r.category,
            iconKey: r.iconKey,
            accountId: r.accountId,
          ),
      ],
    );
  }

  bool _saving = false;

  /// Checking for duplicates may wait for an answer; a second tap is ignored.
  Future<void> save() async {
    if (_saving) return;
    _saving = true;
    try {
      await _saveChecked();
    } finally {
      _saving = false;
    }
  }

  Future<void> _saveChecked() async {
    final amountResult = parseFinancialAmount(amount.text);
    final custom = int.tryParse(customEvery.text.trim());
    final nextNameError = name.text.trim().isEmpty
        ? 'Enter a payment name.'
        : null;
    final nextAmountError = amountResult.isValid
        ? null
        : financialInputErrorText(amountResult.error, fieldName: 'Amount');
    final nextStartError = startDate == null
        ? 'Choose an effective / first payment date.'
        : null;
    final nextCustomError =
        (frequency == 'custom' || frequency == 'other') &&
            (custom == null || custom <= 0)
        ? 'Enter a whole number greater than zero.'
        : null;

    setState(() {
      nameError = nextNameError;
      amountError = nextAmountError;
      startDateError = nextStartError;
      customEveryError = nextCustomError;
    });
    if (nextNameError != null) {
      nameFocus.requestFocus();
      return;
    }
    if (nextAmountError != null) {
      amountFocus.requestFocus();
      return;
    }
    if (nextStartError != null) {
      startDateFocus.requestFocus();
      return;
    }
    if (nextCustomError != null) {
      customEveryFocus.requestFocus();
      return;
    }

    final item = draftRule();
    if (item == null) return;
    if (editingId == null) {
      final ok = await _confirmNotDuplicate(
        context,
        widget.store,
        recurring: item.copyWith(id: unsavedEntryId),
      );
      if (!ok || !mounted) return;
      widget.store.addRecurring(item);
    } else {
      final old = widget.store.recurringPayments().firstWhere(
        (r) => r.id == editingId,
      );
      final history = historySnapshot(old);
      widget.store.updateRecurringWithFrozenHistory(
        old,
        item.copyWith(frozenThrough: history.through),
        history.occurrences,
        history.through,
      );
    }
    widget.onChanged();
    reset();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Saved')));
  }

  Future<void> remove(RecurringPayment r) async {
    if (r.id == null) return;
    final history = historySnapshot(r);
    final deletedRule = r.copyWith(frozenThrough: history.through);
    widget.store.deleteRecurringWithFrozenHistory(
      r,
      history.occurrences,
      history.through,
    );
    widget.onChanged();
    if (mounted) setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Recurring payment deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            widget.store.restoreRecurring(deletedRule);
            widget.onChanged();
            if (mounted) setState(() {});
          },
        ),
      ),
    );
  }

  bool get _blocks => moneyLayout(widget.store.layoutStyle).isColourBlocks;
  bool _adding = false;
  final ScrollController _scroll = ScrollController();

  void _openForm() {
    setState(() => _adding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  Widget _ruleMenu(RecurringPayment r) => PopupMenuButton<String>(
    onSelected: (v) {
      if (v == 'toggle') {
        final history = historySnapshot(r);
        widget.store.updateRecurringWithFrozenHistory(
          r,
          r.copyWith(active: !r.active, frozenThrough: history.through),
          history.occurrences,
          history.through,
        );
        widget.onChanged();
        setState(() {});
      }
      if (v == 'edit') edit(r);
      if (v == 'duplicate') duplicate(r);
      if (v == 'delete') remove(r);
    },
    itemBuilder: (context) => [
      PopupMenuItem(
        value: 'toggle',
        child: Text(r.active ? 'Pause' : 'Resume'),
      ),
      PopupMenuItem(value: 'edit', child: Text('Edit')),
      PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
      PopupMenuItem(value: 'delete', child: Text('Delete')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final itemRadius = layout.id == 0
        ? 12.0
        : (layout.buttonRadius * 0.72).clamp(2.0, 18.0).toDouble();

    var rows = widget.store
        .recurringPayments()
        .where(
          (r) =>
              r.name.toLowerCase().contains(search.text.trim().toLowerCase()),
        )
        .toList();
    final previewStart = day(DateTime.now());
    final previewEnd = addCalendarDays(previewStart, 1100);
    final previewHolidays = holidaysForRange(
      previewStart,
      previewEnd,
      widget.store.region,
      widget.store.holidays(),
    );
    List<DateTime> previewFor(RecurringPayment r, {int count = 3}) {
      final events = recurringOccurrences(
        r,
        previewStart,
        previewEnd,
        previewHolidays,
      );
      return events.take(count).map((e) => e.date).toList();
    }

    final nextDates = <RecurringPayment, DateTime?>{
      for (final r in rows)
        r: (() {
          final dates = previewFor(r, count: 1);
          return dates.isEmpty ? null : dates.first;
        })(),
    };
    DateTime? nextDate(RecurringPayment r) => nextDates[r];
    rows.sort((a, b) {
      if (sortBy == 'name')
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if (sortBy == 'amount')
        return a.amountCents.abs().compareTo(b.amountCents.abs());
      final ad = nextDate(a), bd = nextDate(b);
      if (ad == null && bd == null) return a.name.compareTo(b.name);
      if (ad == null) return 1;
      if (bd == null) return -1;
      return ad.compareTo(bd);
    });
    final draft = draftRule();
    final preview = draft == null ? <DateTime>[] : previewFor(draft);
    final blocks = layout.isColourBlocks;
    final allRules = widget.store.recurringPayments();
    return ListView(
      controller: _scroll,
      padding: EdgeInsets.all(blocks ? 16 : 12),
      children: [
        if (blocks) ...[
          _BlocksHeader(
            'Recurring',
            action: _adding || hasUnsavedDraft ? null : 'Add payment',
            onAction: () async {
              final added = await _showQuickAdd(
                context,
                widget.store,
                date: DateTime.now(),
                repeat: 'monthly',
              );
              if (added) widget.onChanged();
            },
          ),
          const SizedBox(height: 10),
        ],
        if (!blocks || _adding || hasUnsavedDraft)
          Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editingId == null
                        ? 'Add recurring payment'
                        : 'Edit recurring payment',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (_validationSummary != null) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      label: _validationSummary,
                      child: Text(
                        _validationSummary!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  SizedBox(height: 8),
                  TextField(
                    controller: name,
                    focusNode: nameFocus,
                    decoration: InputDecoration(
                      labelText: 'Payment name',
                      errorText: nameError,
                    ),
                    onChanged: (_) => setState(() => nameError = null),
                  ),
                  SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: direction,
                    decoration: InputDecoration(labelText: 'Payment direction'),
                    items: const [
                      DropdownMenuItem(value: 'in', child: Text('Money in')),
                      DropdownMenuItem(value: 'out', child: Text('Money out')),
                    ],
                    onChanged: (v) => setState(() {
                      direction = v!;
                      rule = defaultWorkingDayRuleForDirection(direction);
                      if (category == 'Other' && direction == 'in') {
                        category = 'Income';
                        iconKey = 'salary';
                      }
                    }),
                  ),
                  SizedBox(height: 8),
                  TextField(
                    controller: amount,
                    focusNode: amountFocus,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: true,
                      signed: false,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount $_currencySymbol',
                      helperText:
                          'Enter a positive amount. Money Calendar applies ${direction == 'in' ? '+' : '−'} automatically.',
                      errorText: amountError,
                    ),
                    onChanged: (_) => setState(() => amountError = null),
                  ),
                  _AccountField(
                    store: widget.store,
                    label: _accountFieldLabel(direction),
                    value: accountId,
                    onChanged: (v) => setState(() => accountId = v),
                  ),
                  SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      Widget categoryField() => DropdownButtonFormField<String>(
                        value: category,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: 'Category'),
                        items: [
                          for (final c in categories)
                            DropdownMenuItem(
                              value: c,
                              child: Text(
                                c,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          // Follow the category unless an icon was picked.
                          if (iconKey == 'repeat' ||
                              iconKey == iconForCategory(category)) {
                            iconKey = iconForCategory(v!);
                          }
                          category = v!;
                        }),
                      );
                      Widget iconField() => DropdownButtonFormField<String>(
                        value: iconKey,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: 'Icon'),
                        items: [
                          for (final e in icons.entries)
                            DropdownMenuItem(
                              value: e.key,
                              child: Text(
                                e.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => iconKey = v!),
                      );
                      if (constraints.maxWidth < 430) {
                        return Column(
                          children: [
                            categoryField(),
                            SizedBox(height: 8),
                            iconField(),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: categoryField()),
                          SizedBox(width: 8),
                          Expanded(child: iconField()),
                        ],
                      );
                    },
                  ),
                  SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: frequency,
                    decoration: InputDecoration(labelText: 'Repeat'),
                    items: [
                      for (final e in freqs.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => setState(() => frequency = v!),
                  ),
                  if (frequency == 'monthly')
                    DropdownButtonFormField<int>(
                      value: dueDay,
                      decoration: InputDecoration(labelText: 'Due day'),
                      items: [
                        for (var i = 1; i <= 31; i++)
                          DropdownMenuItem(value: i, child: Text('Day $i')),
                      ],
                      onChanged: (v) => setState(() => dueDay = v!),
                    ),
                  OutlinedButton.icon(
                    focusNode: startDateFocus,
                    onPressed: pickStart,
                    icon: Icon(Icons.calendar_today),
                    label: Text(
                      startDate == null
                          ? (frequency == 'monthly'
                                ? 'Choose schedule effective date'
                                : 'Choose known / first payment date')
                          : (frequency == 'monthly'
                                ? 'Effective from: ${_dateText(startDate!)}'
                                : 'First payment: ${_dateText(startDate!)}'),
                    ),
                  ),
                  if (startDateError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, left: 12),
                      child: Semantics(
                        liveRegion: true,
                        label: startDateError,
                        child: Text(
                          startDateError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  if (frequency == 'custom' || frequency == 'other') ...[
                    SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: customEvery,
                            focusNode: customEveryFocus,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Every',
                              errorText: customEveryError,
                            ),
                            onChanged: (_) =>
                                setState(() => customEveryError = null),
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: customUnit,
                            decoration: InputDecoration(labelText: 'Unit'),
                            items: const [
                              DropdownMenuItem(
                                value: 'days',
                                child: Text('Days'),
                              ),
                              DropdownMenuItem(
                                value: 'weeks',
                                child: Text('Weeks'),
                              ),
                              DropdownMenuItem(
                                value: 'months',
                                child: Text('Months'),
                              ),
                            ],
                            onChanged: (v) => setState(() => customUnit = v!),
                          ),
                        ),
                      ],
                    ),
                  ],
                  SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: rule,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Working-day rule',
                      helperText: direction == 'in'
                          ? 'Default: previous working day'
                          : 'Default: next working day',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'exact',
                        child: Text('Exact date'),
                      ),
                      DropdownMenuItem(
                        value: 'next_working_day',
                        child: Text('Next working day'),
                      ),
                      DropdownMenuItem(
                        value: 'previous_working_day',
                        child: Text('Previous working day'),
                      ),
                      DropdownMenuItem(
                        value: 'first_working_day',
                        child: Text('First working day'),
                      ),
                      DropdownMenuItem(
                        value: 'last_working_day',
                        child: Text('Last working day'),
                      ),
                    ],
                    onChanged: (v) => setState(() => rule = v!),
                  ),
                  OutlinedButton.icon(
                    onPressed: pickEnd,
                    icon: Icon(Icons.event_busy),
                    label: Text(
                      endDate == null
                          ? 'Optional end date'
                          : 'Ends: ${_dateText(endDate!)}',
                    ),
                  ),
                  if (endDate != null)
                    TextButton(
                      onPressed: () => setState(() => endDate = null),
                      child: Text('Remove end date'),
                    ),
                  if (preview.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Next dates: ${preview.map(_dateText).join(' • ')}',
                      ),
                    ),
                  SizedBox(height: 8),
                  FilledButton(
                    onPressed: save,
                    child: Text(
                      editingId == null ? 'Add payment' : 'Save changes',
                    ),
                  ),
                  if (editingId != null || blocks)
                    TextButton(onPressed: cancelEdit, child: Text('Cancel')),
                ],
              ),
            ),
          ),
        if (blocks) ...[
          _BlocksRecurringSummary(
            rules: allRules,
            holidays: holidaysForRange(
              DateTime(previewStart.year, previewStart.month, 1),
              lastDayOfMonth(previewStart.year, previewStart.month),
              widget.store.region,
              widget.store.holidays(),
            ),
          ),
          const SizedBox(height: 14),
          if (allRules.isEmpty)
            _BlocksCard(
              child: Text(
                'Add your wages, rent and bills here. Each one appears on the '
                'calendar in its own colour.',
                style: TextStyle(fontSize: 15, color: colors.muted),
              ),
            ),
        ],
        if (!blocks || allRules.isNotEmpty)
          Builder(
            builder: (context) {
              // Large text needs the full width for each control.
              final stacked =
                  blocks && MediaQuery.textScalerOf(context).scale(10) > 13;
              final searchField = TextField(
                controller: search,
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Search recurring payments',
                ),
                onChanged: (_) => setState(() {}),
              );
              final sortField = DropdownButton<String>(
                isExpanded: stacked,
                value: sortBy,
                items: const [
                  DropdownMenuItem(value: 'next', child: Text('Next date')),
                  DropdownMenuItem(value: 'name', child: Text('Name')),
                  DropdownMenuItem(value: 'amount', child: Text('Amount')),
                ],
                onChanged: (v) => setState(() => sortBy = v!),
              );
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [searchField, sortField],
                );
              }
              return Row(
                children: [
                  Expanded(child: searchField),
                  SizedBox(width: 8),
                  sortField,
                ],
              );
            },
          ),
        if (blocks && rows.isNotEmpty) ...[
          const SizedBox(height: 10),
          _BlocksCard(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Column(
              children: [
                for (final r in rows)
                  _BlocksPaymentRow(
                    leading: _CategoryChip(
                      category: r.category,
                      icon: _paymentIcon(r.iconKey),
                    ),
                    title: r.name,
                    detail:
                        '${_accountLabel(widget.store, r.accountId) == null ? '' : '${_accountLabel(widget.store, r.accountId)}\n'}${_frequencyText(r)}\n${!r.active
                            ? 'Paused'
                            : nextDate(r) == null
                            ? 'No future payment'
                            : 'Next ${_shortDay(nextDate(r)!)}'}',
                    amount: _shortMoney(r.amountCents, signed: true),
                    struck: !r.active,
                    trailing: _ruleMenu(r),
                    onTap: () => edit(r),
                  ),
              ],
            ),
          ),
        ],
        if (!blocks)
          for (final r in rows)
            Card(
              child: ListTile(
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color:
                        (r.direction == 'in'
                                ? colors.positive
                                : colors.negative)
                            .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(itemRadius),
                  ),
                  child: Icon(
                    _paymentIcon(r.iconKey),
                    color: r.direction == 'in'
                        ? colors.positive
                        : colors.negative,
                  ),
                ),
                title: Text(
                  r.name,
                  style: TextStyle(
                    decoration: r.active ? null : TextDecoration.lineThrough,
                  ),
                ),
                subtitle: Text(
                  '${r.direction == 'in' ? 'Money in' : 'Money out'} • ${r.category}${_accountLabel(widget.store, r.accountId) == null ? '' : ' • ${_accountLabel(widget.store, r.accountId)}'}\n${_money(r.amountCents)} • ${_frequencyText(r)} • ${nextDate(r) == null ? 'No future payment' : 'Next ${_dateText(nextDate(r)!)}'}',
                  style: TextStyle(color: r.active ? null : colors.muted),
                ),
                isThreeLine: true,
                trailing: _ruleMenu(r),
              ),
            ),
      ],
    );
  }
}
