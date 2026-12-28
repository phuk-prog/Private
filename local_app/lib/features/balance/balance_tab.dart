part of '../../main.dart';

class _ReconcileTab extends StatefulWidget {
  final LocalDatabase store;
  final VoidCallback onChanged;
  const _ReconcileTab({
    super.key,
    required this.store,
    required this.onChanged,
  });
  @override
  State<_ReconcileTab> createState() => _ReconcileTabState();
}

class _ReconcileTabState extends State<_ReconcileTab> {
  DateTime date = day(DateTime.now());
  final Map<int, TextEditingController> _values = {};

  /// Accounts whose box shows a worked-out balance rather than a saved one.
  final Set<int> _expected = {};

  @override
  void initState() {
    super.initState();
    _loadForDate(date, notify: false);
  }

  @override
  void dispose() {
    for (final c in _values.values) c.dispose();
    super.dispose();
  }

  String _kindForType(String type) =>
      const {'credit_card', 'loan', 'other_liability'}.contains(type)
      ? 'liability'
      : 'cash';

  String _typeLabel(String type) {
    switch (type) {
      case 'current':
        return 'Current account';
      case 'savings':
        return 'Savings';
      case 'cash':
        return 'Cash';
      case 'credit_card':
        return 'Credit card';
      case 'loan':
        return 'Loan';
      case 'other_asset':
        return 'Other cash / asset';
      case 'other_liability':
        return 'Other liability';
      default:
        return 'Other';
    }
  }

  String _accountSourceLabel(FinanceAccount account) {
    if (!account.isConnected) return '';
    final provider = account.providerKey?.trim();
    return provider == null || provider.isEmpty
        ? ' • Connected'
        : ' • Connected • $provider';
  }

  IconData _accountIcon(FinanceAccount account) {
    switch (account.accountType) {
      case 'savings':
        return Icons.savings_rounded;
      case 'cash':
        return Icons.payments_rounded;
      case 'credit_card':
        return Icons.credit_card_rounded;
      case 'loan':
        return Icons.account_balance_rounded;
      default:
        return account.isLiability
            ? Icons.receipt_long_rounded
            : Icons.account_balance_wallet_rounded;
    }
  }

  TextEditingController _controllerFor(FinanceAccount account) {
    final id = account.id!;
    return _values.putIfAbsent(id, () => TextEditingController());
  }

  int? _signedCents(FinanceAccount account) {
    if (account.id == null) return null;
    // A bank account can be overdrawn, but an amount owed is always positive.
    final result = parseFinancialAmount(
      _controllerFor(account).text,
      allowNegative: !account.isLiability,
    );
    final cents = result.minorUnits;
    if (cents == null) return null;
    return account.isLiability ? -cents : cents;
  }

  int get _availableCash => widget.store
      .balanceAccounts()
      .where((a) => !a.isLiability)
      .fold<int>(0, (sum, a) => sum + (_signedCents(a) ?? 0));

  int get _liabilities => widget.store
      .balanceAccounts()
      .where((a) => a.isLiability)
      .fold<int>(0, (sum, a) => sum + (_signedCents(a)?.abs() ?? 0));

  int get _netPosition => _availableCash - _liabilities;

  String? _debtName(int? id) {
    if (id == null) return null;
    for (final d in widget.store.debts()) {
      if (d.id == id) return d.name;
    }
    return null;
  }

  void _loadForDate(DateTime d, {bool notify = true}) {
    date = day(d);
    final entries = widget.store.accountEntriesForDate(date);
    final byId = <int, BalanceAccountEntry>{
      for (final e in entries)
        if (e.accountId != null) e.accountId!: e,
    };
    final debts = widget.store.debts();
    _expected.clear();
    final worked = <int, int>{
      if (sameDay(date, DateTime.now()))
        for (final o in _accountOutlooks(widget.store))
          if (o.balanceTodayCents != null) o.account.id!: o.balanceTodayCents!,
    };
    for (final account in widget.store.balanceAccounts()) {
      if (account.id == null) continue;
      final c = _controllerFor(account);
      final entry = byId[account.id!];
      if (entry != null) {
        c.text = formatFinancialAmount(
          account.isLiability ? entry.amountCents.abs() : entry.amountCents,
        );
      } else if (worked.containsKey(account.id)) {
        c.text = formatFinancialAmount(worked[account.id]!);
        _expected.add(account.id!);
      } else {
        c.clear();
        if (account.isLiability &&
            account.linkedDebtId != null &&
            sameDay(date, DateTime.now())) {
          for (final debt in debts) {
            if (debt.id == account.linkedDebtId) {
              c.text = formatFinancialAmount(debtOutstandingAt(debt, date));
              break;
            }
          }
        }
      }
    }
    if (notify && mounted) setState(() {});
  }

