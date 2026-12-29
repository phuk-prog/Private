part of '../../main.dart';

const _weekendRules = {
  'exact': 'Keep the same date',
  'next_working_day': 'Next working day',
  'previous_working_day': 'Working day before',
  'first_working_day': 'First working day of the month',
  'last_working_day': 'Last working day of the month',
};

/// Adds, edits or copies a recurring payment on its own page.
class _RecurringForm extends StatefulWidget {
  final _Hub hub;
  final RecurringPayment? existing;
  final RecurringPayment? copyOf;

  /// Started on the one-off form, then set to repeat.
  final RecurringPayment? prefill;
  final bool byHand;
  final bool categoryPicked;
  const _RecurringForm({
    required this.hub,
    this.existing,
    this.copyOf,
    this.prefill,
    this.byHand = false,
    this.categoryPicked = false,
  });

  @override
  State<_RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<_RecurringForm> {
  late final RecurringPayment? _from =
      widget.existing ?? widget.copyOf ?? widget.prefill;
  late final _name = TextEditingController(
    text: widget.copyOf != null ? '${_from!.name} copy' : _from?.name ?? '',
  );
  late final _amount = TextEditingController(
    text: _from == null || _from!.amountCents == 0
        ? ''
        : formatFinancialAmount(_from!.amountOn(day(DateTime.now())).abs()),
  );
  late final _every = TextEditingController(text: '${_from?.customEvery ?? 1}');
  final _nameFocus = FocusNode(),
      _amountFocus = FocusNode(),
      _everyFocus = FocusNode();
  String? _nameError, _amountError, _dateError, _endError, _everyError;

  late String _direction = _from?.direction ?? 'out';
  late String _category = _from?.category ?? 'Other';
  late String _icon = _from?.iconKey ?? 'repeat';
  late String _frequency = _from?.frequency ?? 'monthly';
  late String _unit = _from?.customUnit ?? 'days';
  late String _rule = _from?.workingDayRule ?? 'next_working_day';
  late int? _dueDay = _from?.dueDay;
  late DateTime? _start = _from?.startDate;
  late DateTime? _end = _from?.endDate;
  late int? _account = _from?.accountId;
  late final String _original = _signature;

  late bool _byHand = widget.existing == null ? widget.byHand : _savedByHand;

  /// The name picks the category until one is chosen.
  late bool _picked = widget.prefill != null
      ? widget.categoryPicked
      : _from != null;

  bool get _savedByHand =>
      widget.existing != null &&
      store.manualPayments().containsKey('recurring|${widget.existing!.id}');

  LocalDatabase get store => widget.hub.store;
  bool get _custom => _frequency == 'custom' || _frequency == 'other';

  String get _signature => [
    _byHand,
    _name.text,
    _amount.text,
    _every.text,
    _direction,
    _category,
    _icon,
    _frequency,
    _unit,
    _rule,
    _dueDay,
    _start,
    _end,
    _account,
  ].join('|');

  @override
  void initState() {
    super.initState();
    _original;
    for (final c in [_name, _amount, _every]) {
      c.addListener(() => setState(_guess));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _every.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    _everyFocus.dispose();
    super.dispose();
  }

  /// A monthly rule can take effect mid-month, so show its first real payment.
  DateTime? get _firstPayment {
    final start = _start;
    if (start == null || _frequency != 'monthly' || _dueDay == null) {
      return start;
    }
    for (var offset = 0; offset < 2; offset++) {
      final last = lastDayOfMonth(start.year, start.month + offset);
      final due = DateTime(
        last.year,
        last.month,
        _dueDay!.clamp(1, last.day).toInt(),
      );
      if (!due.isBefore(day(start))) return due;
    }
    return start;
  }

  RecurringPayment? get _draft {
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    final every = int.tryParse(_every.text.trim());
    if (_name.text.trim().isEmpty || !amount.isValid || _start == null) {
      return null;
    }
    if (_custom && (every == null || every <= 0)) return null;
    return RecurringPayment(
      id: widget.existing?.id,
      name: _name.text.trim(),
      amountCents: signedPaymentAmount(amount.minorUnits!, _direction),
      direction: _direction,
      category: _category,
      iconKey: _icon,
      frequency: _frequency,
      dueDay: _frequency == 'monthly' ? (_dueDay ?? _start!.day) : null,
      startDate: _start,
      endDate: _end,
      workingDayRule: _rule,
      customEvery: _custom ? every : null,
      customUnit: _custom ? _unit : null,
      active: widget.existing?.active ?? true,
      accountId: _account,
    );
  }

  void _setDirection(String value) => setState(() {
    if (value == _direction) return;
    if (_rule == defaultWorkingDayRuleForDirection(_direction)) {
      _rule = defaultWorkingDayRuleForDirection(value);
    }
    _direction = value;
    if (!_picked) return _guess();
    if (value == 'in' && _category == 'Other') _setCategory('Income');
    if (value == 'out' && _category == 'Income') _setCategory('Other');
  });

  void _guess() {
    if (_picked) return;
    final guess = guessCategory(_name.text, moneyIn: _direction == 'in');
    _category = guess.$1;
    _icon = guess.$2;
  }

  void _setCategory(String value) {
    _picked = true;
    if (!isChosenIcon(_icon, _category)) _icon = iconForCategory(value);
    _category = value;
  }

  void _setIcon(PaymentIcon? icon) => setState(() {
    if (icon == null) {
      _icon = iconForCategory(_category);
      return;
    }
    _icon = icon.key;
    // An icon says what the payment is for, unless that was already chosen.
    if ((!_picked || _category == 'Other') &&
        (icon.category == 'Income') == (_direction == 'in')) {
      _category = icon.category;
    }
    _picked = true;
  });

  Future<void> _pick<T>(
    String title,
    Map<T, String> options,
    T selected,
    ValueChanged<T> apply,
  ) async {
    final picked = await _choose<T>(
      context,
      title: title,
      options: options,
      selected: selected,
    );
    if (picked != null && mounted) setState(() => apply(picked.value));
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDate: _firstPayment ?? DateTime.now(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _start = picked;
      _dueDay = picked.day;
      _dateError = null;
    });
  }

  Future<void> _pickEnd() async {
    if (_end != null) {
      final keep = await _choose<bool>(
        context,
        title: 'Stops on',
        options: const {true: 'Choose another date', false: 'Never'},
        selected: true,
      );
      if (keep == null || !mounted) return;
      if (!keep.value) {
        setState(() => _end = _endError = null);
        return;
      }
    }
    final earliest = _start ?? day(DateTime.now());
    final current = _end ?? earliest;
    final picked = await showDatePicker(
      context: context,
      firstDate: earliest,
      lastDate: DateTime(2100),
      initialDate: current.isBefore(earliest) ? earliest : current,
    );
    if (picked != null && mounted) {
      setState(() {
        _end = picked;
        _endError = null;
      });
    }
  }

  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    await _saveChecked();
    if (_stillOpen(this)) _saving = false;
  }

