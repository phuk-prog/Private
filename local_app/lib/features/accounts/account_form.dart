part of '../../main.dart';

/// Adds or edits an account. Its balance is entered on the balances page.
class _AccountForm extends StatefulWidget {
  final _Hub hub;
  final FinanceAccount? existing;
  const _AccountForm({required this.hub, this.existing});

  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  late final FinanceAccount? _from = widget.existing;
  late final _name = TextEditingController(text: _from?.name ?? '');
  late final _owner = TextEditingController(text: _from?.owner ?? '');
  final _nameFocus = FocusNode();
  String? _nameError;
  late String _type = _from?.accountType ?? 'current';
  late int? _debt = _from?.linkedDebtId;
  late final String _original = _signature;

  LocalDatabase get store => widget.hub.store;
  bool get _connected => _from?.isConnected ?? false;
  bool get _owed =>
      (_connected ? _from!.accountKind : _accountKind(_type)) == 'liability';
  String get _signature => [_name.text, _owner.text, _type, _debt].join('|');

  @override
  void initState() {
    super.initState();
    _original;
    _name.addListener(() => setState(() {}));
    _owner.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _owner.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    setState(
      () => _nameError = name.isEmpty ? 'Enter a name for the account.' : null,
    );
    if (_nameError != null) return _nameFocus.requestFocus();
    final account = FinanceAccount(
      id: _from?.id,
      name: name,
      owner: _owner.text.trim(),
      accountType: _type,
      accountKind: _connected ? _from!.accountKind : _accountKind(_type),
      linkedDebtId: _owed ? _debt : null,
      active: true,
      sourceType: _from?.sourceType ?? 'manual',
      providerKey: _from?.providerKey,
      providerAccountRef: _from?.providerAccountRef,
      connectionRef: _from?.connectionRef,
    );
    final hub = widget.hub;
    if (_from != null) {
      store.updateBalanceAccount(account);
      _say(context, '$name saved');
      Navigator.of(context).pop();
    } else {
      store.insertBalanceAccount(account);
      Navigator.of(context).pushReplacement(
        moneyPageRoute<void>(
          settings: const RouteSettings(name: 'accounts/balances'),
          builder: (_) => _BalancesPage(hub: hub),
        ),
      );
    }
    hub.changed();
  }

  Future<void> _remove() async {
    final account = _from!;
    if (!await _confirm(
      context,
      title: 'Remove ${account.name}?',
      message:
          'It will stop appearing when you update your balances. Your past '
          'balances are kept.',
      action: 'Remove account',
    )) {
      return;
    }
    if (requiresBankDisconnect(account)) {
      BankingLifecycleService(
        store,
      ).disconnect(account.connectionRef!, deleteImportedHistory: false);
    }
    store.archiveBalanceAccount(account.id!);
    if (!mounted) return;
    _say(context, '${account.name} removed');
    Navigator.of(context).pop();
    widget.hub.changed();
  }

  @override
  Widget build(BuildContext context) {
    // A debt can belong to one account only.
    final taken = {
      for (final a in store.balanceAccounts())
        if (a.id != _from?.id) a.linkedDebtId,
    };
    final debts = <int?, String>{
      null: 'Not linked',
      for (final d in store.debts())
        if (d.id != null && !taken.contains(d.id)) d.id: d.name,
    };
    final owners = <String>{
      for (final a in store.balanceAccounts())
        if (a.owner.isNotEmpty) a.owner,
      'Me',
      'Partner',
      'Joint',
    };
    return _Page(
      title: _from == null ? 'New account' : 'Edit ${_from!.name}',
      unsaved: _signature != _original,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BigButton(
            _from == null ? 'Next: enter its balance' : 'Save account',
            _save,
          ),
          if (_from != null) ...[
            const SizedBox(height: 8),
            _SoftButton('Remove account', _remove, danger: true),
          ],
        ],
      ),
      children: [
        _RowsCard([
          _TypeRow(
            'Name',
            _name,
            focus: _nameFocus,
            hint: 'Bank or card name',
            error: _nameError,
          ),
          _ChoiceRow(
            'Type',
            _accountTypes[_type] ?? 'Other',
            _connected
                ? null
                : () async {
                    final picked = await _choose<String>(
                      context,
                      title: 'Type',
                      options: _accountTypes,
                      selected: _type,
                    );
                    if (picked != null && mounted) {
                      setState(() => _type = picked.value);
                    }
                  },
          ),
          _TypeRow('Whose is it?', _owner, hint: 'Me'),
          if (_owed)
            _ChoiceRow('Linked debt', debts[_debt] ?? 'Not linked', () async {
              final picked = await _choose<int?>(
                context,
                title: 'Linked debt',
                options: debts,
                selected: debts.containsKey(_debt) ? _debt : null,
              );
              if (picked != null && mounted) {
                setState(() => _debt = picked.value);
              }
            }),
        ]),
        Wrap(
          spacing: 8,
          children: [
            for (final choice in owners)
              ChoiceChip(
                showCheckmark: false,
                label: Text(choice),
                selected: _owner.text.trim() == choice,
                onSelected: (_) => _owner.text = choice,
              ),
          ],
        ),
        _Note(
          _owed
              ? 'This counts as money you owe. Link it to a debt to keep both '
                    'in step.'
              : 'This counts as money you can spend.',
        ),
      ],
    );
  }
}