  void beginForDate(DateTime d) => _loadForDate(d);

  Future<void> editAccount([FinanceAccount? existing]) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final nameFocus = FocusNode();
    final owner = TextEditingController(text: existing?.owner ?? '');
    final ownerChoices = <String>{
      for (final a in widget.store.balanceAccounts())
        if (a.owner.isNotEmpty) a.owner,
      'Me',
      'Partner',
      'Joint',
    };
    String? nameError;
    var type = existing?.accountType ?? 'current';
    var kind = existing?.accountKind ?? _kindForType(type);
    var debtChoice = existing?.linkedDebtId?.toString() ?? 'none';
    final connectedExisting = existing?.isConnected ?? false;
    final debts = widget.store.debts();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setD) => AlertDialog(
          title: Text(existing == null ? 'Add account' : 'Edit account'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    focusNode: nameFocus,
                    decoration: InputDecoration(
                      labelText: 'Account name',
                      errorText: nameError,
                    ),
                    autofocus: existing == null,
                    onChanged: (_) {
                      if (nameError != null) setD(() => nameError = null);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: owner,
                    decoration: const InputDecoration(
                      labelText: 'Whose account is it?',
                    ),
                    onChanged: (_) => setD(() {}),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final choice in ownerChoices)
                          ChoiceChip(
                            label: Text(choice),
                            selected: owner.text.trim() == choice,
                            onSelected: (_) => setD(() => owner.text = choice),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(
                      labelText: 'Account type',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'current',
                        child: Text('Current account'),
                      ),
                      DropdownMenuItem(
                        value: 'savings',
                        child: Text('Savings'),
                      ),
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(
                        value: 'credit_card',
                        child: Text('Credit card'),
                      ),
                      DropdownMenuItem(value: 'loan', child: Text('Loan')),
                      DropdownMenuItem(
                        value: 'other_asset',
                        child: Text('Other cash / asset'),
                      ),
                      DropdownMenuItem(
                        value: 'other_liability',
                        child: Text('Other liability'),
                      ),
                    ],
                    onChanged: connectedExisting
                        ? null
                        : (v) {
                            if (v == null) return;
                            setD(() {
                              type = v;
                              kind = _kindForType(v);
                              if (kind == 'cash') debtChoice = 'none';
                            });
                          },
                  ),
                  if (connectedExisting)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Account type is supplied by the connected provider and '
                          'cannot be reclassified here.',
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      kind == 'liability'
                          ? Icons.remove_circle_outline
                          : Icons.add_circle_outline,
                    ),
                    title: Text(
                      kind == 'liability' ? 'Liability' : 'Available cash',
                    ),
                    subtitle: Text(
                      kind == 'liability'
                          ? 'Entered as a positive amount owed; Money Calendar handles the sign.'
                          : 'Included in the cash balance used by the Calendar.',
                    ),
                  ),
                  if (kind == 'liability')
                    DropdownButtonFormField<String>(
                      value: debtChoice,
                      decoration: const InputDecoration(
                        labelText: 'Linked debt (optional)',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'none',
                          child: Text('Not linked'),
                        ),
                        for (final d in debts)
                          if (d.id != null)
                            DropdownMenuItem(
                              value: d.id.toString(),
                              child: Text(d.name),
                            ),
                      ],
                      onChanged: (v) {
                        if (v != null) setD(() => debtChoice = v);
                      },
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
                final trimmed = name.text.trim();
                if (trimmed.isEmpty) {
                  setD(() => nameError = 'Enter an account name.');
                  nameFocus.requestFocus();
                  return;
                }
                final linked = debtChoice == 'none'
                    ? null
                    : int.tryParse(debtChoice);
                if (linked != null &&
                    widget.store.balanceAccounts().any(
                      (a) => a.id != existing?.id && a.linkedDebtId == linked,
                    )) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'That debt is already linked to another account.',
                      ),
                    ),
                  );
                  return;
                }
                final savedType = connectedExisting
                    ? existing!.accountType
                    : type;
                final savedKind = connectedExisting
                    ? existing!.accountKind
                    : kind;
                final account = FinanceAccount(
                  id: existing?.id,
                  name: trimmed,
                  owner: owner.text.trim(),
                  accountType: savedType,
                  accountKind: savedKind,
                  linkedDebtId: savedKind == 'liability' ? linked : null,
                  active: true,
                  sourceType: existing?.sourceType ?? 'manual',
                  providerKey: existing?.providerKey,
                  providerAccountRef: existing?.providerAccountRef,
                  connectionRef: existing?.connectionRef,
                );
                if (existing == null) {
                  widget.store.insertBalanceAccount(account);
                } else {
                  widget.store.updateBalanceAccount(account);
                }
                Navigator.pop(dialogContext, true);
              },
              child: Text(existing == null ? 'Add' : 'Save'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    owner.dispose();
    nameFocus.dispose();
    if (saved == true) {
      _loadForDate(date, notify: false);
      widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  Future<void> archiveAccount(FinanceAccount account) async {
    if (account.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${account.name}?'),
        content: const Text(
          'The account will stop appearing in new balance checks. Its historical balance-check entries will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove account'),
          ),
        ],
      ),
    );
    if (ok == true) {
      if (requiresBankDisconnect(account)) {
        BankingLifecycleService(
          widget.store,
        ).disconnect(account.connectionRef!, deleteImportedHistory: false);
      }
      widget.store.archiveBalanceAccount(account.id!);
      final controller = _values.remove(account.id!);
      controller?.dispose();
      widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  Future<void> showDetails(BalanceAnchor anchor) async {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);

    final entries = widget.store.accountEntriesForDate(anchor.date);
    final cash = widget.store.availableCashForDate(anchor.date);
    final liabilities = widget.store.liabilitiesForDate(anchor.date);
    final net = widget.store.netPositionForDate(anchor.date);
    BalanceReconciliationRecord? bankRecord;
    if (anchor.isBankCorrection) {
      for (final record in widget.store.balanceReconciliations().reversed) {
        if (!sameDay(record.date, anchor.date)) continue;
        if (anchor.sourceSyncBatchId != null &&
            record.syncBatchId != anchor.sourceSyncBatchId)
          continue;
        if (anchor.sourceAccountId != null &&
            record.accountId != null &&
            record.accountId != anchor.sourceAccountId)
          continue;
        bankRecord = record;
        break;
      }
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          '${anchor.isBankCorrection ? 'Bank balance correction' : 'Balance check'} • ${_dateText(anchor.date)}',
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (anchor.isBankCorrection && anchor.correctionCents != null)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.sync_alt_rounded),
                    title: Text('Correction applied'),
                    subtitle: Text(
                      'A verified booked bank balance replaced the calculated cash balance.',
                    ),
                    trailing: Text(
                      '${anchor.correctionCents! > 0 ? '+' : ''}${_money(anchor.correctionCents)}',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                if (bankRecord?.balanceType != null)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.verified_outlined),
                    title: Text('Bank balance type'),
                    subtitle: Text(
                      bankRecord!.balanceType == 'interim_booked'
                          ? 'Interim booked'
                          : bankRecord.balanceType == 'closing_booked'
                          ? 'Closing booked'
                          : bankRecord.balanceType!.replaceAll('_', ' '),
                    ),
                  ),
                if (bankRecord?.effectiveAt != null ||
                    bankRecord?.observedAt != null)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.schedule_outlined),
                    title: Text('Balance timing'),
                    subtitle: Text(
                      [
                        if (bankRecord?.effectiveAt != null)
                          'Effective ${_dateText(bankRecord!.effectiveAt!)} ${_timeText(bankRecord.effectiveAt!)}',
                        if (bankRecord?.observedAt != null)
                          'Received ${_dateText(bankRecord!.observedAt!)} ${_timeText(bankRecord.observedAt!)}',
                      ].join(' • '),
                    ),
                  ),
                if (entries.isEmpty)
                  Text(
                    'No individual account details were stored for this older balance.',
                  ),
                for (final e in entries)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      e.isLiability
                          ? Icons.remove_circle_outline
                          : Icons.account_balance_wallet_outlined,
                    ),
                    title: Text(e.accountName),
                    subtitle: Text(
                      e.isLiability
                          ? 'Liability • ${_typeLabel(e.accountType)}'
                          : 'Available cash • ${_typeLabel(e.accountType)}',
                    ),
                    trailing: Text(
                      _money(e.amountCents.abs()),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: e.isLiability
                            ? colors.negative
                            : colors.positive,
                      ),
                    ),
                  ),
                Divider(),
                ListTile(
                  title: Text('Available cash'),
                  trailing: _moneyValue(context, cash, positiveGreen: true),
                ),
                ListTile(
                  title: Text('Liabilities'),
                  trailing: Text(
                    _money(liabilities),
                    style: TextStyle(
                      color: colors.negative,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                ListTile(
                  title: Text('Net position'),
                  trailing: _moneyValue(context, net, positiveGreen: true),
                ),
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'The Calendar uses Available cash as the balance anchor.',
                    style: TextStyle(fontSize: 11, color: colors.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Close'),
          ),
          if (entries.isNotEmpty && canEditBalanceAnchor(anchor))
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                _loadForDate(anchor.date);
              },
              child: Text('Edit balance check'),
            ),
        ],
      ),
    );
  }

  Future<void> save() async {
    if (!canRecordActualBalanceCheck(date, today: DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A real balance check cannot be dated in the future.'),
        ),
      );
      return;
    }
    final accounts = widget.store.balanceAccounts();
    if (accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one account first.')),
      );
      return;
    }
    if (accounts.any((a) => _signedCents(a) == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a balance or amount owed for every account.'),
        ),
      );
      return;
    }
    if (widget.store.hasAnchorOn(date)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Replace balance check?'),
          content: Text(
            'A balance check already exists for ${_dateText(date)}. Replace it with these figures?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    widget.store.saveBalanceCheck(date, [
      for (final account in accounts)
        BalanceAccountEntry(
          accountId: account.id,
          date: date,
          accountType: account.accountType,
          accountName: account.name,
          accountKind: account.accountKind,
          amountCents: _signedCents(account)!,
        ),
    ]);
    widget.onChanged();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Balance check saved')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = moneyLayout(widget.store.layoutStyle);
    final colors = moneyLayoutColors(context, layout);
    final panelRadius = layout.id == 0
        ? 14.0
        : layout.radius.clamp(4.0, 28.0).toDouble();
    final itemRadius = layout.id == 0
        ? 12.0
        : (layout.buttonRadius * 0.72).clamp(2.0, 18.0).toDouble();

    final accounts = widget.store.balanceAccounts();
    return ListView(
      padding: EdgeInsets.all(12),
      children: [
        Text(
          'Accounts & Balance',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w900,
            color: moneyReadableForeground(
              Theme.of(context).scaffoldBackgroundColor,
            ),
          ),
        ),
        SizedBox(height: 4),
        Text(
          'Keep your spendable cash separate from money you owe.',
          style: TextStyle(
            color: moneyReadableHighlight(
              Theme.of(context).colorScheme.onSurfaceVariant,
              Theme.of(context).scaffoldBackgroundColor,
            ),
          ),
        ),
        SizedBox(height: 12),

        Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Saved accounts',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => editAccount(),
                      icon: Icon(Icons.add),
                      label: Text('Add account'),
                    ),
                  ],
                ),
                if (accounts.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'Add your current account, savings, cash, credit cards or loans once. They will then appear automatically in every balance check.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.muted),
                    ),
                  ),
                for (final account in accounts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color:
                            (account.isLiability
                                    ? colors.negative
                                    : colors.positive)
                                .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(itemRadius),
                      ),
                      child: Icon(
                        _accountIcon(account),
                        color: account.isLiability
                            ? colors.negative
                            : colors.positive,
                      ),
                    ),
                    title: Text(
                      account.label,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      account.isLiability
                          ? 'Liability • ${_typeLabel(account.accountType)}${account.linkedDebtId == null ? '' : ' • linked to ${_debtName(account.linkedDebtId) ?? 'debt'}'}${_accountSourceLabel(account)}'
                          : 'Available cash • ${_typeLabel(account.accountType)}${_accountSourceLabel(account)}',
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'edit') editAccount(account);
                        if (v == 'remove') archiveAccount(account);
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit account'),
                        ),
                        PopupMenuItem(
                          value: 'remove',
                          child: Text('Remove account'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(height: 10),

        Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Balance check',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 3),
                Text(
                  'Update the real amounts. Liabilities are entered as positive amounts owed.',
                  style: TextStyle(color: colors.muted),
                ),
                SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final today = day(DateTime.now());
                    final initial =
                        canRecordActualBalanceCheck(date, today: today)
                        ? date
                        : today;
                    final x = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: today,
                      initialDate: initial,
                    );
                    if (x != null) _loadForDate(x);
                  },
                  icon: Icon(Icons.calendar_today),
                  label: Text(_dateText(date)),
                ),
                if (accounts.isEmpty)
                  Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(
                      'Add a saved account above to start a balance check.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  for (final account in accounts)
                    Card(
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  _accountIcon(account),
                                  size: 19,
                                  color: account.isLiability
                                      ? colors.negative
                                      : colors.positive,
                                ),
                                SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    account.label,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Text(
                                  account.isLiability ? 'LIABILITY' : 'CASH',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: account.isLiability
                                        ? colors.negative
                                        : colors.positive,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 8),
                            TextField(
                              controller: _controllerFor(account),
                              keyboardType: TextInputType.numberWithOptions(
                                decimal: true,
                                signed: !account.isLiability,
                              ),
                              decoration: InputDecoration(
                                labelText: account.isLiability
                                    ? 'Amount owed $_currencySymbol'
                                    : 'Current balance $_currencySymbol',
                                helperText: account.isLiability
                                    ? account.linkedDebtId == null
                                          ? 'Enter the amount owed as a positive number. '
                                                'Edit the account to link it to a debt, '
                                                'so you only enter it once.'
                                          : 'Enter the amount owed. This also updates '
                                                '${_debtName(account.linkedDebtId) ?? 'the linked debt'} '
                                                'in Debts.'
                                    : _expected.contains(account.id)
                                    ? 'What we expect today. Change it if the bank '
                                          'shows something different.'
                                    : 'Use a minus sign if it is overdrawn.',
                                helperMaxLines: 3,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                      ),
                    ),
                if (accounts.isNotEmpty) ...[
                  SizedBox(height: 8),
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceAlt,
                      borderRadius: BorderRadius.circular(panelRadius),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Available cash',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            Text(
                              _money(_availableCash),
                              style: TextStyle(
                                color: colors.positive,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Liabilities',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            Text(
                              _money(_liabilities),
                              style: TextStyle(
                                color: colors.negative,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        Divider(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Net position',
                                style: TextStyle(fontWeight: FontWeight.w900),
                              ),
                            ),
                            _moneyValue(
                              context,
                              _netPosition,
                              positiveGreen: true,
                            ),
                          ],
                        ),
                        SizedBox(height: 5),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Calendar projections start from Available cash, not from Net position.',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: save,
                    icon: Icon(Icons.check),
                    label: Text('Save balance check'),
                  ),
                ],
              ],
            ),
          ),
        ),
        SizedBox(height: 12),

        Text(
          'Balance check history',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
        ),
        for (final anchor in widget.store.anchors().reversed)
          ListTile(
            onTap: () => showDetails(anchor),
            leading: Icon(Icons.history),
            title: Text(_dateText(anchor.date)),
            subtitle: Text(
              anchor.isBankCorrection
                  ? 'Bank correction ${anchor.correctionCents == null ? '' : '${anchor.correctionCents! > 0 ? '+' : ''}${_money(anchor.correctionCents)}'} • tap for details'
                  : 'Available cash anchor • tap for account details',
            ),
            trailing: _moneyValue(
              context,
              anchor.totalCents,
              positiveGreen: true,
            ),
          ),
      ],
    );
  }
}
