part of '../../main.dart';

class _DebtsTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  final VoidCallback onDraftStateChanged;
  const _DebtsTab({
    super.key,
    required this.store,
    required this.onChanged,
    required this.onDraftStateChanged,
  });
  @override
  State<_DebtsTab> createState() => _DebtsTabState();
}

class _DebtsTabState extends State<_DebtsTab> {
  void beginEditById(int id) {
    for (final d in widget.store.debts()) {
      if (d.id == id) {
        editDebt(d);
        return;
      }
    }
  }

  final name = TextEditingController(),
      total = TextEditingController(),
      payment = TextEditingController();
  final nameFocus = FocusNode(),
      totalFocus = FocusNode(),
      paymentFocus = FocusNode();
  String? nameError, totalError, paymentError;

  String? get _validationSummary {
    final errors = <String?>[
      nameError,
      totalError,
      paymentError,
    ].whereType<String>().toList();
    return errors.isEmpty ? null : 'Form needs attention. ${errors.first}';
  }

  void _clearValidation() {
    nameError = null;
    totalError = null;
    paymentError = null;
  }

  String frequency = 'monthly';
  DateTime first = DateTime.now();
  int? accountId;
  int? editingId;

  bool get hasUnsavedDraft =>
      editingId != null ||
      name.text.trim().isNotEmpty ||
      total.text.trim().isNotEmpty ||
      payment.text.trim().isNotEmpty ||
      frequency != 'monthly' ||
      accountId != null ||
      !sameDay(first, DateTime.now());

