part of '../../main.dart';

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

/// Records a payment that has really been made.
class _RecordPaymentForm extends StatefulWidget {
  final _Hub hub;
  const _RecordPaymentForm({required this.hub});

  @override
  State<_RecordPaymentForm> createState() => _RecordPaymentFormState();
}

class _RecordPaymentFormState extends State<_RecordPaymentForm> {
  late final List<Debt> _debts = [
    for (final d in widget.hub.store.debts())
      if (d.active && debtOutstandingAt(d, DateTime.now()) > 0) d,
  ];
  late Debt _debt = _debts.first;
  bool _extra = false;
  DateTime _date = day(DateTime.now());
  final _amount = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  String _suggested = '';

  @override
  void initState() {
    super.initState();
    _suggest();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Fills in the usual amount, unless something else was typed.
  void _suggest() {
    if (_amount.text != _suggested) return;
    final next = plannedDebtPayments(_debt, DateTime.now()).firstOrNull;
    _suggested = _extra
        ? ''
        : formatFinancialAmount(next?.amountCents ?? _debt.defaultPaymentCents);
    _amount.text = _suggested;
  }

  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    await _record();
    if (_stillOpen(this)) _saving = false;
  }

  Future<void> _record() async {
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    setState(
      () => _error = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'Payment'),
    );
    if (_error != null) return _focus.requestFocus();
    final store = widget.hub.store;
    final usual = _extra ? null : _usualPaymentNear(_debt, _date);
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
      store.moveDebtPayment(
        _debt,
        due: usual!.due,
        from: usual.from,
        to: _date,
        amountCents: amount.minorUnits!,
        now: DateTime.now(),
      );
    } else {
      store.insertRepayment(
        _debt.id!,
        _date,
        amount.minorUnits!,
        status: _extra ? 'extra' : 'recorded',
      );
    }
    _say(context, 'Payment saved');
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  @override
  Widget build(BuildContext context) {
    final amount = parseFinancialAmount(_amount.text).minorUnits ?? 0;
    final owed = debtOutstandingAt(_debt, DateTime.now());
    // A payment dated on or before the lender's last figure is already in it.
    final figure = latestDebtBalanceAnchor(_debt, DateTime.now());
    final counted = figure == null || _date.isAfter(day(figure.date));
    return _Page(
      title: 'Record a payment',
      unsaved: _amount.text != _suggested,
      bottom: _BigButton('Save payment', _save),
      children: [
        _Segments<bool>(
          options: const {false: 'Usual payment', true: 'Extra payment'},
          selected: _extra,
          onChanged: (v) => setState(() {
            _extra = v;
            _suggest();
          }),
        ),
        _AmountCard(
          'How much did you pay?',
          _amount,
          focus: _focus,
          error: _error,
        ),
        _RowsCard([
          _ChoiceRow(
            'Debt',
            _debt.name,
            _debts.length < 2
                ? null
                : () async {
                    final picked = await _choose<int>(
                      context,
                      title: 'Debt',
                      options: {for (final d in _debts) d.id!: d.name},
                      selected: _debt.id!,
                    );
                    if (picked == null || !mounted) return;
                    setState(() {
                      _debt = _debts.firstWhere((d) => d.id == picked.value);
                      _suggest();
                    });
                  },
          ),
          _ChoiceRow('Date', _dayName(_date), () async {
            final picked = await showDatePicker(
              context: context,
              firstDate: DateTime(2000),
              lastDate: day(DateTime.now()),
              initialDate: _date,
            );
            if (picked != null && mounted) setState(() => _date = picked);
          }),
        ]),
        _BlocksFact(
          label: 'After this you’ll owe',
          value: _shortMoney(
            counted ? (owed - amount).clamp(0, owed).toInt() : owed,
          ),
          color: const Color(0xFF8A1C3A),
          size: 30,
        ),
        if (!counted)
          const _Note(
            'You set what you owe on or after this date, so this payment is '
            'already counted.',
          ),
      ],
    );
  }
}

class _DebtForm extends StatefulWidget {
  final _Hub hub;
  final Debt? existing;
  const _DebtForm({required this.hub, this.existing});

  @override
  State<_DebtForm> createState() => _DebtFormState();
}

class _DebtFormState extends State<_DebtForm> {
  late final Debt? _from = widget.existing;
  late final _name = TextEditingController(text: _from?.name ?? '');
  late final _total = TextEditingController(
    text: _from == null
        ? ''
        : formatFinancialAmount(_from!.originalBalanceCents),
  );
  late final _payment = TextEditingController(
    text: _from == null
        ? ''
        : formatFinancialAmount(_from!.defaultPaymentCents),
  );
  late final _apr = TextEditingController(
    text: (_from?.aprBasisPoints ?? 0) == 0
        ? ''
        : aprText(_from!.aprBasisPoints),
  );
  final _nameFocus = FocusNode(),
      _totalFocus = FocusNode(),
      _paymentFocus = FocusNode(),
      _aprFocus = FocusNode();
  String? _nameError, _totalError, _paymentError, _aprError;
  late String _frequency = _from?.paymentFrequency ?? 'monthly';
  late DateTime _first = _from?.paymentStartDate ?? day(DateTime.now());
  late int? _account = _from?.paymentAccountId;
  late final String _original = _signature;

