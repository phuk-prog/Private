part of '../../main.dart';

/// Adds or edits money in or out that happens once.
class _OneOffForm extends StatefulWidget {
  final _Hub hub;
  final DateTime date;
  final OneOffTransaction? existing;
  final int? accountId;
  final String direction;

  /// Filled in to start with, when they are already known.
  final int? cents;
  final String? category;
  const _OneOffForm({
    required this.hub,
    required this.date,
    this.existing,
    this.accountId,
    this.direction = 'out',
    this.cents,
    this.category,
  });

  @override
  State<_OneOffForm> createState() => _OneOffFormState();
}

class _OneOffFormState extends State<_OneOffForm> {
  late final OneOffTransaction? _from = widget.existing;
  late final _name = TextEditingController(text: _from?.name ?? '');
  late final _amount = TextEditingController(
    text: switch (_from?.amountCents ?? widget.cents) {
      final int cents => formatFinancialAmount(cents.abs()),
      null => '',
    },
  );
  final _nameFocus = FocusNode(), _amountFocus = FocusNode();
  String? _nameError, _amountError;
  late String _direction = _from?.direction ?? widget.direction;
  late String _category =
      _from?.category ??
      widget.category ??
      (_direction == 'in' ? 'Income' : 'Other');
  late String _icon = _from?.iconKey ?? iconForCategory(_category);
  late bool _byHand = _from != null && _savedByHand;

  /// The name picks the category until one is chosen.
  late bool _picked = _from != null || widget.category != null;
  late DateTime _date = _from?.date ?? widget.date;
  late int? _account = _from == null ? widget.accountId : _from!.accountId;
  late final String _original = _signature;

  LocalDatabase get store => widget.hub.store;
  bool get _savedByHand =>
      store.manualPayments().containsKey('one_off|${_from?.id}');

  String get _signature => [
    _byHand,
    _name.text,
    _amount.text,
    _direction,
    _category,
    _icon,
    _date,
    _account,
  ].join('|');