  void _notifyDraftState() {
    if (mounted) widget.onDraftStateChanged();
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

  final Map<int, int> _futurePaymentVisibleCounts = <int, int>{};
  final Set<int> _debtDeleteBusy = <int>{};
  final Map<Debt, DebtPayoffProjection> _projectionCache =
      <Debt, DebtPayoffProjection>{};
  DateTime? _projectionCacheDay;

  @override
  void initState() {
    super.initState();
    name.addListener(_notifyDraftState);
    total.addListener(_notifyDraftState);
    payment.addListener(_notifyDraftState);
  }

  @override
  void dispose() {
    name.dispose();
    total.dispose();
    payment.dispose();
    nameFocus.dispose();
    totalFocus.dispose();
    paymentFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  DebtPayoffProjection _projectionFor(Debt debt, DateTime now) {
    final today = day(now);
    if (_projectionCacheDay == null || !sameDay(_projectionCacheDay!, today)) {
      _projectionCache.clear();
      _projectionCacheDay = today;
    }
    return _projectionCache.putIfAbsent(debt, () => projectDebt(debt, today));
  }

  void reset() {
    name.clear();
    total.clear();
    payment.clear();
    setState(() {
      _clearValidation();
      frequency = 'monthly';
      first = DateTime.now();
      accountId = null;
      editingId = null;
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
        content: const Text('Changes made to this debt have not been saved.'),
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

  Future<void> cancelDebtEdit() async {
    if (await confirmDiscardDraftForBack() && mounted) {
      setState(() => _adding = false);
    }
  }

  void editDebt(Debt d) {
    name.text = d.name;
    total.text = formatFinancialAmount(d.originalBalanceCents);
    payment.text = formatFinancialAmount(d.defaultPaymentCents);
    setState(() {
      _clearValidation();
      frequency = d.paymentFrequency;
      first = d.paymentStartDate;
      accountId = d.paymentAccountId;
      editingId = d.id;
    });
    if (_blocks) _openForm();
    _notifyDraftState();
  }

  bool _saving = false;

  /// Checking for duplicates may wait for an answer; a second tap is ignored.
  Future<void> saveDebt() async {
    if (_saving) return;
    _saving = true;
    try {
      await _saveDebtChecked();
    } finally {
      _saving = false;
    }
  }

  Future<void> _saveDebtChecked() async {
    final nextNameError = name.text.trim().isEmpty
        ? 'Enter a debt name.'
        : null;
    final totalResult = parseFinancialAmount(total.text, allowZero: false);
    final nextTotalError = totalResult.isValid
        ? null
        : financialInputErrorText(totalResult.error, fieldName: 'Total owed');
    final paymentResult = parseFinancialAmount(payment.text, allowZero: false);
    final nextPaymentError = paymentResult.isValid
        ? null
        : financialInputErrorText(
            paymentResult.error,
            fieldName: 'Default payment',
          );

    setState(() {
      nameError = nextNameError;
      totalError = nextTotalError;
      paymentError = nextPaymentError;
    });
    if (nextNameError != null) {
      nameFocus.requestFocus();
      return;
    }
    if (nextTotalError != null) {
      totalFocus.requestFocus();
      return;
    }
    if (nextPaymentError != null) {
      paymentFocus.requestFocus();
      return;
    }

    final t = totalResult.minorUnits!, p = paymentResult.minorUnits!;
    if (editingId == null) {
      final ok = await _confirmNotDuplicate(
        context,
        widget.store,
        debt: Debt(
          id: unsavedEntryId,
          name: name.text.trim(),
          originalBalanceCents: t,
          defaultPaymentCents: p,
          paymentFrequency: frequency,
          paymentStartDate: first,
          paymentAccountId: accountId,
        ),
      );
      if (!ok || !mounted) return;
      widget.store.insertDebt(
        name.text.trim(),
        t,
        p,
        paymentFrequency: frequency,
        paymentStartDate: first,
        paymentAccountId: accountId,
      );
    } else {
      final old = widget.store.debts().firstWhere((d) => d.id == editingId);
      widget.store.updateDebt(
        Debt(
          id: old.id,
          name: name.text.trim(),
          originalBalanceCents: t,
          defaultPaymentCents: p,
          paymentFrequency: frequency,
          paymentStartDate: first,
          customEvery: old.customEvery,
          customUnit: old.customUnit,
          active: old.active,
          repayments: old.repayments,
          paymentChanges: old.paymentChanges,
          balanceAnchors: old.balanceAnchors,
          paymentAccountId: accountId,
        ),
      );
    }
    widget.onChanged();
    reset();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Saved')));
  }

  Future<void> deleteDebt(Debt d) async {
    final id = d.id;
    if (id == null || _debtDeleteBusy.contains(id)) return;
    _debtDeleteBusy.add(id);
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Delete ${d.name}?'),
          content: const Text(
            'This removes the debt and its recorded payments, future payment '
            'changes and balance corrections. Linked accounts are preserved '
            'and can be restored with Undo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete permanently'),
            ),
          ],
        ),
      );
      if (ok != true) return;

      final undo = widget.store.deleteDebtForUndo(id);
      widget.onChanged();
      if (editingId == id) reset();
      if (mounted) setState(() {});

      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Debt deleted'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              widget.store.restoreDeletedDebt(undo);
              widget.onChanged();
              if (mounted) setState(() {});
            },
          ),
        ),
      );
    } finally {
      _debtDeleteBusy.remove(id);
    }
  }

  Future<void> recordDebtPayment(Debt d, {bool extra = false}) async {
    if (d.id == null) return;
    var paymentDate = day(DateTime.now());
    final amount = TextEditingController(
      text: extra ? '' : formatFinancialAmount(d.defaultPaymentCents),
    );
    var cents = 0;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setD) => AlertDialog(
          title: Text(
            extra
                ? 'Record extra payment • ${d.name}'
                : 'Record payment • ${d.name}',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: false,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount $_currencySymbol',
                  helperText: extra
                      ? 'This is an actual extra payment and will reduce all later projections.'
                      : 'Usual payments are recorded automatically on their date.',
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final x = await showDatePicker(
                      context: dialogContext,
                      firstDate: DateTime(2000),
                      lastDate: day(DateTime.now()),
                      initialDate: paymentDate,
                    );
                    if (x != null) setD(() => paymentDate = x);
                  },
                  icon: const Icon(Icons.calendar_today),
                  label: Text(_dateText(paymentDate)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final result = parseFinancialAmount(
                  amount.text,
                  allowZero: false,
                );
                if (!result.isValid) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        financialInputErrorText(
                          result.error,
                          fieldName: 'Payment',
                        ),
                      ),
                    ),
                  );
                  return;
                }
                cents = result.minorUnits!;
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );
    amount.dispose();
    if (saved != true || !mounted) return;
    final usual = extra ? null : _usualPaymentNear(d, paymentDate);
    var replaces = false;
    if (usual != null) {
      final answer = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Is this the ${_shortDay(usual.from)} payment?'),
          content: const Text(
            'If it is, that payment moves to the new date and the next one '
            'stays on its usual date.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('No, another payment'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Yes'),
            ),
          ],
        ),
      );
      if (answer == null || !mounted) return;
      replaces = answer;
    }
    if (replaces) {
      widget.store.moveDebtPayment(
        d,
        due: usual!.due,
        from: usual.from,
        to: paymentDate,
        amountCents: cents,
        now: DateTime.now(),
      );
    } else {
      widget.store.insertRepayment(
        d.id!,
        paymentDate,
        cents,
        status: extra ? 'extra' : 'recorded',
      );
    }
    widget.onChanged();
    setState(() {});
  }

  /// The usual date of a payment that is on [date].
  DateTime _usualDate(Debt d, DateTime date) {
    for (final m in d.movedDates.entries) {
      if (sameDay(m.value, date)) return m.key;
    }
    return day(date);
  }

  /// The recorded or next payment this one may really be, if it is close by.
  ({DateTime due, DateTime from})? _usualPaymentNear(Debt d, DateTime date) {
    final next = plannedDebtPayments(d, DateTime.now()).take(2).toList();
    final gap = next.length < 2
        ? 30
        : calendarDaysBetween(next[0].date, next[1].date).abs();
    ({DateTime due, DateTime from})? best;
    var distance = (gap ~/ 2).clamp(1, 15);
    void consider(DateTime due, DateTime from) {
      final days = calendarDaysBetween(from, date).abs();
      if (days > distance || (days == distance && best != null)) return;
      best = (due: day(due), from: day(from));
      distance = days;
    }

    for (final p in d.repayments) {
      if (p.isRecorded && !p.isExtra) consider(_usualDate(d, p.date), p.date);
    }
    if (next.isNotEmpty) {
      consider(next.first.scheduledDate ?? next.first.date, next.first.date);
    }
    return best;
  }

  Future<void> changeRecordedPaymentDate(Debt d, DebtRepayment p) async {
    final picked = await showDatePicker(
      context: context,
      helpText: 'New date for this payment',
      firstDate: DateTime(2000),
      lastDate: addCalendarDays(DateTime.now(), 60),
      initialDate: p.date,
    );
    if (picked == null || !mounted) return;
    widget.store.moveDebtPayment(
      d,
      due: _usualDate(d, p.date),
      from: p.date,
      to: day(picked),
      amountCents: p.amountCents,
      now: DateTime.now(),
    );
    widget.onChanged();
    setState(() {});
  }

  Future<void> changeFutureDebtPayment(Debt d) async {
    if (d.id == null) return;
    final plan = plannedDebtPayments(d, DateTime.now());
    if (plan.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('There are no future payments to change.'),
        ),
      );
      return;
    }
    var selectedPayment = plan.first;
    var effectiveDate = selectedPayment.date;
    final amount = TextEditingController(
      text: formatFinancialAmount(selectedPayment.amountCents),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setD) => AlertDialog(
          title: Text('Change future payment • ${d.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDialog<DebtPaymentProjection>(
                      context: dialogContext,
                      builder: (pickerContext) => AlertDialog(
                        title: const Text('Choose payment date'),
                        content: SizedBox(
                          width: double.maxFinite,
                          height:
                              MediaQuery.sizeOf(pickerContext).height * 0.55,
                          child: ListView.builder(
                            itemCount: plan.length,
                            itemBuilder: (context, index) {
                              final item = plan[index];
                              return ListTile(
                                title: Text(_dateText(item.date)),
                                subtitle: Text(_money(item.amountCents)),
                                trailing: sameDay(item.date, effectiveDate)
                                    ? const Icon(Icons.check)
                                    : null,
                                onTap: () => Navigator.pop(pickerContext, item),
                              );
                            },
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(pickerContext),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    );
                    if (picked == null) return;
                    setD(() {
                      selectedPayment = picked;
                      effectiveDate = picked.date;
                      amount.text = formatFinancialAmount(picked.amountCents);
                    });
                  },
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Apply from ${_dateText(effectiveDate)} • '
                      '${_money(selectedPayment.amountCents)}',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: false,
                ),
                decoration: InputDecoration(
                  labelText: 'New regular payment $_currencySymbol',
                  helperText:
                      'This amount applies from the selected date onward. Recorded earlier payments are unchanged.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            if (d.paymentChanges.any(
              (c) => sameDay(c.effectiveDate, effectiveDate),
            ))
              TextButton(
                onPressed: () {
                  widget.store.deleteDebtPaymentChange(d.id!, effectiveDate);
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('Remove change'),
              ),
            FilledButton(
              onPressed: () {
                final result = parseFinancialAmount(
                  amount.text,
                  allowZero: false,
                );
                if (!result.isValid) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        financialInputErrorText(
                          result.error,
                          fieldName: 'Regular payment',
                        ),
                      ),
                    ),
                  );
                  return;
                }
                widget.store.upsertDebtPaymentChange(
                  d.id!,
                  effectiveDate,
                  result.minorUnits!,
                );
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    amount.dispose();
    if (saved == true) {
      widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  Future<void> updateDebtBalance(Debt d) async {
    if (d.id == null) return;
    var balanceDate = day(DateTime.now());
    final current = debtOutstandingAt(d, balanceDate);
    final amount = TextEditingController(text: formatFinancialAmount(current));
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setD) => AlertDialog(
          title: Text('Update current balance • ${d.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: false,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount currently owed $_currencySymbol',
                  helperText:
                      'Use the lender’s real balance. This resets the debt calculation from this date.',
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final x = await showDatePicker(
                      context: dialogContext,
                      firstDate: DateTime(2000),
                      lastDate: day(DateTime.now()),
                      initialDate: balanceDate,
                    );
                    if (x != null) setD(() => balanceDate = x);
                  },
                  icon: const Icon(Icons.calendar_today),
                  label: Text(_dateText(balanceDate)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final result = parseFinancialAmount(amount.text);
                if (!result.isValid) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        financialInputErrorText(
                          result.error,
                          fieldName: 'Current balance',
                        ),
                      ),
                    ),
                  );
                  return;
                }
                widget.store.upsertDebtBalanceAnchor(
                  d.id!,
                  balanceDate,
                  result.minorUnits!,
                  note: 'Manual current balance',
                );
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Update balance'),
            ),
          ],
        ),
      ),
    );
    amount.dispose();
    if (saved == true) {
      widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  Future<void> deleteRecordedDebtPayment(Debt d, DebtRepayment p) async {
    if (d.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete recorded payment?'),
        content: Text('${_dateText(p.date)} • ${_money(p.amountCents)}'),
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
    if (ok == true) {
      if (p.id == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'This payment has no stable record identity and cannot be deleted safely.',
            ),
          ),
        );
        return;
      }
      widget.store.deleteRepaymentById(p.id!);
      widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  Debt _withDebtActive(Debt d, bool active) => Debt(
    id: d.id,
    name: d.name,
    originalBalanceCents: d.originalBalanceCents,
    defaultPaymentCents: d.defaultPaymentCents,
    paymentFrequency: d.paymentFrequency,
    paymentStartDate: d.paymentStartDate,
    customEvery: d.customEvery,
    customUnit: d.customUnit,
    active: active,
    repayments: d.repayments,
    paymentChanges: d.paymentChanges,
    balanceAnchors: d.balanceAnchors,
    paymentAccountId: d.paymentAccountId,
  );

  Future<void> setDebtActive(Debt d, bool active) async {
    if (d.id == null || d.active == active) return;
    if (!active) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Archive ${d.name}?'),
          content: const Text(
            'Archiving pauses all future debt projections while keeping the '
            'debt, recorded payments, payment changes and balance-correction '
            'history. You can reopen it later.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Archive debt'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    widget.store.updateDebt(_withDebtActive(d, active));
    widget.onChanged();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          active
              ? 'Debt reopened'
              : 'Debt archived • future projections paused',
        ),
      ),
    );
  }

  bool _isManualDebtBalanceCorrection(DebtBalanceAnchor anchor) {
    final note = anchor.note?.trim();
    return note == null || note.isEmpty || note == 'Manual current balance';
  }

  String _debtBalanceCorrectionSource(DebtBalanceAnchor anchor) {
    final note = anchor.note?.trim();
    if (note == 'Linked account balance check') {
      return 'Linked Balance check • edit from Balance';
    }
    if (note == 'Connected bank balance correction') {
      return 'Connected bank reconciliation • read only here';
    }
    if (note == null || note.isEmpty || note == 'Manual current balance') {
      return 'Manual current balance';
    }
    return note;
  }

  Future<void> editDebtBalanceCorrection(
    Debt d,
    DebtBalanceAnchor anchor,
  ) async {
    if (d.id == null || !_isManualDebtBalanceCorrection(anchor)) return;
    final amount = TextEditingController(
      text: formatFinancialAmount(anchor.balanceCents),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit balance correction'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Effective date: ${_dateText(anchor.date)}',
              style: Theme.of(dialogContext).textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: false,
              ),
              decoration: InputDecoration(
                labelText: 'Correct amount owed $_currencySymbol',
                helperText:
                    'This replaces the correction on the same date. '
                    'Recorded payments are not changed.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final result = parseFinancialAmount(amount.text);
              if (!result.isValid) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      financialInputErrorText(
                        result.error,
                        fieldName: 'Correct amount owed',
                      ),
                    ),
                  ),
                );
                return;
              }
              widget.store.upsertDebtBalanceAnchor(
                d.id!,
                anchor.date,
                result.minorUnits!,
                note: anchor.note ?? 'Manual current balance',
              );
              Navigator.pop(dialogContext, true);
            },
            child: const Text('Save correction'),
          ),
        ],
      ),
    );
    amount.dispose();
    if (saved == true) {
      widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  Future<void> deleteDebtBalanceCorrection(
    Debt d,
    DebtBalanceAnchor anchor,
  ) async {
    if (d.id == null || !_isManualDebtBalanceCorrection(anchor)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete balance correction?'),
        content: Text(
          '${_dateText(anchor.date)} • ${_money(anchor.balanceCents)}\n\n'
          'The debt calculation will fall back to the earlier balance '
          'correction/opening balance plus recorded payments.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete correction'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    widget.store.deleteDebtBalanceAnchor(d.id!, anchor.date);
    widget.onChanged();
    if (mounted) setState(() {});
  }

  Widget debtCard(Debt d, {DebtPayoffProjection? projection}) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);

    final now = DateTime.now();
    final p = projection ?? projectDebt(d, now);
    final recorded = recordedDebtPayments(d, now).reversed.toList();
    final corrections = [...d.balanceAnchors]
      ..sort((a, b) => b.date.compareTo(a.date));
    final last = p.futurePayments.isEmpty
        ? 0
        : p.futurePayments.last.amountCents;
    final balanceReduction = (d.originalBalanceCents - p.outstandingCents)
        .clamp(0, d.originalBalanceCents)
        .toInt();
    final latestAnchor = latestDebtBalanceAnchor(d, now);
    final requestedFutureCount = d.id == null
        ? 24
        : (_futurePaymentVisibleCounts[d.id!] ?? 24);
    final visibleFutureCount = requestedFutureCount < p.futurePayments.length
        ? requestedFutureCount
        : p.futurePayments.length;
    final remainingFutureCount = p.futurePayments.length - visibleFutureCount;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_blocks) _BlocksDebtSummary(debt: d, projection: p),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _blocks ? '' : d.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    d.active
                        ? Icons.archive_outlined
                        : Icons.unarchive_outlined,
                  ),
                  tooltip: d.active ? 'Archive debt' : 'Reopen debt',
                  onPressed: () => setDebtActive(d, !d.active),
                ),
                IconButton(
                  icon: Icon(Icons.edit_outlined),
                  tooltip: 'Edit debt',
                  onPressed: () => editDebt(d),
                ),
                IconButton(
                  icon: Icon(Icons.delete_outline),
                  tooltip: 'Delete debt',
                  onPressed: () => deleteDebt(d),
                ),
              ],
            ),
            if (_accountLabel(widget.store, d.paymentAccountId) != null)
              Text(
                'Paid from ${_accountLabel(widget.store, d.paymentAccountId)}',
              ),
            if (!d.active)
              const Chip(label: Text('Archived • future projections paused'))
            else if (p.outstandingCents == 0 && !_blocks)
              Chip(label: Text('Paid off')),
            if (!_blocks) ...[
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  Text('Current amount owed:'),
                  _moneyValue(context, p.outstandingCents),
                ],
              ),
              if (latestAnchor != null)
                Text(
                  'Balance last corrected ${_dateText(latestAnchor.date)}',
                  style: TextStyle(fontSize: 11, color: colors.muted),
                ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: LinearProgressIndicator(
                  value: d.originalBalanceCents <= 0
                      ? 0.0
                      : (balanceReduction / d.originalBalanceCents)
                            .clamp(0.0, 1.0)
                            .toDouble(),
                ),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  _moneyValue(context, balanceReduction),
                  Text(
                    'balance reduction from opening ${_money(d.originalBalanceCents)}',
                  ),
                ],
              ),
              SizedBox(height: 4),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  Text('Base regular payment:'),
                  _moneyValue(context, d.defaultPaymentCents),
                  Text('• ${_debtFrequencyText(d.paymentFrequency)}'),
                ],
              ),
              Text('Future planned payments: ${p.futurePayments.length}'),
              Text(
                'Estimated payoff: ${p.payoffDate == null ? '—' : '${_payoffDuration(p.payoffDate!)} • ${_dateText(p.payoffDate!)}'}',
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  Text('Estimated final payment:'),
                  _moneyValue(context, last),
                ],
              ),
            ],
            SizedBox(height: 5),
            Text(
              'Estimate uses principal only and excludes future interest and fees.',
              style: TextStyle(fontSize: 11, color: colors.muted),
            ),
            SizedBox(height: 10),
            if (p.outstandingCents > 0 && d.active)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => recordDebtPayment(d),
                    icon: Icon(Icons.check_circle_outline),
                    label: Text('Record payment'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => recordDebtPayment(d, extra: true),
                    icon: Icon(Icons.add_card),
                    label: Text('Extra payment'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => changeFutureDebtPayment(d),
                    icon: Icon(Icons.edit_calendar_outlined),
                    label: Text('Change future payment'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => updateDebtBalance(d),
                    icon: Icon(Icons.sync_alt),
                    label: Text('Update current balance'),
                  ),
                ],
              ),
            if (recorded.isNotEmpty)
              ExpansionTile(
                title: Text('Recorded payments (${recorded.length})'),
                children: [
                  for (final x in recorded)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        x.isExtra
                            ? Icons.add_circle_outline
                            : Icons.check_circle_outline,
                        size: 18,
                        color: colors.positive,
                      ),
                      title: Text(_dateText(x.date)),
                      subtitle: Text(
                        x.isExtra ? 'Extra payment' : 'Recorded payment',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _moneyValue(context, x.amountCents),
                          PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'delete')
                                deleteRecordedDebtPayment(d, x);
                              if (v == 'date') changeRecordedPaymentDate(d, x);
                            },
                            itemBuilder: (context) => [
                              if (!x.isExtra)
                                const PopupMenuItem(
                                  value: 'date',
                                  child: Text('Change date'),
                                ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete recorded payment'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            if (corrections.isNotEmpty)
              ExpansionTile(
                title: Text('Balance corrections (${corrections.length})'),
                children: [
                  for (final anchor in corrections)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.sync_alt,
                        size: 18,
                        color: colors.secondary,
                      ),
                      title: Text(
                        '${_dateText(anchor.date)} • ${_money(anchor.balanceCents)}',
                      ),
                      subtitle: Text(_debtBalanceCorrectionSource(anchor)),
                      trailing: _isManualDebtBalanceCorrection(anchor)
                          ? PopupMenuButton<String>(
                              onSelected: (v) {
                                if (v == 'edit')
                                  editDebtBalanceCorrection(d, anchor);
                                if (v == 'delete')
                                  deleteDebtBalanceCorrection(d, anchor);
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit correction'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete correction'),
                                ),
                              ],
                            )
                          : const Icon(Icons.lock_outline, size: 18),
                    ),
                ],
              ),
            if (d.active)
              ExpansionTile(
                title: Text('Future payments (${p.futurePayments.length})'),
                children: [
                  for (final x in p.futurePayments.take(visibleFutureCount))
                    ListTile(
                      dense: true,
                      leading: Icon(
                        x.overridden
                            ? Icons.edit_calendar_outlined
                            : Icons.schedule,
                        size: 18,
                      ),
                      title: Text(_dateText(x.date)),
                      subtitle: x.overridden
                          ? Text('Future payment rule changed')
                          : Text('Planned'),
                      trailing: _moneyValue(context, x.amountCents),
                    ),
                  if (remainingFutureCount > 0 && d.id != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() {
                          _futurePaymentVisibleCounts[d.id!] =
                              visibleFutureCount + 24;
                        }),
                        icon: const Icon(Icons.expand_more),
                        label: Text(
                          'Show ${remainingFutureCount > 24 ? 24 : remainingFutureCount} more',
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ds = widget.store.debts();
    final editingDebt = editingId == null
        ? null
        : ds.cast<Debt?>().firstWhere(
            (d) => d?.id == editingId,
            orElse: () => null,
          );
    final openingBalanceLocked =
        editingDebt != null &&
        (editingDebt.repayments.isNotEmpty ||
            editingDebt.paymentChanges.isNotEmpty ||
            editingDebt.balanceAnchors.isNotEmpty);
    final now = DateTime.now();
    _projectionCache.removeWhere((debt, _) => !ds.contains(debt));
    final projections = <Debt, DebtPayoffProjection>{
      for (final debt in ds) debt: _projectionFor(debt, now),
    };
    final active = ds
        .where((d) => d.active && projections[d]!.outstandingCents > 0)
        .toList();
    final paid = ds
        .where((d) => d.active && projections[d]!.outstandingCents == 0)
        .toList();
    final archived = ds.where((d) => !d.active).toList();
    final blocks = _blocks;
    final showForm = !blocks || _adding || hasUnsavedDraft;
    return ListView(
      controller: _scroll,
      padding: EdgeInsets.all(blocks ? 16 : 12),
      children: [
        if (blocks) ...[
          _BlocksHeader(
            'Debts',
            action: showForm ? null : 'Add debt',
            onAction: _openForm,
          ),
          const SizedBox(height: 10),
          if (ds.isEmpty && !showForm)
            _BlocksCard(
              child: Text(
                'No debts here. Add a loan or card to see when it will be '
                'paid off.',
                style: TextStyle(
                  fontSize: 15,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
        if (showForm)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    editingId == null ? 'Add a debt' : 'Edit debt',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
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
                  const SizedBox(height: 8),
                  TextField(
                    controller: name,
                    focusNode: nameFocus,
                    decoration: InputDecoration(
                      labelText: 'Debt name',
                      errorText: nameError,
                    ),
                    onChanged: (_) => setState(() => nameError = null),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: total,
                    focusNode: totalFocus,
                    readOnly: openingBalanceLocked,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Opening balance $_currencySymbol',
                      errorText: totalError,
                      helperText: openingBalanceLocked
                          ? 'Opening balance is fixed once payment or balance history exists. '
                                'Use “Update current balance” for a lender statement balance.'
                          : 'The amount owed when this debt starts in Money Calendar.',
                    ),
                    onChanged: (_) => setState(() => totalError = null),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: payment,
                    focusNode: paymentFocus,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Default payment $_currencySymbol',
                      errorText: paymentError,
                      helperText: 'Recorded automatically on each payment date',
                    ),
                    onChanged: (_) => setState(() => paymentError = null),
                  ),
                  _AccountField(
                    store: widget.store,
                    label: 'Payments come out of',
                    value: accountId,
                    onChanged: (v) => setState(() => accountId = v),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: frequency,
                    decoration: const InputDecoration(
                      labelText: 'Default payment frequency',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                      DropdownMenuItem(
                        value: 'every_2_weeks',
                        child: Text('Every 2 weeks'),
                      ),
                      DropdownMenuItem(
                        value: 'monthly',
                        child: Text('Monthly'),
                      ),
                      DropdownMenuItem(
                        value: 'every_4_weeks',
                        child: Text('Every 4 weeks'),
                      ),
                      DropdownMenuItem(
                        value: 'quarterly',
                        child: Text('Quarterly'),
                      ),
                      DropdownMenuItem(value: 'yearly', child: Text('Yearly')),
                    ],
                    onChanged: (v) => setState(() => frequency = v!),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final x = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                        initialDate: first,
                      );
                      if (x != null) setState(() => first = x);
                    },
                    icon: const Icon(Icons.calendar_today),
                    label: Text('First payment: ${_dateText(first)}'),
                  ),
                  FilledButton(
                    onPressed: saveDebt,
                    child: Text(editingId == null ? 'Add debt' : 'Save debt'),
                  ),
                  if (editingId != null || blocks)
                    TextButton(
                      onPressed: cancelDebtEdit,
                      child: Text(
                        editingId != null ? 'Cancel editing' : 'Cancel',
                      ),
                    ),
                ],
              ),
            ),
          ),
        for (final d in active) debtCard(d, projection: projections[d]),
        if (paid.isNotEmpty)
          ExpansionTile(
            initiallyExpanded: false,
            title: Text(
              'Paid off debts (${paid.length})',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            children: [
              for (final d in paid) debtCard(d, projection: projections[d]),
            ],
          ),
        if (archived.isNotEmpty)
          ExpansionTile(
            initiallyExpanded: false,
            title: Text(
              'Archived debts (${archived.length})',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            children: [
              for (final d in archived) debtCard(d, projection: projections[d]),
            ],
          ),
      ],
    );
  }
}