  /// The starting amount is fixed once anything has been worked out from it.
  bool get _locked =>
      _from != null &&
      (_from!.repayments.isNotEmpty ||
          _from!.paymentChanges.isNotEmpty ||
          _from!.balanceAnchors.isNotEmpty);

  String get _signature => [
    _name.text,
    _total.text,
    _payment.text,
    _apr.text,
    _frequency,
    _first,
    _account,
  ].join('|');

  @override
  void initState() {
    super.initState();
    _original;
    for (final c in [_name, _total, _payment, _apr]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _total.dispose();
    _payment.dispose();
    _apr.dispose();
    _aprFocus.dispose();
    _nameFocus.dispose();
    _totalFocus.dispose();
    _paymentFocus.dispose();
    super.dispose();
  }

  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    await _saveChecked();
    if (_stillOpen(this)) _saving = false;
  }

  Future<void> _saveChecked() async {
    final total = parseFinancialAmount(_total.text, allowZero: false);
    final payment = parseFinancialAmount(_payment.text, allowZero: false);
    final apr = parseApr(_apr.text);
    final name = _name.text.trim();
    setState(() {
      _aprError = apr == null ? 'Enter a rate such as 19.9.' : null;
      _totalError = total.isValid
          ? null
          : financialInputErrorText(total.error, fieldName: 'Amount');
      _nameError = name.isEmpty ? 'Enter a name.' : null;
      _paymentError = payment.isValid
          ? null
          : financialInputErrorText(payment.error, fieldName: 'Each payment');
    });
    if (_totalError != null) return _totalFocus.requestFocus();
    if (_nameError != null) return _nameFocus.requestFocus();
    if (_paymentError != null) return _paymentFocus.requestFocus();
    if (_aprError != null) return _aprFocus.requestFocus();
    final store = widget.hub.store;
    final old = _debtById(store, _from?.id);
    if (old == null) {
      final ok = await _confirmNotDuplicate(
        context,
        store,
        debt: Debt(
          id: unsavedEntryId,
          name: name,
          originalBalanceCents: total.minorUnits!,
          defaultPaymentCents: payment.minorUnits!,
          paymentFrequency: _frequency,
          paymentStartDate: _first,
          paymentAccountId: _account,
        ),
      );
      if (!ok || !mounted) return;
      final id = store.insertDebt(
        name,
        total.minorUnits!,
        payment.minorUnits!,
        paymentFrequency: _frequency,
        paymentStartDate: _first,
        paymentAccountId: _account,
      );
      if (apr! > 0) store.setDebtApr(id, apr);
    } else {
      store.updateDebt(
        Debt(
          id: old.id,
          name: name,
          type: old.type,
          originalBalanceCents: total.minorUnits!,
          defaultPaymentCents: payment.minorUnits!,
          paymentFrequency: _frequency,
          paymentStartDate: _first,
          customEvery: old.customEvery,
          customUnit: old.customUnit,
          active: old.active,
          repayments: old.repayments,
          paymentChanges: old.paymentChanges,
          balanceAnchors: old.balanceAnchors,
          paymentAccountId: _account,
        ),
      );
      if (apr != old.aprBasisPoints) store.setDebtApr(old.id!, apr!);
    }
    _say(context, '$name saved');
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accountOptions(widget.hub.store);
    return _Page(
      title: _from == null ? 'New debt' : 'Edit ${_from!.name}',
      unsaved: _signature != _original,
      bottom: _BigButton('Save debt', _save),
      children: [
        _AmountCard(
          _from == null ? 'How much do you owe?' : 'What you owed at the start',
          _total,
          focus: _totalFocus,
          error: _totalError,
          readOnly: _locked,
          note: _locked
              ? 'This is fixed now the debt has history. To correct what you '
                    'owe today, go back and update it there.'
              : null,
        ),
        _RowsCard([
          _TypeRow(
            'Name',
            _name,
            focus: _nameFocus,
            hint: 'Car loan, card…',
            error: _nameError,
          ),
          _TypeRow(
            'Each payment',
            _payment,
            focus: _paymentFocus,
            hint: '${_currencySymbol}0.00',
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            error: _paymentError,
          ),
          _TypeRow(
            'Interest rate (APR)',
            _apr,
            focus: _aprFocus,
            hint: '0% if none',
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            error: _aprError,
          ),
          _ChoiceRow(
            'How often',
            _debtFrequencies[_frequency] ?? _frequency.replaceAll('_', ' '),
            () async {
              final picked = await _choose<String>(
                context,
                title: 'How often',
                options: _debtFrequencies,
                selected: _frequency,
              );
              if (picked != null && mounted) {
                setState(() => _frequency = picked.value);
              }
            },
          ),
          _ChoiceRow('First payment', _dayName(_first), () async {
            final picked = await showDatePicker(
              context: context,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              initialDate: _first,
            );
            if (picked != null && mounted) setState(() => _first = picked);
          }),
          if (accounts.length > 1)
            _ChoiceRow(
              'Comes out of',
              accounts[_account] ?? 'Not chosen',
              () async {
                final picked = await _choose<int?>(
                  context,
                  title: 'Comes out of',
                  options: accounts,
                  selected: accounts.containsKey(_account) ? _account : null,
                );
                if (picked != null && mounted) {
                  setState(() => _account = picked.value);
                }
              },
            ),
        ]),
      ],
    );
  }
}