  Future<void> _saveChecked() async {
    final amount = parseFinancialAmount(_amount.text, allowZero: false);
    final every = int.tryParse(_every.text.trim());
    setState(() {
      _nameError = _name.text.trim().isEmpty ? 'Enter a name.' : null;
      _amountError = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'Amount');
      _dateError = _start == null ? 'Choose the first payment date.' : null;
      _endError =
          _start != null && _end != null && day(_end!).isBefore(day(_start!))
          ? 'This is before the first payment.'
          : null;
      _everyError = _custom && (every == null || every <= 0)
          ? 'Enter a whole number greater than zero.'
          : null;
    });
    if (_amountError != null) return _amountFocus.requestFocus();
    if (_nameError != null) return _nameFocus.requestFocus();
    if (_everyError != null) return _everyFocus.requestFocus();
    final item = _draft;
    if (_dateError != null || _endError != null || item == null) return;

    final old = widget.existing == null
        ? null
        : _recurringById(store, widget.existing!.id!);
    int id;
    if (old == null) {
      // A copy is meant to look the same.
      final ok =
          widget.copyOf != null ||
          await _confirmNotDuplicate(
            context,
            store,
            recurring: item.copyWith(id: unsavedEntryId),
          );
      if (!ok || !mounted) return;
      id = store.addRecurring(item);
    } else {
      id = old.id!;
      final history = _frozenHistory(store, old);
      store.updateRecurringWithFrozenHistory(
        old,
        item.copyWith(frozenThrough: history.through),
        history.occurrences,
        history.through,
      );
      // The amount in the form is today's, so earlier changes are now part of
      // it. Ones still to come are kept.
      for (final from in old.priceChanges.keys.toList()) {
        if (!from.isAfter(day(DateTime.now()))) {
          store.setPriceChange(id, from, null);
        }
      }
    }
    if (_byHand != _savedByHand) {
      store.setManualPayment('recurring', id, _byHand, DateTime.now());
    }
    _say(context, '${item.name} saved');
    Navigator.of(context).pop();
    // Copying starts from the original's page, which is no longer needed.
    if (widget.copyOf != null) Navigator.of(context).pop();
    widget.hub.changed();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accountOptions(store);
    final draft = _draft;
    final preview = draft == null
        ? const <DateTime>[]
        : _nextDates(store, draft, 3);
    final first = _firstPayment;
    return _Page(
      title: widget.existing == null
          ? 'New regular payment'
          : 'Edit ${widget.existing!.name}',
      unsaved: widget.prefill != null || _signature != _original,
      bottom: _BigButton('Save payment', _save),
      children: [
        _Segments<String>(
          options: _directions,
          selected: _direction,
          onChanged: _setDirection,
        ),
        _AmountCard(
          'How much?',
          _amount,
          focus: _amountFocus,
          error: _amountError,
        ),
        _RowsCard([
          _TypeRow(
            'Name',
            _name,
            focus: _nameFocus,
            hint: _direction == 'in' ? 'Wages' : 'Rent, phone…',
            error: _nameError,
          ),
          _ChoiceRow(
            'Category',
            _category,
            () => _pick(
              'Category',
              _namesOf(_paymentCategories),
              _category,
              _setCategory,
            ),
          ),
          _IconRow(
            iconKey: _icon,
            category: _category,
            name: _name.text,
            onPicked: _setIcon,
          ),
          _ChoiceRow(
            'How often',
            _frequencies[_frequency] ?? _frequencies['custom']!,
            () => _pick(
              'How often',
              _frequencies,
              _frequency == 'other' ? 'custom' : _frequency,
              (v) => _frequency = v,
            ),
          ),
          if (_custom) ...[
            _TypeRow(
              'Every',
              _every,
              focus: _everyFocus,
              keyboard: TextInputType.number,
              error: _everyError,
            ),
            _ChoiceRow(
              'Days, weeks or months',
              _unit,
              () => _pick(
                'Days, weeks or months',
                const {'days': 'Days', 'weeks': 'Weeks', 'months': 'Months'},
                _unit,
                (v) => _unit = v,
              ),
            ),
          ],
          _ChoiceRow(
            'First payment',
            first == null ? 'Choose' : _dayName(first),
            _pickStart,
            error: _dateError,
          ),
          if (accounts.length > 1)
            _ChoiceRow(
              _accountFieldLabel(_direction),
              accounts[_account] ?? 'Not chosen',
              () => _pick(
                _accountFieldLabel(_direction),
                accounts,
                accounts.containsKey(_account) ? _account : null,
                (v) => _account = v,
              ),
            ),
        ]),
        if (_direction == 'out' && _category == 'Debt')
          const _Note(
            'Paying off a loan or card? Go back and use Add debt instead to '
            'see when it will be cleared. Do not add it in both.',
          ),
        if (preview.isNotEmpty)
          _Note('Next dates: ${preview.map(_shortDay).join(', ')}'),
        _Fold(
          key: ValueKey('more-options-${_endError != null}'),
          title: 'More options',
          detail: 'Ticking off, weekends, end date',
          open: _endError != null,
          children: [
            _RowsCard([
              _automaticRow(!_byHand, (v) => setState(() => _byHand = !v)),
              _ChoiceRow(
                'On a weekend or holiday',
                _weekendRules[_rule] ?? _rule,
                () => _pick(
                  'If it lands on a weekend or bank holiday',
                  _weekendRules,
                  _rule,
                  (v) => _rule = v,
                ),
              ),
              _ChoiceRow(
                'Stops on',
                _end == null ? 'Never' : _dayName(_end!),
                _pickEnd,
                error: _endError,
              ),
            ]),
          ],
        ),
      ],
    );
  }
}