  @override
  void initState() {
    super.initState();
    _original;
    _name.addListener(() => setState(_guess));
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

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

  void _setDirection(String value) => setState(() {
    if (value == _direction) return;
    _direction = value;
    if (!_picked) return _guess();
    if (value == 'in' && _category == 'Other') _setCategory('Income');
    if (value == 'out' && _category == 'Income') _setCategory('Other');
  });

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

  /// Carries what was entered so far over to the recurring form.
  Future<void> _repeat() async {
    final picked = await _choose<String>(
      context,
      title: 'How often',
      options: const {'none': 'Just once', ..._frequencies},
      selected: 'none',
    );
    if (picked == null || picked.value == 'none' || !mounted) return;
    final cents = parseFinancialAmount(_amount.text).minorUnits ?? 0;
    unawaited(
      Navigator.of(context).pushReplacement(
        moneyPageRoute<void>(
          settings: const RouteSettings(name: 'recurring/add'),
          builder: (_) => _RecurringForm(
            hub: widget.hub,
            prefill: RecurringPayment(
              name: _name.text,
              amountCents: signedPaymentAmount(cents, _direction),
              direction: _direction,
              category: _category,
              iconKey: _icon,
              frequency: picked.value,
              dueDay: _date.day,
              startDate: _date,
              workingDayRule: defaultWorkingDayRuleForDirection(_direction),
              accountId: _account,
            ),
            byHand: _byHand,
            categoryPicked: _picked,
          ),
        ),
      ),
    );
  }

  void _useRecent(RecentEntry e) {
    setState(() {
      _picked = true;
      _category = e.category;
      _icon = e.iconKey;
    });
    _name.text = e.name;
    if (_amount.text.isEmpty) _amountFocus.requestFocus();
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
    setState(() {
      _nameError = _name.text.trim().isEmpty ? 'Say what it is for.' : null;
      _amountError = amount.isValid
          ? null
          : financialInputErrorText(amount.error, fieldName: 'Amount');
    });
    if (_amountError != null) return _amountFocus.requestFocus();
    if (_nameError != null) return _nameFocus.requestFocus();
    final item = OneOffTransaction(
      id: _from?.id,
      date: _date,
      name: _name.text.trim(),
      amountCents: signedPaymentAmount(amount.minorUnits!, _direction),
      direction: _direction,
      category: _category,
      iconKey: _icon,
      sourceType: _from?.sourceType ?? 'manual',
      accountId: _account,
      externalReference: _from?.externalReference,
      matchState: _from?.matchState ?? 'not_applicable',
      matchedRecurringPaymentId: _from?.matchedRecurringPaymentId,
      matchedScheduledDate: _from?.matchedScheduledDate,
    );
    var id = item.id;
    if (id == null) {
      final ok = await _confirmNotDuplicate(
        context,
        store,
        oneOff: item.copyWith(id: unsavedEntryId),
      );
      if (!ok || !mounted) return;
      id = store.addOneOff(item);
    } else {
      store.updateOneOff(item);
    }
    if (_byHand != (_from != null && _savedByHand)) {
      store.setManualPayment('one_off', id, _byHand, DateTime.now());
    }
    _say(context, '${item.name} saved');
    Navigator.of(context).pop(_date);
    widget.hub.changed();
  }

  void _delete() {
    final item = _from!;
    final hub = widget.hub;
    hub.store.deleteOneOff(item.id!);
    _say(
      context,
      '${item.name} deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          hub.store.addOneOff(item.copyWith());
          hub.changed();
        },
      ),
    );
    Navigator.of(context).pop();
    hub.changed();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accountOptions(widget.hub.store);
    final recent = _from != null || _name.text.trim().isNotEmpty
        ? const <RecentEntry>[]
        : [
            for (final e in recentEntries(
              store.oneOffs(),
              direction: _direction,
              today: DateTime.now(),
            ))
              if (widget.category == null ||
                  normalisedCategory(e.category) == widget.category)
                e,
          ];
    return _Page(
      title: _from == null ? 'New one-off' : 'Edit ${_from!.name}',
      unsaved: _signature != _original,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BigButton('Save', _save),
          if (_from != null) ...[
            const SizedBox(height: 8),
            _SoftButton('Delete', _delete, danger: true),
          ],
        ],
      ),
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
        if (recent.isNotEmpty) _RecentEntries(recent, onPick: _useRecent),
        _RowsCard([
          _TypeRow(
            'What for?',
            _name,
            focus: _nameFocus,
            hint: 'Food shop, gift…',
            error: _nameError,
          ),
          _ChoiceRow('Category', _category, () async {
            final picked = await _choose<String>(
              context,
              title: 'Category',
              options: _namesOf(_paymentCategories),
              selected: _category,
            );
            if (picked != null && mounted) {
              setState(() => _setCategory(picked.value));
            }
          }),
          _IconRow(
            iconKey: _icon,
            category: _category,
            name: _name.text,
            onPicked: _setIcon,
          ),
          if (_from == null) _ChoiceRow('How often', 'Just once', _repeat),
          _ChoiceRow('Date', _dayName(_date), () async {
            final picked = await showDatePicker(
              context: context,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              initialDate: _date,
            );
            if (picked != null && mounted) setState(() => _date = picked);
          }),
          if (accounts.length > 1)
            _ChoiceRow(
              _accountFieldLabel(_direction),
              accounts[_account] ?? 'Not chosen',
              () async {
                final picked = await _choose<int?>(
                  context,
                  title: _accountFieldLabel(_direction),
                  options: accounts,
                  selected: accounts.containsKey(_account) ? _account : null,
                );
                if (picked != null && mounted) {
                  setState(() => _account = picked.value);
                }
              },
            ),
        ]),
        _RowsCard([
          _automaticRow(!_byHand, (v) => setState(() => _byHand = !v)),
        ]),
      ],
    );
  }
}

/// Things entered before, so only the amount has to be typed.
class _RecentEntries extends StatelessWidget {
  final List<RecentEntry> entries;
  final ValueChanged<RecentEntry> onPick;
  const _RecentEntries(this.entries, {required this.onPick});

  @override
  Widget build(BuildContext context) {
    final palette = _BlocksPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Heading('Recent'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in entries)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.card,
                  foregroundColor: palette.ink,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () => onPick(e),
                icon: Icon(
                  _paymentIcon(e.iconKey, category: e.category, name: e.name),
                  size: 20,
                ),
                label: Text(e.name, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ],
    );
  }
}