/// Sets what is owed from the lender's own figure.
class _DebtBalanceForm extends StatefulWidget {
  final _Hub hub;
  final Debt debt;
  final DebtBalanceAnchor? existing;
  const _DebtBalanceForm({
    required this.hub,
    required this.debt,
    this.existing,
  });

  @override
  State<_DebtBalanceForm> createState() => _DebtBalanceFormState();
}

class _DebtBalanceFormState extends State<_DebtBalanceForm> {
  late DateTime _date = widget.existing?.date ?? day(DateTime.now());
  late final String _original = formatFinancialAmount(
    widget.existing?.balanceCents ?? debtOutstandingAt(widget.debt, _date),
  );
  late final _amount = TextEditingController(text: _original);
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final amount = parseFinancialAmount(_amount.text);
    setState(
      () => _error = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'What you owe'),
    );
    if (_error != null) return _focus.requestFocus();
    widget.hub.store.upsertDebtBalanceAnchor(
      widget.debt.id!,
      _date,
      amount.minorUnits!,
      note: widget.existing?.note ?? 'Manual current balance',
    );
    _say(context, 'What you owe is updated');
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Update what I owe',
    unsaved: _amount.text != _original,
    bottom: _BigButton('Save', _save),
    children: [
      _AmountCard(
        'What do you owe?',
        _amount,
        focus: _focus,
        error: _error,
        note:
            'Use the figure from your lender. Later payments count from here.',
      ),
      _RowsCard([
        _ChoiceRow(
          'Date',
          _dayName(_date),
          widget.existing != null
              ? null
              : () async {
                  final picked = await showDatePicker(
                    context: context,
                    firstDate: DateTime(2000),
                    lastDate: day(DateTime.now()),
                    initialDate: _date,
                  );
                  if (picked != null && mounted) setState(() => _date = picked);
                },
        ),
      ]),
    ],
  );
}

/// Changes the planned payment from one date onwards.
class _FuturePaymentsForm extends StatefulWidget {
  final _Hub hub;
  final Debt debt;
  const _FuturePaymentsForm({required this.hub, required this.debt});

  @override
  State<_FuturePaymentsForm> createState() => _FuturePaymentsFormState();
}

class _FuturePaymentsFormState extends State<_FuturePaymentsForm> {
  late final List<DebtPaymentProjection> _plan = plannedDebtPayments(
    widget.debt,
    DateTime.now(),
  );
  late DebtPaymentProjection _from = _plan.first;
  late final _amount = TextEditingController(text: _usual);
  final _focus = FocusNode();
  String? _error;

  String get _usual => formatFinancialAmount(_from.amountCents);
  bool get _changed => widget.debt.paymentChanges.any(
    (c) => sameDay(c.effectiveDate, _from.date),
  );

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _done(String message) {
    _say(context, message);
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  void _save() {
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    setState(
      () => _error = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'New payment'),
    );
    if (_error != null) return _focus.requestFocus();
    widget.hub.store.upsertDebtPaymentChange(
      widget.debt.id!,
      _from.date,
      amount.minorUnits!,
    );
    _done('Future payments changed');
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Change future payments',
    unsaved: _amount.text != _usual,
    bottom: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BigButton('Save', _save),
        if (_changed) ...[
          const SizedBox(height: 8),
          _SoftButton('Remove this change', () {
            widget.hub.store.deleteDebtPaymentChange(
              widget.debt.id!,
              _from.date,
            );
            _done('Change removed');
          }),
        ],
      ],
    ),
    children: [
      _AmountCard('New payment', _amount, focus: _focus, error: _error),
      _RowsCard([
        _ChoiceRow('Starting from', _dayName(_from.date), () async {
          final picked = await _choose<int>(
            context,
            title: 'Starting from',
            options: {
              for (final (i, p) in _plan.take(120).indexed)
                i: '${_dayName(p.date)}, ${_shortMoney(p.amountCents)}',
            },
            selected: _plan.indexOf(_from),
          );
          if (picked == null || !mounted) return;
          setState(() {
            final untouched = _amount.text == _usual;
            _from = _plan[picked.value];
            if (untouched) _amount.text = _usual;
          });
        }),
      ]),
      const _Note(
        'Every payment from this date changes. Earlier ones stay the same.',
      ),
    ],
  );
}
