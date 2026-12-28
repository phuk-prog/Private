part of '../../main.dart';

/// Adds or edits money in or out that happens once.
class _OneOffForm extends StatefulWidget {
  final _Hub hub;
  final DateTime date;
  final OneOffTransaction? existing;
  final int? accountId;
  const _OneOffForm({
    required this.hub,
    required this.date,
    this.existing,
    this.accountId,
  });

  @override
  State<_OneOffForm> createState() => _OneOffFormState();
}

class _OneOffFormState extends State<_OneOffForm> {
  late final OneOffTransaction? _from = widget.existing;
  late final _name = TextEditingController(text: _from?.name ?? '');
  late final _amount = TextEditingController(
    text: _from == null ? '' : formatFinancialAmount(_from!.amountCents.abs()),
  );
  final _nameFocus = FocusNode(), _amountFocus = FocusNode();
  String? _nameError, _amountError;
  late String _direction = _from?.direction ?? 'out';
  late String _category = _from?.category ?? 'Other';
  late String _icon = _from?.iconKey ?? 'repeat';
  late DateTime _date = _from?.date ?? widget.date;
  late int? _account = _from == null ? widget.accountId : _from!.accountId;
  late final String _original = _signature;

  String get _signature => [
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
    _name.addListener(() => setState(() {}));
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

  void _setCategory(String value) {
    if (_icon == _categoryIcon(_category)) _icon = _categoryIcon(value);
    _category = value;
  }

  void _setDirection(String value) => setState(() {
    if (value == _direction) return;
    _direction = value;
    if (value == 'in' && _category == 'Other') _setCategory('Income');
    if (value == 'out' && _category == 'Income') _setCategory('Other');
  });

  void _save() {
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
    if (_from == null) {
      widget.hub.store.addOneOff(item);
    } else {
      widget.hub.store.updateOneOff(item);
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
      ],
    );
  }
}
